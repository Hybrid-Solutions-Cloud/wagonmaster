#Requires -Version 7.0
<#
    A Blob service in memory that answers the REST calls of New-HCSBlobStore and refuses what the
    role assignments in storage/rights.json do not allow. The token names the identity. It shows
    that the code needs no more than those rights; what Azure really allows only a live test shows.
    Dot source it inside BeforeAll.
#>

$script:fakeRights = Get-Content -Raw (Join-Path $PSScriptRoot '../../src/trailboss/run/storage/rights.json') | ConvertFrom-Json -AsHashtable

function Test-FakeRight {
    param([string] $Identity, [string] $Container, [string[]] $Action)
    if ($Identity -eq 'owner') { return $true }
    foreach ($assignment in @($fakeRights.assignments | Where-Object { $_.identity -eq $Identity -and $_.container -eq $Container })) {
        foreach ($dataAction in $fakeRights.roles[$assignment.role].dataActions) {
            if (($dataAction -replace '^.*/blobs/', '') -in $Action) { return $true }
        }
    }
    return $false
}

function New-FakeAnswer {
    param([int] $Status, [byte[]] $Bytes = @(), [hashtable] $Headers = @{})
    [pscustomobject]@{ StatusCode = $Status; Headers = $Headers; RawContentStream = [System.IO.MemoryStream]::new($Bytes) }
}

function New-FakeBlobService {
    @{ Blobs = [ordered]@{}; Leases = @{}; Version = 0; Now = [System.DateTimeOffset]::UtcNow; Refused = [System.Collections.Generic.List[string]]::new() }
}

function Invoke-FakeBlobHttp {
    param($Service, [string] $Method, [string] $Uri, [hashtable] $Headers, $Body)
    $address = [uri]$Uri
    $identity = $Headers.Authorization -replace '^Bearer ', ''
    $query = @{}
    foreach ($pair in @($address.Query.TrimStart('?') -split '&' | Where-Object { $_ })) {
        $key, $value = $pair -split '=', 2
        $query[$key] = [uri]::UnescapeDataString([string]$value)
    }
    $parts = [uri]::UnescapeDataString($address.AbsolutePath).TrimStart('/') -split '/', 2
    $container = $parts[0]
    $name = if ($parts.Count -gt 1) { $parts[1] } else { '' }
    $key = "$container/$name"
    $exists = $Service.Blobs.Contains($key)

    # A name that is taken needs write, also with If-None-Match: the harsher of the answers Azure
    # could give one who may only add.
    $needed = if ($Method -in 'GET', 'HEAD') { @('read') }
    elseif ($query['comp'] -eq 'lease') { @('write') }
    elseif ($query['comp'] -eq 'appendblock' -or -not $exists) { @('write', 'add/action') }
    else { @('write') }
    if (-not (Test-FakeRight $identity $container $needed)) {
        $Service.Refused.Add("$identity $Method $key $($query['comp'])")
        return New-FakeAnswer 403
    }

    if ($query['comp'] -eq 'list') {
        $names = @($Service.Blobs.Keys | Where-Object { $_.StartsWith("$container/$($query['prefix'])") } | Sort-Object)
        $from = if ($query['marker']) { [int]$query['marker'] } else { 0 }
        # Two to a page, so the marker is used.
        $blobs = foreach ($n in @($names | Select-Object -Skip $from -First 2)) {
            $created = $Service.Blobs[$n].Created.UtcDateTime.ToString('R')
            "<Blob><Name>$([System.Security.SecurityElement]::Escape($n.Substring($container.Length + 1)))</Name><Properties><Creation-Time>$created</Creation-Time></Properties></Blob>"
        }
        $next = if ($from + 2 -lt $names.Count) { "$($from + 2)" } else { '' }
        $xml = "<?xml version=`"1.0`" encoding=`"utf-8`"?><EnumerationResults><Blobs>$(-join $blobs)</Blobs><NextMarker>$next</NextMarker></EnumerationResults>"
        return New-FakeAnswer 200 ([System.Text.Encoding]::UTF8.GetPreamble() + [System.Text.Encoding]::UTF8.GetBytes($xml))
    }
    if ($query['comp'] -eq 'lease') {
        if (-not $exists) { return New-FakeAnswer 404 }
        switch ($Headers['x-ms-lease-action']) {
            'acquire' {
                if ($Service.Leases.ContainsKey($key)) { return New-FakeAnswer 409 }
                $Service.Leases[$key] = [guid]::NewGuid().ToString()
                return New-FakeAnswer 201 -Headers @{ 'x-ms-lease-id' = @($Service.Leases[$key]) }
            }
            'renew' { return New-FakeAnswer $(if ($Service.Leases[$key] -eq $Headers['x-ms-lease-id']) { 200 } else { 409 }) }
            'release' { $Service.Leases.Remove($key); return New-FakeAnswer 200 }
        }
    }
    if ($Method -in 'GET', 'HEAD') {
        if (-not $exists) { return New-FakeAnswer 404 }
        return New-FakeAnswer 200 $Service.Blobs[$key].Bytes -Headers @{ ETag = @($Service.Blobs[$key].ETag) }
    }
    if ($Method -ne 'PUT') { return New-FakeAnswer 405 }
    if ($query['comp'] -eq 'appendblock') {
        if (-not $exists) { return New-FakeAnswer 404 }
        $old = $Service.Blobs[$key].Bytes
        if ("$($old.Length)" -ne $Headers['x-ms-blob-condition-appendpos']) { return New-FakeAnswer 412 }
        $Service.Blobs[$key].Bytes = [byte[]](@($old) + @($Body))
    }
    else {
        if ($exists -and $Headers['If-None-Match'] -eq '*') { return New-FakeAnswer 409 }
        $Service.Blobs[$key] = @{ Bytes = [byte[]]@($Body); Created = $Service.Now; ETag = '' }
    }
    $Service.Version++
    $Service.Blobs[$key].ETag = "`"$($Service.Version)`""
    return New-FakeAnswer 201
}

function New-FakeBlobStore {
    <# The real store, talking to the fake service as one identity. #>
    param($Service, [string] $Identity)
    # A closure does not see the functions of the test scope, so the function is captured.
    $answer = ${function:Invoke-FakeBlobHttp}
    $send = { param($Method, $Uri, $Headers, $Body) & $answer $Service $Method $Uri $Headers $Body }.GetNewClosure()
    New-HCSBlobStore -AccountName 'stexample001' -GetToken { $Identity }.GetNewClosure() -Send $send
}
