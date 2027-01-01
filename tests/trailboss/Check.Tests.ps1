#Requires -Version 7.0
<#
.SYNOPSIS
    Tests for the Trailboss plan file check, hash and compare. Fictional samples only, no Azure.
#>

BeforeDiscovery {
    # One change to the good plan for each rule, and the words the fault has to hold.
    $script:cases = @(
        @{ Name = 'a missing field'; Change = { param($p) $p.Remove('wave') }; Expect = '$.wave is missing' }
        @{ Name = 'a placeholder'; Change = { param($p) $p.servers[0].target.size = '<size>' }; Expect = 'placeholder' }
        @{ Name = 'a misspelled field'; Change = { param($p) $p.servers[0].target.zones = '1' }; Expect = 'zones is not a field' }
        @{ Name = 'a wrong type'; Change = { param($p) $p.servers[0].order = '10' }; Expect = 'order is missing a value or has the wrong type' }
        @{ Name = 'a wave name with a path'; Change = { param($p) $p.wave = '../x' }; Expect = '$.wave holds characters' }
        @{ Name = 'a server name with a path'; Change = { param($p) $p.servers[0].name = 'a/b' }; Expect = 'name holds characters' }
        @{ Name = 'an unknown module'; Change = { param($p) $p.modules.other = '0.1' }; Expect = "Unknown module 'other'" }
        @{ Name = 'another major version'; Change = { param($p) $p.modules['vmware-agentless'] = '1.0' }; Expect = 'Major version 0 is needed' }
        @{ Name = 'a module that is needed and not listed'; Change = { param($p) $p.modules.Remove('files-windows-anf') }; Expect = "need the module 'files-windows-anf'" }
        @{ Name = 'a server name twice'; Change = { param($p) $p.servers[2].name = 'IIC-APP-024' }; Expect = 'appears twice' }
        @{ Name = 'a machine ID twice'; Change = { param($p) $p.servers[2].machineId = $p.servers[0].machineId }; Expect = 'Machine ID' }
        @{ Name = 'an unknown dependency'; Change = { param($p) $p.servers[0].dependsOn = @('nobody') }; Expect = "depends on 'nobody'" }
        @{ Name = 'a dependency on itself'; Change = { param($p) $p.servers[0].dependsOn = @($p.servers[0].name) }; Expect = 'Circular dependency' }
        @{ Name = 'an unknown type'; Change = { param($p) $p.servers[0].type = 'other' }; Expect = 'type has to be' }
        @{ Name = 'no operating system disk'; Change = { param($p) $p.servers[0].disks[0].isOs = $false }; Expect = 'exactly one disk with isOs' }
        @{ Name = 'two operating system disks'; Change = { param($p) $p.servers[0].disks[1].isOs = $true }; Expect = 'exactly one disk with isOs' }
        @{ Name = 'a disk twice'; Change = { param($p) $p.servers[0].disks[1].uuid = $p.servers[0].disks[0].uuid }; Expect = 'lists the disk' }
        @{ Name = 'a disk left out of an ordinary server'; Change = { param($p) $p.servers[0].disks[1].replicate = $false }; Expect = 'only on a data disk of a file server' }
        @{ Name = 'a left out disk with no share'; Change = { param($p) $p.servers[1].disks[1].Remove('copiedTo') }; Expect = 'has no copiedTo' }
        @{ Name = 'an automatic address'; Change = { param($p) $p.servers[0].nics[0].ip = 'auto' }; Expect = 'fixed IPv4 address' }
        @{ Name = 'an address that is not one'; Change = { param($p) $p.servers[0].nics[0].ip = '192.0.2.300' }; Expect = 'fixed IPv4 address' }
        @{ Name = 'no primary card'; Change = { param($p) $p.servers[0].nics[0].selection = 'Secondary' }; Expect = 'selection Primary' }
        @{ Name = 'a clustered availability group member'; Change = { param($p) $p.servers[0].type = 'agMember'; $p.servers[0].ag = [ordered]@{ group = 'g'; cluster = 'wsfc'; movesInThisWave = @() } }; Expect = "cluster has to be 'none'" }
        @{ Name = 'an approver twice'; Change = { param($p) $p.approvers[1].name = $p.approvers[0].name }; Expect = 'listed twice' }
        @{ Name = 'an unknown gate'; Change = { param($p) $p.approvers[0].gates = @('planReview', 'G9') }; Expect = "unknown gate 'G9'" }
        @{ Name = 'a limit of zero'; Change = { param($p) $p.settings.maxMigratingAtOnce = [long]0 }; Expect = 'maxMigratingAtOnce has to be 1 or more' }
    )
    $script:badFiles = @(
        @{ File = 'bad-unknown-schema.json'; Expect = 'Unknown schema' }
        @{ File = 'bad-duplicate-address.json'; Expect = "Address '192.0.2.21' appears twice" }
        @{ File = 'bad-circular-dependency.json'; Expect = 'Circular dependency' }
        @{ File = 'bad-file-server-data-disk-replicated.json'; Expect = 'copied and not replicated' }
        @{ File = 'bad-only-exporter-reviews.json'; Expect = 'could never be approved' }
    )
}

