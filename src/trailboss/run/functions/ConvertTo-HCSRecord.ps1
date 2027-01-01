#Requires -Version 7.0

# Small helpers for records: reading values, times and what may be written to a record.

function Get-HCSMember {
    <# Reads a name from a hashtable or an object. A name that is not there gives $null. #>
    param($From, [Parameter(Mandatory)] [string] $Name)
    if ($null -eq $From) { return $null }
    if ($From -is [System.Collections.IDictionary]) {
        if ($From.Contains($Name)) { return $From[$Name] }
        return $null
    }
    $property = $From.PSObject.Properties[$Name]
    if ($property) { return $property.Value }
    return $null
}

function ConvertTo-HCSTime {
    <# A time from a record, or $null when the text is not a time with a zone. #>
    param($Text)
    if ($Text -isnot [string] -or $Text -notmatch '(Z|[+-]\d\d:\d\d)$') { return $null }
    $value = [System.DateTimeOffset]::MinValue
    if ([System.DateTimeOffset]::TryParse($Text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$value)) { return $value }
    return $null
}

function Format-HCSTime {
    param([Parameter(Mandatory)] [System.DateTimeOffset] $Time)
    return $Time.UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ", [cultureinfo]::InvariantCulture)
}

# Specification section 10: never logged. A value that holds one of these is replaced.
$script:HCSSecretPattern = 'Bearer\s|[?&]sig=|AccountKey=|webhook\.office\.com|\.logic\.azure\.com|\.api\.powerplatform\.com'

function Protect-HCSRecord {
    <# Returns a copy of a value with every secret looking string replaced. Sets $State.Redacted. #>
    param($Value, [Parameter(Mandatory)] [hashtable] $State)

    if ($Value -is [string]) {
        if ($Value -match $script:HCSSecretPattern) { $State.Redacted = $true; return '[redacted]' }
        return $Value
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = [ordered]@{}
        foreach ($name in @($Value.Keys)) { $copy[$name] = Protect-HCSRecord -Value $Value[$name] -State $State }
        return $copy
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $copy = [ordered]@{}
        foreach ($property in $Value.PSObject.Properties) { $copy[$property.Name] = Protect-HCSRecord -Value $property.Value -State $State }
        return $copy
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        return , @(foreach ($item in $Value) { Protect-HCSRecord -Value $item -State $State })
    }
    return $Value
}

function ConvertTo-HCSRecord {
    <# One record as one line of JSON in UTF-8 bytes, with secrets replaced. #>
    param([Parameter(Mandatory)] [System.Collections.IDictionary] $Record)

    $state = @{ Redacted = $false }
    $clean = Protect-HCSRecord -Value $Record -State $state
    if ($state.Redacted) { $clean['redacted'] = $true }
    $line = (ConvertTo-Json -InputObject $clean -Depth 20 -Compress) + "`n"
    return , [System.Text.Encoding]::UTF8.GetBytes($line)
}
