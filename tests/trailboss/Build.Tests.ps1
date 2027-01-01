#Requires -Version 7.0
<#
.SYNOPSIS
    Tests for the Trailboss plan builder. Fictional samples only, no Azure.
#>

BeforeAll {
    $root = Join-Path $PSScriptRoot '../..'
    $script:build = Join-Path $root 'src/trailboss/plan/New-WagonmasterTrailbossPlan.ps1'
    $script:export = Join-Path $root 'samples/manifest-export'
    $script:decisions = Join-Path $root 'samples/trailboss/decisions.json'
    $script:good = Join-Path $root 'samples/trailboss/plans/good.json'
    . (Join-Path $root 'src/trailboss/plan/functions/ConvertFrom-HCSJsonByte.ps1')

    $script:machines = Get-Content (Join-Path $script:export 'json/Discovery_VMware_Machines.json') -Raw | ConvertFrom-Json

    function Invoke-Build($Out, $Decision = $script:decisions, $At = '2030-01-01T09:00:00Z', [switch]$DryRun) {
        & $script:build -ExportPath $script:export -DecisionPath $Decision -OutputPath $Out `
            -ExportedBy 'engineer.one@iic.example' -ExportedAt $At -DryRun:$DryRun
    }
    function Read-Decision { ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes($script:decisions)) }
    function Save-Decision($Decision) {
        $path = Join-Path $TestDrive "$([guid]::NewGuid()).json"
        ConvertTo-Json -InputObject $Decision -Depth 20 | Set-Content -LiteralPath $path
        return $path
    }
}

Describe 'Plan builder' {
    BeforeAll {
        $script:out = Join-Path $TestDrive 'out'
        $script:results = @(Invoke-Build $script:out)
        $script:wave1 = Get-Content (Join-Path $script:out 'wave-01/plan.json') -Raw | ConvertFrom-Json
        $script:wave2 = Get-Content (Join-Path $script:out 'wave-02/plan.json') -Raw | ConvertFrom-Json
        $script:all = @($script:wave1.servers) + @($script:wave2.servers)
        $script:decided = @((Read-Decision).waves | ForEach-Object { $_.servers })
    }

    It 'writes one plan for each wave' {
        $script:results.Wave | Should -Be @('wave-01', 'wave-02')
        $script:results.Action | Should -Be @('written', 'written')
    }

    It 'gives the same bytes as the good sample' {
        $built = (Get-FileHash (Join-Path $script:out 'wave-02/plan.json')).Hash
        $built | Should -Be (Get-FileHash $script:good).Hash
    }

    It 'takes machine ID, disks and cards from the export' {
        foreach ($server in $script:all) {
            $machine = $script:machines | Where-Object id -EQ $server.machineId
            $machine.properties.displayName | Should -Be $server.name
            $server.appliance | Should -Be 'iic-appliance-vmware'
            if ($server.type -eq 'watchOnly') { continue }
            $server.disks.uuid | Should -Be $machine.properties.disks.uuid
            $server.nics.nicId | Should -Be $machine.properties.networkAdapters.nicId
        }
    }

    It 'takes order, size, address, subnet and disks left out from the decision file' {
        foreach ($server in $script:all) {
            $decision = $script:decided | Where-Object { $_.name -eq $server.name }
            $server.order | Should -Be $decision.order
            if ($server.type -eq 'watchOnly') { continue }
            $server.target.size | Should -Be $decision.target.size
            $server.nics[0].ip | Should -Be $decision.nics[0].ip
            $server.nics[0].subnet | Should -Be $decision.target.subnet
            @($server.disks | Where-Object { -not $_.replicate }).copiedTo | Should -Be @($decision['leftOut'] | Where-Object { $_ } | ForEach-Object { $_.copiedTo })
        }
    }

    It 'takes the approvers from the decision file and the project from the export' {
        $script:wave1.approvers.name | Should -Be (Read-Decision).approvers.name
        $script:wave1.settings.migrateProject | Should -Be 'iic-migrate'
        $script:wave1.settings.migrateResourceGroup | Should -Be 'rg-iic-migrate-01'
    }

    It 'puts a server after the one it depends on' {
        $script:wave1.servers.name | Should -Be @('iic-app-022', 'iic-app-004')
    }

    It 'leaves out a dependency on an earlier wave, which is over by then' {
        ($script:wave2.servers | Where-Object name -EQ 'iic-file-001').dependsOn | Should -Be @('iic-app-024')
    }

    It 'leaves the file alone when only the time would change' {
        $before = (Get-FileHash (Join-Path $script:out 'wave-01/plan.json')).Hash
        $again = @(Invoke-Build $script:out -At '2031-05-05T05:05:05Z')
        $again.Action | Should -Be @('unchanged', 'unchanged')
        $again[0].Hash | Should -Be $before.ToLowerInvariant()
        (Get-FileHash (Join-Path $script:out 'wave-01/plan.json')).Hash | Should -Be $before
    }

    It 'shows what changed against the file it replaces' {
        $decision = Read-Decision
        $decision.waves[0].servers[0].target.size = 'Standard_D8s_v5'
        $new = @(Invoke-Build $script:out -Decision (Save-Decision $decision))
        $new[0].Action | Should -Be 'written'
        $new[0].Changes.Path | Should -Contain '$.servers(iic-app-004).target.size'
    }
}

Describe 'Plan builder dry run' {
    It 'writes nothing and gives the hash that a real run would' {
        $out = Join-Path $TestDrive 'dry'
        $results = @(Invoke-Build $out -DryRun)
        Test-Path $out | Should -BeFalse
        $results.Action | Should -Be @('wouldWrite', 'wouldWrite')
        $results[1].Hash | Should -Be (Get-FileHash $script:good).Hash.ToLowerInvariant()
    }
}

Describe 'Plan builder refusals' {
    It 'writes nothing when <Name>' -ForEach @(
        @{ Name = 'a server is not in the export'; Expect = '*not found in the export*'; Change = { param($d) $d.waves[1].servers[1].name = 'nobody' } }
        @{ Name = 'a left out disk is not in the export'; Expect = '*0 disks called*'; Change = { param($d) $d.waves[1].servers[0].leftOut[0].disk = 'Hard disk 9' } }
        @{ Name = 'a card has no decision'; Expect = '*has no entry in nics*'; Change = { param($d) $d.waves[0].servers[0].nics = @() } }
        @{ Name = 'a decision key is misspelled'; Expect = '*leftout is not known*'; Change = { param($d) $d.waves[0].servers[0].leftout = @() } }
        @{ Name = 'one machine is planned in two waves'; Expect = '*used by more than one server*'; Change = { param($d)
                $copy = [ordered]@{ name = 'other'; type = 'watchOnly'; order = 40; machineId = $d.waves[1].servers[2].machineId }
                $d.waves[0].servers += $copy } }
        @{ Name = 'an address is used in two waves'; Expect = '*more than one server*'; Change = { param($d) $d.waves[1].servers[1].nics[0].ip = '192.0.2.10' } }
        @{ Name = 'a server depends on a later wave'; Expect = '*later wave*'; Change = { param($d) $d.waves[0].servers[0].dependsOn = @('iic-file-001') } }
        @{ Name = 'a server is in two waves'; Expect = '*listed twice*'; Change = { param($d) $d.waves[1].servers[1].name = 'iic-app-022' } }
        @{ Name = 'the second wave fails the check'; Expect = '*fixed IPv4*'; Change = { param($d) $d.waves[1].servers[1].nics[0].ip = 'auto' } }
        @{ Name = 'a wave name is a path'; Expect = '*folder name*'; Change = { param($d) $d.waves[0].wave = '..' } }
    ) {
        $decision = Read-Decision
        & $Change $decision
        $out = Join-Path $TestDrive "refused-$([guid]::NewGuid())"
        { Invoke-Build $out -Decision (Save-Decision $decision) } | Should -Throw $Expect
        Test-Path $out | Should -BeFalse
    }

    It 'refuses an export whose machine dataset did not finish' {
        $copy = Join-Path $TestDrive 'partial'
        Copy-Item $script:export $copy -Recurse
        $manifest = Get-Content (Join-Path $copy '_Manifest.json') -Raw
        $manifest -replace '("Dataset": "Discovery_VMware_Machines",\s+"Records": \d+,\s+"Status": )"OK"', '$1"Partial"' |
            Set-Content (Join-Path $copy '_Manifest.json')
        { & $script:build -ExportPath $copy -DecisionPath $script:decisions -OutputPath (Join-Path $TestDrive 'p') -ExportedBy 'a@iic.example' } |
            Should -Throw '*no complete dataset*'
    }
}