BeforeAll {
    $root = Join-Path $PSScriptRoot '../..'
    $script:source = Join-Path $root 'src/trailboss/plan'
    $script:check = Join-Path $script:source 'Test-WagonmasterTrailbossPlan.ps1'
    $script:plans = Join-Path $root 'samples/trailboss/plans'
    $script:good = Join-Path $script:plans 'good.json'
    . (Join-Path $script:source 'functions/ConvertFrom-HCSJsonByte.ps1')
    . (Join-Path $script:source 'functions/Test-HCSPlan.ps1')

    function Read-Good { ConvertFrom-HCSJsonByte -Byte ([System.IO.File]::ReadAllBytes($script:good)) }
    function Save-Plan($Plan, $Name) {
        $path = Join-Path $TestDrive $Name
        ConvertTo-Json -InputObject $Plan -Depth 20 | Set-Content -LiteralPath $path
        return $path
    }
}

Describe 'Plan file check' {
    It 'accepts the good sample plan' {
        $result = & $script:check -Path $script:good
        $LASTEXITCODE | Should -Be 0
        $result.Errors | Should -BeNullOrEmpty
        $result.Valid | Should -BeTrue
    }

    It 'refuses <File>' -ForEach $script:badFiles {
        $result = & $script:check -Path (Join-Path $script:plans $File)
        $LASTEXITCODE | Should -Be 1
        $result.Valid | Should -BeFalse
        ($result.Errors -join "`n") | Should -BeLike "*$Expect*"
    }

    It 'refuses <Name>' -ForEach $script:cases {
        $plan = Read-Good
        & $Change $plan
        $faults = @(Test-HCSPlan -Plan $plan) -join "`n"
        $faults.Contains($Expect) | Should -BeTrue -Because $faults
    }

    It 'refuses a file that is not JSON' {
        $path = Join-Path $TestDrive 'broken.json'
        Set-Content -LiteralPath $path -Value '{ "schema": 1,'
        $result = & $script:check -Path $path
        $result.Valid | Should -BeFalse
        $result.Errors[0] | Should -BeLike 'The file cannot be read as JSON*'
    }

    It 'refuses a name given twice in one object' {
        $path = Join-Path $TestDrive 'twice.json'
        Set-Content -LiteralPath $path -Value '{ "schema": 1, "schema": 1 }'
        (& $script:check -Path $path).Errors[0] | Should -BeLike '*twice*'
    }
}

Describe 'Plan hash' {
    It 'is SHA-256 of the file as stored, in lower case hex' {
        $expected = (Get-FileHash -LiteralPath $script:good -Algorithm SHA256).Hash.ToLowerInvariant()
        (& $script:check -Path $script:good).Hash | Should -BeExactly $expected
    }

    It 'includes a byte order mark, which the reader accepts' {
        $path = Join-Path $TestDrive 'bom.json'
        [System.IO.File]::WriteAllBytes($path, [byte[]](0xEF, 0xBB, 0xBF) + [System.IO.File]::ReadAllBytes($script:good))
        $result = & $script:check -Path $path
        $result.Valid | Should -BeTrue
        $result.Hash | Should -Not -Be (& $script:check -Path $script:good).Hash
    }
}

Describe 'Plan compare' {
    It 'shows what was changed, added and removed' {
        $plan = Read-Good
        $plan.servers[0].target.size = 'Standard_D8s_v5'
        $plan.servers[1].dependsOn = @()
        $plan.servers = @($plan.servers[0], $plan.servers[1])
        $result = & $script:check -Path (Save-Plan $plan 'new.json') -PreviousPath $script:good -WarningAction SilentlyContinue
        $size = $result.Changes | Where-Object Path -EQ '$.servers(iic-app-024).target.size'
        $size.Old | Should -Be '"Standard_D4s_v5"'
        $size.New | Should -Be '"Standard_D8s_v5"'
        @($result.Changes | Where-Object { $_.Change -eq 'removed' -and $_.Path -eq '$.servers(iic-sql-003)' }).Count | Should -Be 1
        @($result.Changes | Where-Object Path -EQ '$.servers(iic-file-001).dependsOn').Count | Should -Be 1
        $result.Hash | Should -Not -Be $result.PreviousHash
    }

    It 'does not count a server that only moved in the list' {
        $plan = Read-Good
        $plan.servers = @($plan.servers[2], $plan.servers[0], $plan.servers[1])
        $result = & $script:check -Path (Save-Plan $plan 'moved.json') -PreviousPath $script:good -WarningAction SilentlyContinue
        $result.Changes | Should -BeNullOrEmpty
    }

    It 'shows nothing for the same file' {
        $result = & $script:check -Path $script:good -PreviousPath $script:good
        $result.Changes | Should -BeNullOrEmpty
        $result.Hash | Should -Be $result.PreviousHash
    }
}

Describe 'Trailboss Plan stays on files' {
    It 'uses no hashing call that PowerShell 7.0 lacks' {
        Get-ChildItem $script:source -Filter *.ps1 -Recurse | Select-String -Pattern '::HashData\(|::ToHexString\(' | Should -BeNullOrEmpty
    }

    It 'parses, and never signs in to or calls Azure' {
        foreach ($file in Get-ChildItem $script:source -Filter *.ps1 -Recurse) {
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$errors)
            $errors | Should -BeNullOrEmpty
            $commands = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object GetCommandName
            @($commands | Where-Object { $_ -match '(-Az)|Invoke-RestMethod|Invoke-WebRequest|^az$' }) | Should -BeNullOrEmpty
        }
    }
}
