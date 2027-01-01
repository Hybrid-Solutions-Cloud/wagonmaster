#Requires -Version 7.0

# Strict JSON reader for Trailboss files. ConvertFrom-Json is not used for them, because it
# turns date strings into dates and accepts the same property name twice without a word.

function ConvertFrom-HCSJsonElement {
    param([System.Text.Json.JsonElement] $Element, [string] $Path)

    switch ($Element.ValueKind.ToString()) {
        'Object' {
            # Names are case sensitive, as they are in JSON.
            $map = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
            foreach ($property in $Element.EnumerateObject()) {
                if ($map.Contains($property.Name)) { throw "$Path holds the name '$($property.Name)' twice." }
                $map[$property.Name] = ConvertFrom-HCSJsonElement -Element $property.Value -Path "$Path.$($property.Name)"
            }
            return $map
        }
        'Array' {
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($item in $Element.EnumerateArray()) {
                $list.Add((ConvertFrom-HCSJsonElement -Element $item -Path "$Path[$($list.Count)]"))
            }
            return , $list.ToArray()
        }
        'String' { return $Element.GetString() }
        'Number' {
            $whole = [long]0
            if ($Element.TryGetInt64([ref]$whole)) { return $whole }
            return $Element.GetDouble()
        }
        'True' { return $true }
        'False' { return $false }
        default { return $null }
    }
}

function ConvertFrom-HCSJsonByte {
    <# Parses the bytes of a UTF-8 JSON file into ordered dictionaries, arrays and plain values. #>
    param([Parameter(Mandatory)] [byte[]] $Byte)

    $start = 0
    if ($Byte.Length -ge 3 -and $Byte[0] -eq 0xEF -and $Byte[1] -eq 0xBB -and $Byte[2] -eq 0xBF) { $start = 3 }
    $text = [System.Text.UTF8Encoding]::new($false, $true).GetString($Byte, $start, $Byte.Length - $start)
    $document = [System.Text.Json.JsonDocument]::Parse($text)
    try { return ConvertFrom-HCSJsonElement -Element $document.RootElement -Path '$' }
    finally { $document.Dispose() }
}

function Get-HCSByteHash {
    <# SHA-256 over bytes as stored, lower case hex. This is the plan hash. #>
    param([Parameter(Mandatory)] [byte[]] $Byte)

    # SHA256.HashData and Convert.ToHexString need .NET 5, and PowerShell 7.0 runs on .NET Core 3.1.
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [System.BitConverter]::ToString($sha.ComputeHash($Byte)).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
