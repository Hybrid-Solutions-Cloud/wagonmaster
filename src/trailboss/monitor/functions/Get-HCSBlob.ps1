#Requires -Version 7.0

# Storage and web calls. Storage is read with GET. The only write is to the status container.

function Invoke-HCSWeb {
    # One web request that is not Azure management. Returns the status, the bytes and the headers.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('GET', 'PUT', 'POST')][string]$Method,
        [Parameter(Mandatory)][string]$Uri,
        [hashtable]$Header = @{},
        [byte[]]$Body,
        [string]$ContentType
    )
    if (([uri]$Uri).Host -match '(^|\.)management\.(azure\.com|core\.windows\.net)$') { throw 'Azure management is only called through Invoke-HCSArmGet.' }
    $request = @{ Method = $Method; Uri = $Uri; Headers = $Header; SkipHttpErrorCheck = $true; TimeoutSec = 60 }
    if ($null -ne $Body) { $request['Body'] = $Body }
    if ($ContentType) { $request['ContentType'] = $ContentType }
    $response = Invoke-WebRequest @request
    $lastModified = $null
    if ($response.Headers.ContainsKey('Last-Modified')) { $lastModified = [string](@($response.Headers['Last-Modified'])[0]) }
    [pscustomobject]@{
        StatusCode   = [int]$response.StatusCode
        Bytes        = [byte[]]$response.RawContentStream.ToArray()
        LastModified = $lastModified
    }
}

function Get-HCSStorageHeader {
    $token = (Get-AzAccessToken -ResourceUrl 'https://storage.azure.com/').Token
    if ($token -is [securestring]) { $token = [System.Net.NetworkCredential]::new('', $token).Password }
    return @{ Authorization = "Bearer $token"; 'x-ms-version' = '2023-11-03' }
}

function Get-HCSBlobUri {
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)][string]$Container, [string]$Name)
    $uri = "https://$Account.blob.core.windows.net/$Container"
    if ($Name) { $uri += '/' + (($Name.Split('/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/') }
    return $uri
}

function Get-HCSBlob {
    # Reads one blob. Returns $null when it does not exist. Any other fault is thrown.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)][string]$Container, [Parameter(Mandatory)][string]$Name)
    $response = Invoke-HCSWeb -Method GET -Uri (Get-HCSBlobUri -Account $Account -Container $Container -Name $Name) -Header (Get-HCSStorageHeader)
    if ($response.StatusCode -eq 404) { return $null }
    if ($response.StatusCode -ne 200) { throw "Storage answered HTTP $($response.StatusCode) for a blob in '$Container'." }
    return $response
}

function Get-HCSBlobName {
    # The names of the blobs under a prefix.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)][string]$Container, [string]$Prefix = '')
    $marker = ''
    do {
        $uri = (Get-HCSBlobUri -Account $Account -Container $Container) + '?restype=container&comp=list&prefix=' + [uri]::EscapeDataString($Prefix)
        if ($marker) { $uri += '&marker=' + [uri]::EscapeDataString($marker) }
        $response = Invoke-HCSWeb -Method GET -Uri $uri -Header (Get-HCSStorageHeader)
        if ($response.StatusCode -ne 200) { throw "Storage answered HTTP $($response.StatusCode) when listing '$Container'." }
        $text = [System.Text.Encoding]::UTF8.GetString($response.Bytes).TrimStart([char]0xFEFF)
        $xml = [xml]$text
        foreach ($node in $xml.SelectNodes('/EnumerationResults/Blobs/Blob/Name')) { $node.InnerText }
        $next = $xml.SelectSingleNode('/EnumerationResults/NextMarker')
        $marker = if ($next) { $next.InnerText } else { '' }
    } while ($marker)
}

function Write-HCSStatusBlob {
    # Writes one block blob to the status container. There is no container parameter on purpose.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Account, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Byte)
    if (@($Name.Split('/')) -contains '..') { throw 'A blob name may not climb out of the status container.' }
    $header = Get-HCSStorageHeader
    $header['x-ms-blob-type'] = 'BlockBlob'
    $response = Invoke-HCSWeb -Method PUT -Uri (Get-HCSBlobUri -Account $Account -Container 'status' -Name $Name) -Header $header -Body $Byte -ContentType 'application/octet-stream'
    if ($response.StatusCode -ne 201) { throw "Storage answered HTTP $($response.StatusCode) when writing to 'status'." }
}
