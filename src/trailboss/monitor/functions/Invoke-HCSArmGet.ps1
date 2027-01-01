#Requires -Version 7.0

# Every call the monitor makes to Azure management goes through Invoke-HCSArmGet.
# The method is written here as a literal, so no caller can send anything but GET.

function Invoke-HCSArmGet {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$RetryDelaySecond = 2
    )
    $attempt = 0
    while ($true) {
        $attempt++
        $target = if ($Path -match '^https://') {
            if (([uri]$Path).Host -ne 'management.azure.com') { throw 'A next page link points outside Azure management. It was not followed.' }
            @{ Uri = $Path }
        }
        else { @{ Path = $Path } }
        $response = Invoke-AzRestMethod @target -Method GET
        $status = [int]$response.StatusCode
        if ($status -ge 200 -and $status -lt 300) {
            if ([string]::IsNullOrWhiteSpace($response.Content)) { return $null }
            return ($response.Content | ConvertFrom-Json -Depth 100)
        }
        if ($status -in @(429, 500, 502, 503, 504) -and $attempt -lt 4) {
            Start-Sleep -Seconds ($RetryDelaySecond * $attempt)
            continue
        }
        $code = ''
        try { $code = [string](Get-HCSValue -InputObject ($response.Content | ConvertFrom-Json -Depth 20) -Path 'error.code') }
        catch { Write-Verbose 'The error body was not JSON.' }
        $exception = [System.Exception]::new("HTTP $status $code".Trim())
        $exception.Data['StatusCode'] = $status
        throw $exception
    }
}

function Get-HCSArmList {
    # All items of a list call, following nextLink.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $next = $Path
    while ($next) {
        $body = Invoke-HCSArmGet -Path $next
        if ($null -eq $body) { break }
        Get-HCSList -InputObject $body -Path 'value'
        $next = [string](Get-HCSValue -InputObject $body -Path 'nextLink')
    }
}
