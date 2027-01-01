#Requires -Version 7.0

# Small helpers shared by the monitor functions.

function Get-HCSValue {
    # Reads a dotted path from a parsed JSON object or dictionary. Missing parts give $null.
    param($InputObject, [Parameter(Mandatory)][string]$Path)
    $current = $InputObject
    foreach ($part in $Path.Split('.')) {
        if ($null -eq $current) { return $null }
        if ($current -is [System.Collections.IDictionary]) {
            $current = if ($current.Contains($part)) { $current[$part] } else { $null }
        }
        else {
            $property = $current.PSObject.Properties[$part]
            $current = if ($property) { $property.Value } else { $null }
        }
    }
    return $current
}

function Get-HCSList {
    # The value at a path as a list. Missing gives nothing, so @() around it is empty.
    param($InputObject, [Parameter(Mandatory)][string]$Path)
    $value = Get-HCSValue -InputObject $InputObject -Path $Path
    if ($null -ne $value) { @($value) }
}

function ConvertTo-HCSUtc {
    # A time from Azure or a file as a UTC DateTime, or $null when it is missing or not a time.
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetimeoffset]) { return $Value.UtcDateTime }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) { return [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc) }
        return $Value.ToUniversalTime()
    }
    $parsed = [datetimeoffset]::MinValue
    $style = [System.Globalization.DateTimeStyles]::AssumeUniversal
    if ([datetimeoffset]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, $style, [ref]$parsed)) { return $parsed.UtcDateTime }
    return $null
}

function ConvertTo-HCSTimeText {
    # A time as it is written to status files, or $null.
    param($Value)
    $utc = ConvertTo-HCSUtc $Value
    if ($null -eq $utc) { return $null }
    return $utc.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture)
}

function Get-HCSShortHash {
    # Eight hex characters of SHA-256. Used so that alert keys carry no ID or file name.
    param([Parameter(Mandatory)][string]$Text)
    $bytes = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($Text))
    return [System.Convert]::ToHexString($bytes).Substring(0, 8).ToLowerInvariant()
}

function Protect-HCSText {
    # Takes secrets, addresses and IDs out of text before it is posted or stored.
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $clean = $Text
    if ($clean -match 'Bearer |sig=|AccountKey=|webhook\.office\.com|logic\.azure\.com|powerplatform\.com') { return '[redacted]' }
    $clean = $clean -replace '(?i)\b[a-z][a-z0-9+.-]*://\S+', '[address]'
    $clean = $clean -replace '(?i)/subscriptions/[^\s"'',;]+', '[id]'
    $clean = $clean -replace '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b', '[id]'
    $clean = $clean -replace '\b(?:\d{1,3}\.){3}\d{1,3}\b', '[address]'
    if ($clean.Length -gt 300) { $clean = $clean.Substring(0, 300) + '...' }
    return $clean
}
