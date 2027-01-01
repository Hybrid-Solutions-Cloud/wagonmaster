#Requires -Version 7.0

# Shows what changed between two versions of a plan file. List items are matched by what names
# them (server name, disk uuid, card ID, approver name, job), so moving one is not a change.

function Add-HCSFlatValue {
    param($Value, [string] $Path, [System.Collections.IDictionary] $Into)

    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($name in @($Value.Keys)) { Add-HCSFlatValue -Value $Value[$name] -Path "$Path.$name" -Into $Into }
        if ($Value.Count -eq 0) { $Into[$Path] = '{}' }
        return
    }
    if ($Value -is [array] -and $Value.Count -gt 0 -and @($Value | Where-Object { $_ -isnot [System.Collections.IDictionary] }).Count -eq 0) {
        for ($i = 0; $i -lt $Value.Count; $i++) {
            $key = "$i"
            foreach ($name in 'name', 'uuid', 'nicId', 'job') {
                if ($Value[$i].Contains($name)) { $key = [string]$Value[$i][$name]; break }
            }
            if ($Into.Contains("$Path($key)")) { $key = "$key#$i" }
            $Into["$Path($key)"] = 'present'
            Add-HCSFlatValue -Value $Value[$i] -Path "$Path($key)" -Into $Into
        }
        return
    }
    $Into[$Path] = ConvertTo-Json -InputObject $Value -Compress -Depth 20
}

function Compare-HCSPlan {
    <# Returns one object for each value that was added, removed or changed. #>
    param($Previous, $Current)

    $before = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
    $after = [System.Collections.Specialized.OrderedDictionary]::new([System.StringComparer]::Ordinal)
    Add-HCSFlatValue -Value $Previous -Path '$' -Into $before
    Add-HCSFlatValue -Value $Current -Path '$' -Into $after

    foreach ($path in @($before.Keys)) {
        if (-not $after.Contains($path)) { [pscustomobject]@{ Change = 'removed'; Path = $path; Old = $before[$path]; New = $null } }
        elseif ($before[$path] -cne $after[$path]) { [pscustomobject]@{ Change = 'changed'; Path = $path; Old = $before[$path]; New = $after[$path] } }
    }
    foreach ($path in @($after.Keys)) {
        if (-not $before.Contains($path)) { [pscustomobject]@{ Change = 'added'; Path = $path; Old = $null; New = $after[$path] } }
    }
}
