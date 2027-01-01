#Requires -Version 7.0

<#
    The store of Trailboss Run over the Blob service REST API, with Microsoft Entra tokens only
    (shared key access is off on the account). It is the only code that talks to storage.

    Operations used: Get Blob, Get Blob Properties, List Blobs, Put Blob, Append Block, Lease Blob.
    Nothing is deleted. The token is never logged.
#>

$script:HCSStorageVersion = '2023-11-03'

function ConvertTo-HCSBlobUri {
    param([string] $Endpoint, [string] $Container, [string] $Name)
    $path = (@($Name -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/'
    return "$Endpoint/$Container/$path"
}

function Get-HCSHeader {
    param($Response, [string] $Name)
    return [string](@($Response.Headers[$Name]) | Select-Object -First 1)
}

function New-HCSBlobStore {
    <#
    .PARAMETER GetToken
        Returns an access token for https://storage.azure.com/ as a string or SecureString.
    .PARAMETER Send
        Sends one request: (method, uri, headers, body). The tests replace it.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Builds an object in memory.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Used inside the closures below.')]
    param(
        [Parameter(Mandatory)] [ValidatePattern('^[a-z0-9]{3,24}$')] [string] $AccountName,
        [Parameter(Mandatory)] [scriptblock] $GetToken,
        [scriptblock] $Send = {
            param($Method, $Uri, $Headers, $Body)
            $request = @{ Method = $Method; Uri = $Uri; Headers = $Headers; SkipHttpErrorCheck = $true }
            if ($null -ne $Body) { $request.Body = $Body; $request.ContentType = 'application/octet-stream' }
            Invoke-WebRequest @request
        }
    )

    $endpoint = "https://$AccountName.blob.core.windows.net"
    $version = $script:HCSStorageVersion
    $call = {
        param($Method, $Uri, [hashtable] $More = @{}, $Body)
        $token = & $GetToken
        if ($token -is [securestring]) { $token = [System.Net.NetworkCredential]::new('', $token).Password }
        $headers = @{ Authorization = "Bearer $token"; 'x-ms-version' = $version; 'x-ms-date' = [datetime]::UtcNow.ToString('R') }
        foreach ($name in $More.Keys) { $headers[$name] = $More[$name] }
        & $Send $Method $Uri $headers $Body
    }.GetNewClosure()

    # The blocks below run later, so what they use is captured in each closure.
    $uriOf = ${function:ConvertTo-HCSBlobUri}
    $header = ${function:Get-HCSHeader}
    $fail = { param($What, $Response) throw "Storage answered $([int]$Response.StatusCode) to $What." }

    $putNew = {
        param($Container, $Name, [byte[]] $Bytes)
        $uri = & $uriOf $endpoint $Container $Name
        $response = & $call 'PUT' $uri @{ 'x-ms-blob-type' = 'BlockBlob'; 'If-None-Match' = '*' } $Bytes
        if ([int]$response.StatusCode -eq 201) { return $true }
        if ([int]$response.StatusCode -in 409, 412) { return $false }
        # One who may only add can get 403 for a name that is taken: writing over it is a right
        # it does not have. Which status Azure gives then is not documented.
        if ([int]$response.StatusCode -eq 403 -and [int](& $call 'HEAD' $uri).StatusCode -eq 200) { return $false }
        & $fail "creating $Container/$Name" $response
    }.GetNewClosure()

    @{
        Get = {
            param($Container, $Name)
            $response = & $call 'GET' (& $uriOf $endpoint $Container $Name)
            if ([int]$response.StatusCode -eq 404) { return $null }
            if ([int]$response.StatusCode -ne 200) { & $fail "reading $Container/$Name" $response }
            $bytes = [byte[]]$response.RawContentStream.ToArray()
            @{ Bytes = $bytes; ETag = (& $header $response 'ETag'); Length = $bytes.Length }
        }.GetNewClosure()
        List = {
            param($Container, $Prefix)
            $marker = ''
            do {
                $uri = "$endpoint/$Container`?restype=container&comp=list&prefix=$([uri]::EscapeDataString($Prefix))"
                if ($marker) { $uri += "&marker=$([uri]::EscapeDataString($marker))" }
                $response = & $call 'GET' $uri
                if ([int]$response.StatusCode -ne 200) { & $fail "listing $Container" $response }
                $xml = [xml][System.Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()).TrimStart([char]0xFEFF)
                foreach ($blob in @($xml.SelectNodes('/EnumerationResults/Blobs/Blob'))) {
                    [pscustomobject]@{
                        Name    = $blob.SelectSingleNode('Name').InnerText
                        Created = [System.DateTimeOffset]::Parse($blob.SelectSingleNode('Properties/Creation-Time').InnerText, [cultureinfo]::InvariantCulture)
                    }
                }
                $next = $xml.SelectSingleNode('/EnumerationResults/NextMarker')
                $marker = if ($next) { $next.InnerText } else { '' }
            } while ($marker)
        }.GetNewClosure()
        PutNew = $putNew
        Put = {
            param($Container, $Name, [byte[]] $Bytes)
            $response = & $call 'PUT' (& $uriOf $endpoint $Container $Name) @{ 'x-ms-blob-type' = 'BlockBlob' } $Bytes
            if ([int]$response.StatusCode -ne 201) { & $fail "writing $Container/$Name" $response }
        }.GetNewClosure()
        Append = {
            param($Container, $Name, [byte[]] $Bytes, [long] $Position)
            $uri = & $uriOf $endpoint $Container $Name
            if ($Position -eq 0) {
                $response = & $call 'PUT' $uri @{ 'x-ms-blob-type' = 'AppendBlob'; 'If-None-Match' = '*' } ([byte[]]@())
                # 403, 409 or 412: it may be there already. Appending below says which: it fails on a
                # position that does not match, and again with 403 without the right to add.
                if ([int]$response.StatusCode -notin 201, 403, 409, 412) { & $fail "creating $Container/$Name" $response }
            }
            $response = & $call 'PUT' "$uri`?comp=appendblock" @{ 'x-ms-blob-condition-appendpos' = "$Position" } $Bytes
            if ([int]$response.StatusCode -eq 201) { return $true }
            if ([int]$response.StatusCode -in 409, 412) { return $false }
            & $fail "appending to $Container/$Name" $response
        }.GetNewClosure()
        ETag = {
            param($Container, $Name)
            $response = & $call 'HEAD' (& $uriOf $endpoint $Container $Name)
            if ([int]$response.StatusCode -ne 200) { & $fail "reading $Container/$Name" $response }
            & $header $response 'ETag'
        }.GetNewClosure()
        AcquireLease = {
            param($Container, $Name)
            $uri = (& $uriOf $endpoint $Container $Name) + '?comp=lease'
            $ask = @{ 'x-ms-lease-action' = 'acquire'; 'x-ms-lease-duration' = '60' }
            $response = & $call 'PUT' $uri $ask
            if ([int]$response.StatusCode -eq 404) {
                [void](& $putNew $Container $Name ([byte[]]@()))
                $response = & $call 'PUT' $uri $ask
            }
            if ([int]$response.StatusCode -eq 201) { return & $header $response 'x-ms-lease-id' }
            if ([int]$response.StatusCode -eq 409) { return $null }
            & $fail "leasing $Container/$Name" $response
        }.GetNewClosure()
        RenewLease = {
            param($Container, $Name, $Id)
            $response = & $call 'PUT' ((& $uriOf $endpoint $Container $Name) + '?comp=lease') @{ 'x-ms-lease-action' = 'renew'; 'x-ms-lease-id' = $Id }
            [int]$response.StatusCode -eq 200
        }.GetNewClosure()
        ReleaseLease = {
            param($Container, $Name, $Id)
            [void](& $call 'PUT' ((& $uriOf $endpoint $Container $Name) + '?comp=lease') @{ 'x-ms-lease-action' = 'release'; 'x-ms-lease-id' = $Id })
        }.GetNewClosure()
    }
}
