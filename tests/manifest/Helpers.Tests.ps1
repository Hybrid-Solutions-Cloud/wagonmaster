#Requires -Version 7.0
<#
.SYNOPSIS
    Unit tests for the helper functions in Export-WagonmasterManifest.ps1. Every Az cmdlet is
    replaced with a stub or a mock, so nothing signs in to or calls Azure.
#>

BeforeAll {
    $script:scriptPath = (Resolve-Path (Join-Path $PSScriptRoot '../../src/manifest/Export-WagonmasterManifest.ps1')).Path

    # Stubs shadow the real Az cmdlets, so a missing mock fails loudly instead of calling Azure.
    function Invoke-AzRestMethod { param([string]$Path, [string]$Uri, [string]$Method, [string]$Payload) throw 'Invoke-AzRestMethod was not mocked.' }
    function Get-AzResource { param([string]$ResourceGroupName) throw 'Get-AzResource was not mocked.' }
    function Search-AzGraph { param([string]$Query, [string]$Subscription, [int]$First, [string]$SkipToken) throw 'Search-AzGraph was not mocked.' }

    # Dot-sourcing loads the functions and settings; the script returns before its main block.
    . $script:scriptPath

    $script:logFile = Join-Path $TestDrive 'manifest-test.log'
    $script:sub = '00000000-0000-0000-0000-000000000000'

    function New-ArmResponse {
        param([int]$StatusCode = 200, $Body)
        $content = if ($null -eq $Body) { '' } elseif ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 20 -Compress }
        [pscustomobject]@{ StatusCode = $StatusCode; Content = $content }
    }

    Mock Write-HCSLog { }
    Mock Start-Sleep { }
}

Describe 'Resolve-HCSSetting' {
    BeforeEach {
        $script:config = @{}
        $script:canPrompt = $false
        $env:WAGONMASTER_UNIT_TEST = $null
    }
    AfterAll { $env:WAGONMASTER_UNIT_TEST = $null }

    It 'prefers the parameter over config, environment and default, and trims it' {
        $script:config = @{ key = 'from-config' }
        $env:WAGONMASTER_UNIT_TEST = 'from-env'
        Resolve-HCSSetting -Name 'X' -ParameterValue '  from-param ' -ConfigKey 'key' -EnvVarName 'WAGONMASTER_UNIT_TEST' -DefaultValue 'default' |
            Should -Be 'from-param'
    }

    It 'uses the config key when there is no parameter' {
        $script:config = @{ key = ' from-config ' }
        $env:WAGONMASTER_UNIT_TEST = 'from-env'
        Resolve-HCSSetting -Name 'X' -ConfigKey 'key' -EnvVarName 'WAGONMASTER_UNIT_TEST' -DefaultValue 'default' |
            Should -Be 'from-config'
    }

    It 'uses the environment variable when parameter and config are empty or blank' {
        $script:config = @{ key = '   ' }
        $env:WAGONMASTER_UNIT_TEST = 'from-env'
        Resolve-HCSSetting -Name 'X' -ParameterValue ' ' -ConfigKey 'key' -EnvVarName 'WAGONMASTER_UNIT_TEST' -DefaultValue 'default' |
            Should -Be 'from-env'
    }

    It 'falls back to the default without prompting when prompts are not allowed' {
        Mock Read-Host { 'typed' }
        Resolve-HCSSetting -Name 'X' -PromptText 'Value' -DefaultValue 'default' | Should -Be 'default'
        Should -Invoke Read-Host -Times 0 -Exactly
    }

    It 'uses the prompt answer when prompts are allowed' {
        $script:canPrompt = $true
        Mock Read-Host { ' typed ' }
        Resolve-HCSSetting -Name 'X' -PromptText 'Value' -DefaultValue 'default' | Should -Be 'typed'
    }

    It 'uses the default when the prompt answer is blank' {
        $script:canPrompt = $true
        Mock Read-Host { '' }
        Resolve-HCSSetting -Name 'X' -PromptText 'Value' -DefaultValue 'default' | Should -Be 'default'
    }

    It 'returns an empty string for an optional setting with no value' {
        Resolve-HCSSetting -Name 'X' -ConfigKey 'key' -Optional | Should -BeExactly ''
    }

    It 'throws for a required setting and names every place it could come from' {
        { Resolve-HCSSetting -Name 'ProjectName' -ConfigKey 'project_name' -EnvVarName 'WAGONMASTER_PROJECT_NAME' } |
            Should -Throw "Missing required value 'ProjectName'. Provide it with -ProjectName, or config key 'project_name', or environment variable 'WAGONMASTER_PROJECT_NAME'."
    }
}

Describe 'ConvertTo-HCSFlatRecord' {
    BeforeEach { $script:flat = [ordered]@{} }

    It 'flattens nested objects into dotted column names' {
        $record = [pscustomobject]@{ name = 'vm1'; properties = [pscustomobject]@{ cpu = 4; os = [pscustomobject]@{ type = 'Windows' } } }
        ConvertTo-HCSFlatRecord -InputObject $record -Target $script:flat
        @($script:flat.Keys) | Should -Be @('name', 'properties.cpu', 'properties.os.type')
        $script:flat['properties.os.type'] | Should -Be 'Windows'
    }

    It 'flattens hashtables the same way' {
        ConvertTo-HCSFlatRecord -InputObject ([ordered]@{ a = [ordered]@{ b = 1 } }) -Target $script:flat
        $script:flat['a.b'] | Should -Be 1
    }

    It 'joins lists of simple values with a semicolon' {
        ConvertTo-HCSFlatRecord -InputObject ([pscustomobject]@{ ips = @('10.0.0.1', '10.0.0.2'); sizes = @(1, 2) }) -Target $script:flat
        $script:flat['ips'] | Should -BeExactly '10.0.0.1; 10.0.0.2'
        $script:flat['sizes'] | Should -BeExactly '1; 2'
    }

    It 'keeps lists of objects as compact JSON in one cell' {
        ConvertTo-HCSFlatRecord -InputObject ([pscustomobject]@{ disks = @([pscustomobject]@{ gb = 10 }, [pscustomobject]@{ gb = 20 }) }) -Target $script:flat
        $script:flat['disks'] | Should -BeExactly '[{"gb":10},{"gb":20}]'
    }

    It 'writes an empty list as an empty string and null as null' {
        ConvertTo-HCSFlatRecord -InputObject ([pscustomobject]@{ tags = @(); owner = $null }) -Target $script:flat
        $script:flat['tags'] | Should -BeExactly ''
        $script:flat.Contains('owner') | Should -BeTrue
        $script:flat['owner'] | Should -BeNullOrEmpty
    }

    It 'writes dates as UTC ISO 8601' {
        $when = [datetime]::new(2026, 11, 30, 12, 0, 0, [System.DateTimeKind]::Utc)
        ConvertTo-HCSFlatRecord -InputObject ([pscustomobject]@{ seen = $when }) -Target $script:flat
        $script:flat['seen'] | Should -BeExactly '2026-11-30T12:00:00.0000000Z'
    }

    It 'stores objects nested 8 levels deep as JSON instead of more columns' {
        $node = 'leaf'
        foreach ($level in 1..10) { $node = [pscustomobject]@{ n = $node } }
        ConvertTo-HCSFlatRecord -InputObject $node -Target $script:flat
        @($script:flat.Keys) | Should -Be @('n.n.n.n.n.n.n.n')
        $script:flat['n.n.n.n.n.n.n.n'] | Should -BeExactly '{"n":{"n":"leaf"}}'
    }
}

Describe 'Export-HCSDataset' {
    BeforeEach {
        $script:csvFolder = Join-Path $TestDrive "csv-$([guid]::NewGuid())"
        $script:jsonFolder = Join-Path $TestDrive "json-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $script:csvFolder, $script:jsonFolder | Out-Null
    }

    It 'drops the properties prefix from column names' {
        $records = @([pscustomobject]@{ id = 'a'; properties = [pscustomobject]@{ displayName = 'vm1'; cpu = 2 } })
        Export-HCSDataset -DatasetName 'Test' -Records $records -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        Get-Content (Join-Path $script:csvFolder 'Test.csv') -First 1 | Should -BeExactly '"id","displayName","cpu"'
    }

    It 'keeps the long name when the short one would collide with a top level column' {
        $records = @([pscustomobject]@{ name = 'top'; properties = [pscustomobject]@{ name = 'inner'; size = 3 } })
        Export-HCSDataset -DatasetName 'Test' -Records $records -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        $row = Import-Csv (Join-Path $script:csvFolder 'Test.csv')
        $row.name | Should -Be 'top'
        $row.'properties.name' | Should -Be 'inner'
        $row.size | Should -Be '3'
    }

    It 'uses the union of columns across records' {
        $records = @([pscustomobject]@{ a = 1 }, [pscustomobject]@{ b = 2 })
        Export-HCSDataset -DatasetName 'Test' -Records $records -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        $rows = @(Import-Csv (Join-Path $script:csvFolder 'Test.csv'))
        $rows.Count | Should -Be 2
        $rows[0].b | Should -BeExactly ''
        $rows[1].b | Should -Be '2'
    }

    It 'truncates text longer than an Excel cell and keeps the full value in JSON' {
        $long = 'x' * ($ExcelCellLimit + 1)
        Export-HCSDataset -DatasetName 'Test' -Records @([pscustomobject]@{ text = $long }) -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        $cell = (Import-Csv (Join-Path $script:csvFolder 'Test.csv')).text
        $cell | Should -BeExactly (('x' * $ExcelCellLimit) + ' ...[truncated, see JSON]')
        (Get-Content (Join-Path $script:jsonFolder 'Test.json') -Raw | ConvertFrom-Json)[0].text.Length | Should -Be ($ExcelCellLimit + 1)
    }

    It 'stops text that starts with <Start> from running as a formula' -TestCases @(
        @{ Start = '='; Value = '=1+1' }
        @{ Start = '+'; Value = '+1' }
        @{ Start = '-'; Value = '-cmd' }
        @{ Start = '@'; Value = '@SUM(A1)' }
        @{ Start = 'tab'; Value = "`tx" }
    ) {
        Export-HCSDataset -DatasetName 'Test' -Records @([pscustomobject]@{ v = $Value }) -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        (Import-Csv (Join-Path $script:csvFolder 'Test.csv')).v | Should -BeExactly ("'" + $Value)
        (Get-Content (Join-Path $script:jsonFolder 'Test.json') -Raw | ConvertFrom-Json)[0].v | Should -BeExactly $Value
    }

    It 'leaves numbers and ordinary text alone' {
        Export-HCSDataset -DatasetName 'Test' -Records @([pscustomobject]@{ n = -5; t = 'a=b' }) -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        $row = Import-Csv (Join-Path $script:csvFolder 'Test.csv')
        $row.n | Should -BeExactly '-5'
        $row.t | Should -BeExactly 'a=b'
    }

    It 'writes the CSV with a UTF-8 byte order mark' {
        Export-HCSDataset -DatasetName 'Test' -Records @([pscustomobject]@{ a = [string][char]0xE9 }) -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $script:csvFolder 'Test.csv'))
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
    }

    It 'makes the dataset name safe for a file name' {
        Export-HCSDataset -DatasetName 'A/B C' -Records @([pscustomobject]@{ a = 1 }) -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        Join-Path $script:csvFolder 'A_B_C.csv' | Should -Exist
        Join-Path $script:jsonFolder 'A_B_C.json' | Should -Exist
    }

    It 'writes an empty CSV and an empty JSON array for a dataset with no records' {
        Export-HCSDataset -DatasetName 'Empty' -Records @() -CsvFolder $script:csvFolder -JsonFolder $script:jsonFolder
        (Get-Content (Join-Path $script:csvFolder 'Empty.csv') -Raw).Trim() | Should -BeExactly ''
        (Get-Content (Join-Path $script:jsonFolder 'Empty.json') -Raw).Trim() | Should -BeExactly '[]'
    }
}

Describe 'Invoke-HCSArmRequest' {
    It 'sends a GET with -Path for a relative path and returns the parsed body' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ name = 'p1' } }
        (Invoke-HCSArmRequest -Path '/subscriptions/x?api-version=1').name | Should -Be 'p1'
        Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Path -eq '/subscriptions/x?api-version=1' -and -not $Uri -and $Method -eq 'GET' }
    }

    It 'sends a GET with -Uri for a full https link' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ ok = $true } }
        [void](Invoke-HCSArmRequest -Path 'https://management.azure.com/next?page=2')
        Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://management.azure.com/next?page=2' -and -not $Path -and $Method -eq 'GET' }
    }

    It 'returns null for an empty success body' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 204 }
        Invoke-HCSArmRequest -Path '/x' | Should -BeNullOrEmpty
    }

    It 'retries throttling (<Status>) and returns the later success' -TestCases @(
        @{ Status = 429 }, @{ Status = 500 }, @{ Status = 502 }, @{ Status = 503 }, @{ Status = 504 }
    ) {
        $script:calls = 0
        Mock Invoke-AzRestMethod {
            $script:calls++
            if ($script:calls -eq 1) { New-ArmResponse -StatusCode $Status } else { New-ArmResponse -Body @{ ok = 'yes' } }
        }
        (Invoke-HCSArmRequest -Path '/x').ok | Should -Be 'yes'
        Should -Invoke Invoke-AzRestMethod -Times 2 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 4 }
    }

    It 'gives up after six attempts with growing delays capped at 60 seconds' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 503 -Body 'busy' }
        $script:delays = [System.Collections.Generic.List[int]]::new()
        Mock Start-Sleep { $script:delays.Add($Seconds) }
        { Invoke-HCSArmRequest -Path '/x' } | Should -Throw 'HTTP 503 busy'
        Should -Invoke Invoke-AzRestMethod -Times 6 -Exactly
        @($script:delays) | Should -Be @(4, 8, 16, 32, 60)
    }

    It 'does not retry a client error and puts the status code and ARM error on the exception' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 404 -Body @{ error = @{ code = 'ResourceNotFound'; message = 'Not here.' } } }
        $thrown = { Invoke-HCSArmRequest -Path '/x' } | Should -Throw -PassThru
        $thrown.Exception.Message | Should -BeExactly 'HTTP 404 ResourceNotFound: Not here.'
        $thrown.Exception.Data['StatusCode'] | Should -Be 404
        Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'shortens a long error body to 400 characters' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 400 -Body ('e' * 1000) }
        $thrown = { Invoke-HCSArmRequest -Path '/x' } | Should -Throw -PassThru
        $thrown.Exception.Message | Should -BeExactly ('HTTP 400 ' + ('e' * 400) + '...')
    }
}

Describe 'Get-HCSArmCollection' {
    It 'follows nextLink across pages and skips null entries' {
        Mock Invoke-AzRestMethod -ParameterFilter { $Path } {
            New-ArmResponse -Body @{ value = @(@{ id = 1 }, $null, @{ id = 2 }); nextLink = 'https://management.azure.com/page2' }
        }
        Mock Invoke-AzRestMethod -ParameterFilter { $Uri -eq 'https://management.azure.com/page2' } {
            New-ArmResponse -Body @{ value = @(@{ id = 3 }); nextLink = $null }
        }
        $items = Get-HCSArmCollection -Path '/list'
        $items.Count | Should -Be 3
        @($items | ForEach-Object id) | Should -Be @(1, 2, 3)
    }

    It 'returns each element of a bare JSON array response as its own item' -TestCases @(
        @{ Body = '[{"id":"a"},{"id":"b"},null,{"id":"c"}]'; Ids = @('a', 'b', 'c') }
        @{ Body = '[{"id":"only"}]'; Ids = @('only') }
        @{ Body = '[]'; Ids = @() }
    ) {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body $Body }
        $items = Get-HCSArmCollection -Path '/bare'
        $items.Count | Should -Be $Ids.Count
        @($items | ForEach-Object id) | Should -Be $Ids
    }

    It 'stores a bare array response as one record per element' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body '[{"id":"/a/assessments/one","name":"one"},{"id":"/a/assessments/two","name":"two"}]' }
        $records = Add-HCSDataset -DatasetName 'BareArray_Test' -Path '/bare?api-version=1' -Context ([ordered]@{ Project = 'p' })
        $records.Count | Should -Be 2
        @($records | ForEach-Object name) | Should -Be @('one', 'two')
        $records[0].PSObject.Properties['value'] | Should -BeNullOrEmpty
    }

    It 'returns a single object response as one item' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ id = 'only' } }
        $items = Get-HCSArmCollection -Path '/one'
        $items.Count | Should -Be 1
        $items[0].id | Should -Be 'only'
    }

    It 'returns an empty list for an empty body or an empty value array' -TestCases @(
        @{ Body = $null }, @{ Body = @{ value = @() } }
    ) {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 200 -Body $Body }
        (Get-HCSArmCollection -Path '/none').Count | Should -Be 0
    }
}

Describe 'Add-HCSDataset' {
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
    }

    It 'stores records with context columns first and logs the source without the query' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @([ordered]@{ id = 'm1'; name = 'vm1' }) } }
        $records = Add-HCSDataset -DatasetName 'Machines' -Path '/sites/s1/machines?api-version=1' -Context ([ordered]@{ Project = 'p'; Site = 's1' })
        @($records[0].PSObject.Properties.Name) | Should -Be @('_Project', '_Site', 'id', 'name')
        $script:datasets['Machines'].Count | Should -Be 1
        $script:manifest[0].Source | Should -BeExactly '/sites/s1/machines'
        $script:manifest[0].Status | Should -Be 'OK'
        $script:manifest[0].Records | Should -Be 1
    }

    It 'records HTTP <Status> as NotAvailable without failing the run' -TestCases @(@{ Status = 400 }, @{ Status = 404 }) {
        # Add-HCSDataset has its own $status, which a mock body would see instead of $Status.
        $script:httpStatus = $Status
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode $script:httpStatus -Body @{ error = @{ code = 'X'; message = 'missing' } } }
        $records = Add-HCSDataset -DatasetName 'Jobs' -Path '/jobs?api-version=1'
        $records.Count | Should -Be 0
        $script:manifest[0].Status | Should -Be 'NotAvailable'
        $script:manifest[0].Message | Should -BeExactly "HTTP $Status X: missing"
        $script:datasets.Contains('Jobs') | Should -BeTrue
    }

    It 'records an unsupported API version as Error, not NotAvailable' {
        $script:httpStatus = 400
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode $script:httpStatus -Body @{ error = @{ code = 'UnsupportedApiVersionValue'; message = "Unsupported api-version '2021-02-16-preview'." } } }
        [void](Add-HCSDataset -DatasetName 'Migration_DataReplication_Jobs' -Path '/vaults/v1/jobs?api-version=2021-02-16-preview')
        $script:manifest[0].Status | Should -Be 'Error'
        $script:manifest[0].Message | Should -BeLike '*Update $ApiVersions*UnsupportedApiVersionValue*'
        Should -Invoke Write-HCSLog -ParameterFilter { $Level -eq 'WARN' } -Times 1 -Exactly
    }

    It 'records other failures as Error and logs a warning' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 409 -Body @{ error = @{ code = 'Conflict'; message = 'no' } } }
        [void](Add-HCSDataset -DatasetName 'Vaults' -Path '/vaults')
        $script:manifest[0].Status | Should -Be 'Error'
        Should -Invoke Write-HCSLog -ParameterFilter { $Level -eq 'WARN' } -Times 1 -Exactly
    }
}

Describe 'Join-HCSContext and Get-HCSPropertyValue' {
    It 'never lets an API field overwrite a context column' {
        $joined = Join-HCSContext -Item ([pscustomobject]@{ _Site = 'api'; id = 1 }) -Context ([ordered]@{ Site = 'ctx' })
        $joined._Site | Should -Be 'ctx'
        $joined.id | Should -Be 1
    }

    It 'wraps a plain value in a value column' {
        (Join-HCSContext -Item 'text' -Context ([ordered]@{})).value | Should -Be 'text'
    }

    It 'reads dotted paths through objects and hashtables and returns null for missing ones' {
        $object = [pscustomobject]@{ properties = @{ sites = @('a', 'b') } }
        Get-HCSPropertyValue -InputObject $object -Name 'properties.sites' | Should -Be @('a', 'b')
        Get-HCSPropertyValue -InputObject $object -Name 'properties.missing.deeper' | Should -BeNullOrEmpty
        Get-HCSPropertyValue -InputObject $null -Name 'x' | Should -BeNullOrEmpty
    }
}

Describe 'Get-HCSLinkedResourceId' {
    BeforeAll {
        $script:rgPath = "/subscriptions/$($script:sub)/resourceGroups/rg/providers"
    }

    It 'finds Azure Catalyst resources in the solutions, ignores others and removes duplicates' {
        Mock Get-AzResource { throw 'should not be called' }
        $solutions = @(
            [pscustomobject]@{ properties = [pscustomobject]@{ details = [pscustomobject]@{ extendedDetails = [pscustomobject]@{
                siteId = "$($script:rgPath)/Microsoft.OffAzure/VMwareSites/site1"
                vm     = "$($script:rgPath)/Microsoft.Compute/virtualMachines/vm1" } } } }
            [pscustomobject]@{ properties = [pscustomobject]@{ details = [pscustomobject]@{ extendedDetails = [pscustomobject]@{
                projectId = "$($script:rgPath)/Microsoft.Migrate/assessmentProjects/ap1"
                again     = "$($script:rgPath)/microsoft.offazure/vmwaresites/SITE1"
                vault     = "$($script:rgPath)/Microsoft.DataReplication/replicationVaults/rv1" } } } }
        )
        $ids = Get-HCSLinkedResourceId -Solutions $solutions -ResourceGroup 'rg'
        $ids.Count | Should -Be 3
        $ids | Should -Contain "$($script:rgPath)/Microsoft.OffAzure/VMwareSites/site1"
        $ids | Should -Contain "$($script:rgPath)/Microsoft.Migrate/assessmentProjects/ap1"
        $ids | Should -Contain "$($script:rgPath)/Microsoft.DataReplication/replicationVaults/rv1"
        Should -Invoke Get-AzResource -Times 0 -Exactly
    }

    It 'falls back to the Azure Catalyst resources in the resource group when the solutions have none' {
        Mock Get-AzResource {
            [pscustomobject]@{ ResourceType = 'Microsoft.OffAzure/HyperVSites'; ResourceId = "$($script:rgPath)/Microsoft.OffAzure/HyperVSites/hv1" }
            [pscustomobject]@{ ResourceType = 'Microsoft.RecoveryServices/vaults'; ResourceId = "$($script:rgPath)/Microsoft.RecoveryServices/vaults/v1" }
            [pscustomobject]@{ ResourceType = 'Microsoft.Storage/storageAccounts'; ResourceId = "$($script:rgPath)/Microsoft.Storage/storageAccounts/sa1" }
        }
        $ids = Get-HCSLinkedResourceId -Solutions @() -ResourceGroup 'rg'
        $ids.Count | Should -Be 2
        $ids | Should -Not -Contain "$($script:rgPath)/Microsoft.Storage/storageAccounts/sa1"
        Should -Invoke Get-AzResource -Times 1 -Exactly -ParameterFilter { $ResourceGroupName -eq 'rg' }
    }

    It 'stops when the resource group cannot be listed' {
        Mock Get-AzResource { throw 'denied' }
        { Get-HCSLinkedResourceId -Solutions @() -ResourceGroup 'rg' } | Should -Throw 'denied'
    }

    It 'adds the sites a master site aggregates' {
        $master = "$($script:rgPath)/Microsoft.OffAzure/MasterSites/ms1"
        $child = "$($script:rgPath)/Microsoft.OffAzure/VMwareSites/vm-site"
        Mock Invoke-HCSArmRequest { [pscustomobject]@{ properties = [pscustomobject]@{ sites = @($child) } } }
        $ids = Get-HCSLinkedResourceId -Solutions @([pscustomobject]@{ id = $master }) -ResourceGroup 'rg'
        $ids | Should -Contain $master
        $ids | Should -Contain $child
        Should -Invoke Invoke-HCSArmRequest -Times 1 -Exactly -ParameterFilter { $Path -eq "$($master)?api-version=$($ApiVersions.OffAzure)" }
    }

    It 'keeps going with a warning when a master site cannot be read' {
        $master = "$($script:rgPath)/Microsoft.OffAzure/MasterSites/ms1"
        Mock Invoke-HCSArmRequest { throw 'HTTP 500 boom' }
        $ids = Get-HCSLinkedResourceId -Solutions @([pscustomobject]@{ id = $master }) -ResourceGroup 'rg'
        @($ids) | Should -Be @($master)
        Should -Invoke Write-HCSLog -ParameterFilter { $Level -eq 'WARN' -and $Message -like '*ms1*' } -Times 1 -Exactly
    }
}

Describe 'Test-HCSInteractiveHost' {
    BeforeAll {
        $script:ciVariables = 'TF_BUILD', 'GITHUB_ACTIONS', 'AUTOMATION_ASSET_ACCOUNTID'
        $script:savedEnv = @{}
        foreach ($name in $script:ciVariables) { $script:savedEnv[$name] = [Environment]::GetEnvironmentVariable($name) }
    }
    AfterEach {
        foreach ($name in $script:ciVariables) { [Environment]::SetEnvironmentVariable($name, $script:savedEnv[$name]) }
    }

    It 'returns false when <Name> shows a pipeline or Automation run' -TestCases @(
        @{ Name = 'TF_BUILD' }, @{ Name = 'GITHUB_ACTIONS' }, @{ Name = 'AUTOMATION_ASSET_ACCOUNTID' }
    ) {
        foreach ($other in $script:ciVariables) { [Environment]::SetEnvironmentVariable($other, $null) }
        [Environment]::SetEnvironmentVariable($Name, 'true')
        Test-HCSInteractiveHost | Should -BeFalse
    }

    It 'returns false in a session started with -NonInteractive, and dot-sourcing does not run the export' {
        $pwsh = (Get-Process -Id $PID).Path
        $output = & $pwsh -NoProfile -NonInteractive -Command ". '$($script:scriptPath)'; Test-HCSInteractiveHost" 2>&1
        $LASTEXITCODE | Should -Be 0
        ($output | Out-String).Trim() | Should -BeExactly 'False'
    }
}

Describe 'Export-HCSProjectAssessmentData' {
    BeforeAll {
        $script:apId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
    }
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
    }

    It 'covers every project level type in Microsoft''s REST specs, each with a known API version' {
        $expected = [ordered]@{
            assessments               = 'assessedMachines,summaries'
            avsAssessments            = 'avsAssessedMachines,summaries'
            sqlAssessments            = 'assessedSqlMachines,assessedSqlInstances,assessedSqlDatabases,summaries'
            webAppAssessments         = 'assessedWebApps,webAppServicePlans,summaries'
            aksAssessments            = 'assessedWebApps,clusters,costDetails,summaries'
            containerAppsAssessments  = 'assessedWebApps,managedEnvironments,costDetails,summaries'
            heterogeneousAssessments  = 'summaries'
            webAppCompoundAssessments = 'summaries'
        }
        @($ProjectAssessmentTypes | ForEach-Object { $_.Path }) | Should -Be @($expected.Keys)
        foreach ($type in $ProjectAssessmentTypes) {
            @($type.Children.Values) -join ',' | Should -BeExactly $expected[$type.Path]
            $ApiVersions.ContainsKey($type.Version) | Should -BeTrue
        }
        @($ProjectAssessmentTypes.Dataset | Select-Object -Unique).Count | Should -Be $ProjectAssessmentTypes.Count
    }

    It 'exports a project level assessment and its children, and records unused types as NotAvailable' {
        $assessmentId = "$($script:apId)/assessments/a1"
        Mock Invoke-AzRestMethod -ParameterFilter { $Path -like '*/assessmentProjects/ap1/*' } {
            New-ArmResponse -StatusCode 404 -Body @{ error = @{ code = 'NotFound'; message = 'none' } }
        }
        Mock Invoke-AzRestMethod -ParameterFilter { $Path -like '*/ap1/assessments?*' } {
            New-ArmResponse -Body @{ value = @(@{ id = $assessmentId; name = 'a1' }) }
        }
        Mock Invoke-AzRestMethod -ParameterFilter { $Path -like '*/assessments/a1/*' } {
            New-ArmResponse -Body @{ value = @(@{ id = 'child1' }) }
        }

        Export-HCSProjectAssessmentData -AssessmentProjectId $script:apId -Project 'p'

        $script:datasets['AssessmentV2_Machine'].Count | Should -Be 1
        $script:datasets['AssessmentV2_Machine'][0]._AssessmentProject | Should -Be 'ap1'
        $script:datasets['AssessmentV2_Machine_AssessedMachines'][0]._Assessment | Should -Be 'a1'
        $script:datasets['AssessmentV2_Machine_Summaries'].Count | Should -Be 1
        $status = @{}; foreach ($row in $script:manifest) { $status[$row.Dataset] = $row.Status }
        $status['AssessmentV2_Machine'] | Should -Be 'OK'
        foreach ($other in 'AssessmentV2_AVS', 'AssessmentV2_SQL', 'AssessmentV2_WebApp', 'AssessmentV2_AKS',
            'AssessmentV2_ContainerApps', 'AssessmentV2_Heterogeneous', 'AssessmentV2_WebAppCompound') {
            $status[$other] | Should -Be 'NotAvailable'
        }
        # Children are only requested for assessments that exist.
        $script:manifest.Count | Should -Be 10
    }

    It 'sends only GET requests, with the API version for each type' {
        $script:paths = [System.Collections.Generic.List[string]]::new()
        Mock Invoke-AzRestMethod { $script:paths.Add($Path); New-ArmResponse -Body @{ value = @() } }
        Export-HCSProjectAssessmentData -AssessmentProjectId $script:apId -Project 'p'
        Should -Invoke Invoke-AzRestMethod -Times 8 -Exactly -ParameterFilter { $Method -eq 'GET' }
        $script:paths | Should -Contain "$($script:apId)/assessments?api-version=2024-03-03-preview"
        $script:paths | Should -Contain "$($script:apId)/containerAppsAssessments?api-version=2025-09-09-preview"
    }
}

Describe 'Export-HCSWaveData' {
    It 'lists waves, tasks, migration entities and entity groups on the project with the waves API version' {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:paths = [System.Collections.Generic.List[string]]::new()
        $projectId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/migrateProjects/p1"
        Mock Invoke-AzRestMethod { $script:paths.Add($Path); New-ArmResponse -Body @{ value = @(@{ id = 'w'; name = 'w' }) } }

        Export-HCSWaveData -ProjectId $projectId -Project 'p1'

        $api = "api-version=$($ApiVersions.MigrateProjectWaves)"
        @($script:paths) | Should -Be @("$projectId/waves?$api", "$projectId/tasks?$api", "$projectId/migrationEntities?$api", "$projectId/migrationEntityGroups?$api")
        Should -Invoke Invoke-AzRestMethod -Times 4 -Exactly -ParameterFilter { $Method -eq 'GET' }
        $script:datasets['Project_Waves'][0]._Project | Should -Be 'p1'
        @($script:manifest.Dataset) | Should -Be @('Project_Waves', 'Project_Tasks', 'Project_MigrationEntities', 'Project_MigrationEntityGroups')
    }

    It 'records waves as NotAvailable when the project or region does not support them' {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 404 -Body @{ error = @{ code = 'NotFound'; message = 'no' } } }
        Export-HCSWaveData -ProjectId '/p' -Project 'p'
        @($script:manifest | Where-Object Status -ne 'NotAvailable').Count | Should -Be 0
    }
}

Describe 'Export-HCSAssessmentData business cases and web app service plans' {
    BeforeAll {
        $script:apId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
    }
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
    }

    It 'exports business case summaries and web app service plans with the preview API version' {
        $script:paths = [System.Collections.Generic.List[string]]::new()
        $groupId = "$($script:apId)/groups/g1"
        $webId = "$groupId/webAppAssessments/w1"
        $bcId = "$($script:apId)/businessCases/bc1"
        Mock Invoke-AzRestMethod {
            $script:paths.Add($Path)
            $list = switch -Wildcard ($Path) {
                '*/ap1/groups[?]*' { @(@{ id = $groupId }) }
                '*/g1/webAppAssessments[?]*' { @(@{ id = $webId }) }
                '*/ap1/businessCases[?]*' { @(@{ id = $bcId }) }
                default { @(@{ id = 'item' }) }
            }
            New-ArmResponse -Body @{ value = $list }
        }

        Export-HCSAssessmentData -ResourceIds @($script:apId) -Project 'p'

        $webApp = $ApiVersions.WebAppAssessment
        $bc = $ApiVersions.BusinessCase
        foreach ($expected in "$webId/webAppServicePlans?api-version=$webApp",
            "$bcId/overviewSummaries?api-version=$bc", "$bcId/iaasSummaries?api-version=$bc",
            "$bcId/paasSummaries?api-version=$bc", "$bcId/avsSummaries?api-version=$bc") {
            $script:paths | Should -Contain $expected
        }
        foreach ($name in 'Assessment_WebApp_ServicePlans', 'BusinessCase_OverviewSummaries', 'BusinessCase_IaasSummaries',
            'BusinessCase_PaasSummaries', 'BusinessCase_AvsSummaries') {
            "$name=$($script:datasets[$name].Count)" | Should -Be "$name=1"
        }
        $script:datasets['BusinessCase_OverviewSummaries'][0]._BusinessCase | Should -Be 'bc1'
        $script:datasets['Assessment_WebApp_ServicePlans'][0]._Group | Should -Be 'g1'
    }
}

Describe 'Live run folder, progress log and writing datasets as they finish' {
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:savedLog = $script:logFile
        $script:logFile = Join-Path $TestDrive "start-$([guid]::NewGuid()).log"
        Set-Content -Path $script:logFile -Value 'line written before the run folder existed'
        $script:root = Join-Path $TestDrive "out-$([guid]::NewGuid())"
    }
    AfterEach {
        $script:output = $null
        $script:logFile = $script:savedLog
    }

    It 'creates the run folder at the start and moves the log into it' {
        $run = Initialize-HCSRunFolder -OutputRoot $script:root -Project 'my project'
        $run.RunFolder | Should -BeLike (Join-Path $script:root 'my_project-*')
        $run.CsvFolder | Should -Exist
        $run.JsonFolder | Should -Exist
        $script:logFile | Should -Be (Join-Path $run.RunFolder 'export.log')
        Get-Content $script:logFile | Should -Contain 'line written before the run folder existed'
    }

    It 'appends each call to _CallLog.csv at once and keeps records out of memory' {
        $run = Initialize-HCSRunFolder -OutputRoot $script:root -Project 'p'
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @(@{ id = 'a' }, @{ id = 'b' }) } }
        [void](Add-HCSDataset -DatasetName 'Machines' -Path '/sites/s1/machines?api-version=1')
        $calls = @(Import-Csv $run.CallLogPath)
        $calls.Count | Should -Be 1
        $calls[0].Dataset | Should -Be 'Machines'
        $calls[0].Records | Should -Be '2'
        $calls[0].Pages | Should -Be '1'
        $script:datasets['Machines'].Count | Should -Be 0
        @(Get-Content (Join-Path $run.PartsFolder 'Machines.jsonl')).Count | Should -Be 2
        Should -Invoke Write-HCSLog -ParameterFilter { $Level -eq 'TRACE' -and $Message -like 'Machines: 2 records, 1 pages, OK*' }
    }

    It 'writes the same CSV and equivalent JSON as the in-memory path' {
        # Built through ConvertFrom-Json like real API responses, so dates become date values in both paths.
        $records = @('[{"_Project":"p","id":"x1","name":"vm1","properties":{"displayName":"VM 1","tags":["a","b"],"formula":"=1+1","when":"2026-11-30T12:00:00Z"}},{"_Project":"p","id":"x2","name":"vm2","properties":{"displayName":"VM 2","extra":5,"disks":[{"gb":10}]}}]' | ConvertFrom-Json -Depth 100)
        $memCsv = Join-Path $TestDrive "mem-csv-$([guid]::NewGuid())"; $memJson = Join-Path $TestDrive "mem-json-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $memCsv, $memJson | Out-Null
        Export-HCSDataset -DatasetName 'Test' -Records $records -CsvFolder $memCsv -JsonFolder $memJson

        $run = Initialize-HCSRunFolder -OutputRoot $script:root -Project 'p'
        Save-HCSDatasetRecord -DatasetName 'Test' -Records @($records[0])
        Save-HCSDatasetRecord -DatasetName 'Test' -Records @($records[1])
        Complete-HCSPendingDataset -Stage 'Test'

        Get-Content (Join-Path $run.CsvFolder 'Test.csv') -Raw | Should -BeExactly (Get-Content (Join-Path $memCsv 'Test.csv') -Raw)
        $streamed = Get-Content (Join-Path $run.JsonFolder 'Test.json') -Raw | ConvertFrom-Json -Depth 100 | ConvertTo-Json -Depth 100 -Compress
        $inMemory = Get-Content (Join-Path $memJson 'Test.json') -Raw | ConvertFrom-Json -Depth 100 | ConvertTo-Json -Depth 100 -Compress
        $streamed | Should -BeExactly $inMemory
        $run.Written | Should -Contain 'Test'
    }

    It 'rewrites a dataset with all its records when a later stage adds more' {
        $run = Initialize-HCSRunFolder -OutputRoot $script:root -Project 'p'
        Save-HCSDatasetRecord -DatasetName 'Grows' -Records @([pscustomobject]@{ id = 1 })
        Complete-HCSPendingDataset -Stage 'First'
        @(Import-Csv (Join-Path $run.CsvFolder 'Grows.csv')).Count | Should -Be 1
        Save-HCSDatasetRecord -DatasetName 'Grows' -Records @([pscustomobject]@{ id = 2 })
        Complete-HCSPendingDataset -Stage 'Second'
        @(Import-Csv (Join-Path $run.CsvFolder 'Grows.csv')).id | Should -Be @('1', '2')
        @(Get-Content (Join-Path $run.JsonFolder 'Grows.json') -Raw | ConvertFrom-Json).Count | Should -Be 2
    }

    It 'stores Resource Graph rows page by page, split by type' {
        $script:graphPages = 0
        Mock Search-AzGraph {
            $script:graphPages++
            if ($script:graphPages -eq 1) {
                [pscustomobject]@{ Data = @([pscustomobject]@{ type = 'microsoft.offazure/vmwaresites/machines'; id = 'm1' }, [pscustomobject]@{ type = 'microsoft.migrate/assessmentprojects/assessments'; id = 'a1' }); SkipToken = 'next' }
            } else {
                [pscustomobject]@{ Data = @([pscustomobject]@{ type = 'microsoft.offazure/vmwaresites/machines'; id = 'm2' }); SkipToken = $null }
            }
        }
        Export-HCSResourceGraphData -Subscription $script:sub -ResourceGroup 'rg' -Project 'p'
        Should -Invoke Search-AzGraph -Times 2 -Exactly
        $script:datasets['ResourceGraph_vmwaresites_machines'].Count | Should -Be 2
        $script:datasets['ResourceGraph_assessmentprojects_assessments'].Count | Should -Be 1
        $script:datasets['ResourceGraph_vmwaresites_machines'][0]._Project | Should -Be 'p'
    }

    It 'uses the same call log columns for every row, including errors' {
        $ok = ConvertTo-HCSCallLogRow -Dataset 'A' -Source 's' -Records 3 -Status 'OK' -Pages 2 -Seconds 1.26
        $err = ConvertTo-HCSCallLogRow -Dataset 'ResourceGraph' -Source 'migrateresources' -Records 0 -Status 'Error' -Message 'boom'
        @($ok.PSObject.Properties.Name) | Should -Be @($err.PSObject.Properties.Name)
        @($ok.PSObject.Properties.Name) | Should -Be @('Dataset', 'Source', 'Records', 'Status', 'Pages', 'Seconds', 'Action', 'Message')
        $ok.Seconds | Should -Be 1.3
    }
}

Describe 'Resource Graph errors and retries' {
    BeforeAll {
        if (-not ('WagonmasterTest.FakeGraphException' -as [type])) {
            Add-Type -TypeDefinition @'
namespace WagonmasterTest {
    public class FakeGraphException : System.Exception {
        public FakeGraphException(string message, object body) : base(message) { Body = body; }
        public object Body { get; private set; }
    }
}
'@
        }
        function New-GraphError {
            param([string]$Code = 'BadRequest', [string]$Text = 'Response too large')
            $body = [pscustomobject]@{ Error = [pscustomobject]@{ Code = $Code; Message = 'Please provide below info when asking for support'
                Details = @([pscustomobject]@{ Code = 'ResponsePayloadTooLarge'; Message = $Text }) } }
            [WagonmasterTest.FakeGraphException]::new("Operation returned an invalid status code '$Code'", $body)
        }
    }
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:graphSizes = [System.Collections.Generic.List[int]]::new()
    }

    It 'reads the code and details from the error body' {
        $record = try { throw (New-GraphError) } catch { $_ }
        $text = Get-HCSGraphErrorText -ErrorRecord $record
        $text | Should -BeLike "Operation returned an invalid status code 'BadRequest'*"
        $text | Should -BeLike '*ResponsePayloadTooLarge Response too large*'
    }

    It 'uses only the exception message when there is no body' {
        $record = try { throw 'plain failure' } catch { $_ }
        Get-HCSGraphErrorText -ErrorRecord $record | Should -BeExactly 'plain failure'
    }

    It 'retries a BadRequest page with smaller pages and keeps the skip token' {
        Mock Search-AzGraph {
            $script:graphSizes.Add($First)
            if ($First -gt 500) { throw (New-GraphError) }
            [pscustomobject]@{ Data = @([pscustomobject]@{ id = 'x' }); SkipToken = $null }
        }
        $result = Invoke-HCSGraphPage -Query 'q' -Subscription $script:sub -SkipToken 'tok'
        @($result.Data).Count | Should -Be 1
        @($script:graphSizes) | Should -Be @(1000, 500)
        Should -Invoke Search-AzGraph -ParameterFilter { $SkipToken -eq 'tok' } -Times 2 -Exactly
    }

    It 'gives up after the smallest page size fails' {
        Mock Search-AzGraph { $script:graphSizes.Add($First); throw (New-GraphError) }
        { Invoke-HCSGraphPage -Query 'q' -Subscription $script:sub } | Should -Throw '*BadRequest*'
        @($script:graphSizes) | Should -Be @(1000, 500, 100)
    }

    It 'waits and retries throttling without shrinking the page' {
        $script:graphCalls = 0
        Mock Search-AzGraph {
            $script:graphCalls++
            $script:graphSizes.Add($First)
            if ($script:graphCalls -eq 1) { throw (New-GraphError -Code 'TooManyRequests' -Text 'slow down') }
            [pscustomobject]@{ Data = @(); SkipToken = $null }
        }
        [void](Invoke-HCSGraphPage -Query 'q' -Subscription $script:sub)
        @($script:graphSizes) | Should -Be @(1000, 1000)
        Should -Invoke Start-Sleep -Times 1 -Exactly
    }

    It 'marks the per type datasets as incomplete when paging stops part way' {
        $script:graphCalls = 0
        Mock Search-AzGraph {
            $script:graphCalls++
            if ($script:graphCalls -eq 1) {
                return [pscustomobject]@{ Data = @([pscustomobject]@{ type = 'microsoft.offazure/vmwaresites/machines'; id = 'm1' }); SkipToken = 'next' }
            }
            throw (New-GraphError)
        }
        Export-HCSResourceGraphData -Subscription $script:sub -ResourceGroup 'rg' -Project 'p'
        $rows = @($script:manifest | Where-Object Dataset -eq 'ResourceGraph_vmwaresites_machines')
        @($rows.Status) | Should -Be @('OK', 'Error')
        $rows[1].Message | Should -BeLike 'Incomplete: the Resource Graph query stopped after 1 records.*ResponsePayloadTooLarge*'
        ($script:manifest | Where-Object Dataset -eq 'ResourceGraph').Message | Should -BeLike '*ResponsePayloadTooLarge*'
    }
}

Describe 'Access denied reporting' {
    BeforeAll {
        $script:denyText = "The client 'someone@example.com' with object id '11111111-2222-3333-4444-555555555555' does not have authorization to perform action 'Microsoft.Migrate/assessmentprojects/aksAssessments/clusters/read' over scope '/subscriptions/x' or the scope is invalid."
    }
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:deniedScopes = [ordered]@{}
    }

    It 'removes the account name and object ID from Azure messages' {
        $safe = ConvertTo-HCSSafeMessage -Message $script:denyText
        $safe | Should -Not -BeLike '*someone@example.com*'
        $safe | Should -Not -BeLike '*11111111-2222*'
        $safe | Should -BeLike 'The signed in identity does not have authorization*'
        ConvertTo-HCSSafeMessage -Message '' | Should -BeExactly ''
    }

    It 'reads the denied action from the message' {
        Get-HCSDeniedAction -Message $script:denyText | Should -BeExactly 'Microsoft.Migrate/assessmentprojects/aksAssessments/clusters/read'
        Get-HCSDeniedAction -Message 'no action here' | Should -BeExactly ''
    }

    It 'records a 403 as AccessDenied with the action and skips later calls for the dataset' {
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 403 -Body @{ error = @{ code = 'AuthorizationFailed'; message = $script:denyText } } }
        $ap = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
        foreach ($n in 1..3) { [void](Add-HCSDataset -DatasetName 'AssessmentV2_AKS_Clusters' -Path "$ap/aksAssessments/a$n/clusters?api-version=1") }
        Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly
        @($script:manifest.Status) | Should -Be @('AccessDenied', 'Skipped', 'Skipped')
        $script:manifest[0].Action | Should -BeExactly 'Microsoft.Migrate/assessmentprojects/aksAssessments/clusters/read'
        $script:manifest[0].Message | Should -Not -BeLike '*someone@example.com*'
        $script:manifest[1].Action | Should -BeExactly $script:manifest[0].Action
        $script:manifest[2].Source | Should -BeExactly "$ap/aksAssessments/a3/clusters"
        $script:datasets.Contains('AssessmentV2_AKS_Clusters') | Should -BeTrue
    }

    It 'still calls the same dataset under another site or vault after a denial' {
        $rg = "/subscriptions/$($script:sub)/resourceGroups/rg/providers"
        Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 403 -Body @{ error = @{ code = 'AuthorizationFailed'; message = $script:denyText } } } -ParameterFilter { $Path -like '*VMwareSites*' }
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ id = 'hv1' } } -ParameterFilter { $Path -like '*HyperVSites*' }
        [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$rg/Microsoft.OffAzure/VMwareSites/vm1?api-version=1")
        [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$rg/Microsoft.OffAzure/HyperVSites/hv1?api-version=1")
        @($script:manifest.Status) | Should -Be @('AccessDenied', 'OK')
        $script:datasets['Discovery_Sites'].Count | Should -Be 1
    }

    It 'still calls other datasets after one is denied' {
        $script:deniedScopes['Other|/x'] = 'x/read'
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @(@{ id = 'a' }) } }
        [void](Add-HCSDataset -DatasetName 'Machines' -Path '/machines?api-version=1')
        $script:manifest[0].Status | Should -Be 'OK'
    }

    It 'finds the top-level resource of an ARM path' {
        $ap = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
        Get-HCSTopLevelResourceId -Path "$ap/aksAssessments/a1/clusters?api-version=1" | Should -BeExactly $ap
        Get-HCSTopLevelResourceId -Path '/other/path?x=1' | Should -BeExactly '/other/path'
    }

    It 'marks Resource Graph datasets Partial when access is denied part way' {
        $script:graphCalls = 0
        Mock Search-AzGraph {
            $script:graphCalls++
            if ($script:graphCalls -eq 1) {
                return [pscustomobject]@{ Data = @([pscustomobject]@{ type = 'microsoft.offazure/vmwaresites/machines'; id = 'm1' }); SkipToken = 'next' }
            }
            throw "Operation returned an invalid status code 'Forbidden'"
        }
        Export-HCSResourceGraphData -Subscription $script:sub -ResourceGroup 'rg' -Project 'p'
        ($script:manifest | Where-Object Dataset -eq 'ResourceGraph').Status | Should -Be 'AccessDenied'
        $summary = @(ConvertTo-HCSSummary -CallLog @($script:manifest))
        ($summary | Where-Object Dataset -eq 'ResourceGraph_vmwaresites_machines').Status | Should -Be 'Partial'
    }

    It 'summarizes <Statuses> as <Expected>' -TestCases @(
        @{ Statuses = @('OK'); Expected = 'OK' }
        @{ Statuses = @('OK', 'Error'); Expected = 'Partial' }
        @{ Statuses = @('OK', 'AccessDenied', 'Skipped'); Expected = 'Partial' }
        @{ Statuses = @('AccessDenied', 'Skipped', 'Skipped'); Expected = 'AccessDenied' }
        @{ Statuses = @('Error', 'AccessDenied'); Expected = 'AccessDenied' }
        @{ Statuses = @('Error'); Expected = 'Error' }
        @{ Statuses = @('NotAvailable'); Expected = 'NotAvailable' }
    ) {
        $rows = foreach ($s in $Statuses) {
            $act = if ($s -in 'AccessDenied', 'Skipped') { 'a/read' } else { '' }
            ConvertTo-HCSCallLogRow -Dataset 'D' -Source 's' -Records ([int]($s -eq 'OK')) -Status $s -Action $act -Message "m-$s"
        }
        $row = @(ConvertTo-HCSSummary -CallLog @($rows))[0]
        $row.Status | Should -Be $Expected
    }

    It 'counts calls and skips and lists the missing permission once' {
        $rows = @(
            ConvertTo-HCSCallLogRow -Dataset 'D' -Source 's' -Records 0 -Status 'AccessDenied' -Action 'a/read' -Message 'denied'
            ConvertTo-HCSCallLogRow -Dataset 'D' -Source 's' -Records 0 -Status 'Skipped' -Action 'a/read'
            ConvertTo-HCSCallLogRow -Dataset 'D' -Source 's' -Records 0 -Status 'Skipped' -Action 'a/read'
        )
        $row = @(ConvertTo-HCSSummary -CallLog $rows)[0]
        $row.Calls | Should -Be 1
        $row.Skipped | Should -Be 2
        $row.MissingPermissions | Should -BeExactly 'a/read'
        $row.Errors | Should -BeExactly ''
        $row.CsvFile | Should -BeExactly ''
    }

    It 'lists each missing permission once at the end of the run' {
        $rows = @(
            ConvertTo-HCSCallLogRow -Dataset 'A' -Source 's' -Records 0 -Status 'AccessDenied' -Action 'x/read'
            ConvertTo-HCSCallLogRow -Dataset 'A' -Source 's' -Records 0 -Status 'Skipped' -Action 'x/read'
            ConvertTo-HCSCallLogRow -Dataset 'B' -Source 's' -Records 0 -Status 'AccessDenied' -Action 'y/read'
            ConvertTo-HCSCallLogRow -Dataset 'C' -Source 's' -Records 1 -Status 'OK'
        )
        Write-HCSAccessReport -CallLog $rows
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -like 'Access denied for 2 datasets (1 further calls skipped)*' } -Times 1 -Exactly
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -like '  x/read  (A)' } -Times 1 -Exactly
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -like '  y/read  (B)' } -Times 1 -Exactly
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -like 'Reader on the resource group*security.md*' } -Times 1 -Exactly
    }

    It 'writes nothing when no access was denied' {
        Write-HCSAccessReport -CallLog @(ConvertTo-HCSCallLogRow -Dataset 'C' -Source 's' -Records 1 -Status 'OK')
        Should -Invoke Write-HCSLog -Times 0 -Exactly
    }

    It 'reports a Resource Graph 403 as AccessDenied with the permission it needs' {
        Mock Search-AzGraph { throw "Operation returned an invalid status code 'Forbidden'" }
        Export-HCSResourceGraphData -Subscription $script:sub -ResourceGroup 'rg' -Project 'p'
        $script:manifest[0].Dataset | Should -Be 'ResourceGraph'
        $script:manifest[0].Status | Should -Be 'AccessDenied'
        $script:manifest[0].Action | Should -BeExactly 'Microsoft.ResourceGraph/resources/read'
        $script:manifest[0].Message | Should -BeLike '*Reader on the resource group*'
    }
}

Describe 'Choosing export areas' {
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:deniedScopes = [ordered]@{}
        $script:config = @{}
    }
    AfterEach {
        $env:WAGONMASTER_INCLUDE_AREAS = $null
        $script:config = @{}
    }

    It 'exports every area except Software by default' {
        $areas = Resolve-HCSExportArea
        $areas | Should -Be @('Discovery', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'ResourceGraph')
    }

    It 'limits the run to the included areas, in export order and any case' {
        $areas = Resolve-HCSExportArea -Include 'resourcegraph', 'Discovery'
        $areas | Should -Be @('Discovery', 'ResourceGraph')
    }

    It 'removes excluded areas' {
        $areas = Resolve-HCSExportArea -Exclude 'Assessments', 'Waves'
        $areas | Should -Be @('Discovery', 'BusinessCase', 'Migration', 'ResourceGraph')
    }

    It 'keeps the older switches working' {
        $areas = Resolve-HCSExportArea -IncludeSoftwareInventory -SkipMigrationStatus -SkipResourceGraph
        $areas | Should -Be @('Discovery', 'Software', 'Assessments', 'BusinessCase', 'Waves')
    }

    It 'adds Dependencies only when asked for, by switch or by name' {
        $areas = Resolve-HCSExportArea
        $areas | Should -Not -Contain 'Dependencies'
        $areas = Resolve-HCSExportArea -IncludeDependencies
        $areas | Should -Be @('Discovery', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'Dependencies', 'ResourceGraph')
        $areas = Resolve-HCSExportArea -Include 'Dependencies'
        $areas | Should -Be @('Dependencies')
        $areas = Resolve-HCSExportArea -IncludeDependencies -Exclude 'ResourceGraph', 'Migration'
        $areas | Should -Be @('Discovery', 'Assessments', 'BusinessCase', 'Waves', 'Dependencies')
    }

    It 'adds Discovery when Software is chosen on its own' {
        $areas = Resolve-HCSExportArea -Include 'Software'
        $areas | Should -Be @('Discovery', 'Software')
    }

    It 'refuses Software when Discovery is excluded' {
        { Resolve-HCSExportArea -IncludeSoftwareInventory -Exclude 'Discovery' } | Should -Throw '*Software needs Discovery*'
    }

    It 'refuses an area that is both included and excluded' {
        { Resolve-HCSExportArea -Include 'Waves', 'Discovery' -Exclude 'Waves' } | Should -Throw "*'Waves' is both included and excluded*"
    }

    It 'refuses an unknown area and lists the valid ones' {
        { Resolve-HCSExportArea -Include 'Everything' } | Should -Throw "*Unknown export area 'Everything'*Valid areas: Discovery*"
    }

    It 'refuses a choice that leaves nothing to export' {
        { Resolve-HCSExportArea -Include 'Waves' -SkipMigrationStatus -Exclude 'Discovery' } | Should -Not -Throw
        { Resolve-HCSExportArea -Include 'Migration' -SkipMigrationStatus } | Should -Throw '*No export areas left*'
    }

    It 'reads list settings from the parameter, then config, then environment' {
        $script:config = @{ include_areas = @('Waves', 'Migration') }
        $env:WAGONMASTER_INCLUDE_AREAS = 'Discovery, Assessments'
        $list = Get-HCSListSetting -ParameterValue @('ResourceGraph') -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS'
        $list | Should -Be @('ResourceGraph')
        $list = Get-HCSListSetting -ParameterValue @() -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS'
        $list | Should -Be @('Waves', 'Migration')
        $script:config = @{ include_areas = 'Waves,Migration' }
        $list = Get-HCSListSetting -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS'
        $list | Should -Be @('Waves', 'Migration')
        $script:config = @{ include_areas = @() }
        $list = Get-HCSListSetting -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS'
        $list | Should -Be @('Discovery', 'Assessments')
        $env:WAGONMASTER_INCLUDE_AREAS = $null
        $list = Get-HCSListSetting -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS'
        $list.Count | Should -Be 0
    }

    It 'records areas not chosen as Skipped in the summary' {
        Add-HCSSkippedArea -Areas @('Discovery', 'Assessments', 'BusinessCase', 'Waves', 'Migration')
        $rows = @(ConvertTo-HCSSummary -CallLog @($script:manifest))
        @($rows.Dataset) | Should -Be @('Area: Dependencies', 'Area: ResourceGraph', 'Area: Software')
        @($rows.Status | Select-Object -Unique) | Should -Be @('Skipped')
        $rows[0].Calls | Should -Be 0
    }

    It 'runs only business cases when Assessments is not chosen' {
        $apId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @() } }
        Export-HCSAssessmentData -ResourceIds @($apId) -Project 'p' -Areas @('BusinessCase')
        @($script:manifest.Dataset) | Should -Be @('BusinessCase')
    }

    It 'skips business cases when only Assessments is chosen' {
        $apId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/assessmentProjects/ap1"
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @() } }
        Export-HCSAssessmentData -ResourceIds @($apId) -Project 'p' -Areas @('Assessments')
        @($script:manifest.Dataset) | Should -Contain 'Assessment_Groups'
        @($script:manifest.Dataset) | Should -Not -Contain 'BusinessCase'
    }
}

Describe 'Dry run plan and start up output' {
    BeforeAll {
        $script:rgPath = "/subscriptions/$($script:sub)/resourceGroups/rg/providers"
        $script:planIds = @(
            "$($script:rgPath)/Microsoft.OffAzure/MasterSites/ms1"
            "$($script:rgPath)/Microsoft.OffAzure/VMwareSites/vm1"
            "$($script:rgPath)/Microsoft.Migrate/assessmentProjects/ap1"
            "$($script:rgPath)/Microsoft.RecoveryServices/vaults/v1"
            "$($script:rgPath)/Microsoft.DataReplication/replicationVaults/dr1"
            "$($script:rgPath)/Microsoft.ApplicationMigration/oracleSites/or1"
            "$($script:rgPath)/Microsoft.DependencyMap/maps/map1"
        )
    }

    It 'groups resources by how they will be exported' {
        $plan = @(Get-HCSExportPlan -ResourceIds $script:planIds -Areas @('Discovery', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'ResourceGraph'))
        $plan.Count | Should -Be 7
        ($plan | Where-Object Name -eq 'vm1').Handling | Should -Be 'Exported directly: Discovery'
        ($plan | Where-Object Name -eq 'ms1').Handling | Should -Be 'Exported directly: Discovery'
        ($plan | Where-Object Name -eq 'ap1').Handling | Should -Be 'Exported directly: Assessments and business cases'
        ($plan | Where-Object Name -eq 'dr1').Handling | Should -Be 'Exported directly: Migration status'
        ($plan | Where-Object Name -eq 'or1').Handling | Should -Be 'Resource Graph only'
        ($plan | Where-Object Name -eq 'or1').Type | Should -Be 'Microsoft.ApplicationMigration/oracleSites'
        ($plan | Where-Object Name -eq 'map1').Handling | Should -Be 'Resource Graph only: its own area is not selected'
    }

    It 'marks resources whose area is not selected' {
        $plan = @(Get-HCSExportPlan -ResourceIds $script:planIds -Areas @('Discovery'))
        ($plan | Where-Object Name -eq 'vm1').Handling | Should -Be 'Exported directly: Discovery'
        ($plan | Where-Object Name -eq 'v1').Handling | Should -Be 'Not exported: area not selected'
        ($plan | Where-Object Name -eq 'or1').Handling | Should -BeLike 'Not exported: no direct calls*'
    }

    It 'counts Resource Graph coverage for resources whose own area is not selected' {
        $plan = @(Get-HCSExportPlan -ResourceIds $script:planIds -Areas @('ResourceGraph'))
        ($plan | Where-Object Name -eq 'vm1').Handling | Should -Be 'Resource Graph only: its own area is not selected'
        ($plan | Where-Object Name -eq 'v1').Handling | Should -Be 'Resource Graph only: its own area is not selected'
        ($plan | Where-Object Name -eq 'or1').Handling | Should -Be 'Resource Graph only'
    }

    It 'claims Resource Graph coverage only inside the queried resource group' {
        $outside = "/subscriptions/$($script:sub)/resourceGroups/other-rg/providers/Microsoft.RecoveryServices/vaults/far"
        $outsideSite = "/subscriptions/$($script:sub)/resourceGroups/other-rg/providers/Microsoft.ApplicationMigration/oracleSites/far-or"
        $plan = @(Get-HCSExportPlan -ResourceIds (@($script:planIds) + $outside + $outsideSite) -Areas @('Discovery', 'ResourceGraph') -Subscription $script:sub -ResourceGroup 'RG')
        ($plan | Where-Object Name -eq 'v1').Handling | Should -Be 'Resource Graph only: its own area is not selected'
        ($plan | Where-Object Name -eq 'far').Handling | Should -Be 'Not exported: area not selected'
        ($plan | Where-Object Name -eq 'far-or').Handling | Should -BeLike 'Not exported: no direct calls, and outside the resource group*'
    }

    It 'counts the sites a master site adds' {
        $ms = "$($script:rgPath)/Microsoft.OffAzure/MasterSites/ms1"
        $solutions = @([pscustomobject]@{ properties = @{ details = @{ extendedDetails = @{ site = $ms } } } })
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ properties = @{ sites = @("$($script:rgPath)/Microsoft.OffAzure/VMwareSites/vm1", "$($script:rgPath)/Microsoft.ApplicationMigration/oracleSites/or1") } } }
        $ids = Get-HCSLinkedResourceId -Solutions $solutions -ResourceGroup 'rg'
        $ids.Count | Should -Be 3
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -eq 'Found 1 resources linked to the project through its solutions.' } -Times 1 -Exactly
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -eq 'Master sites list 2 more sites: 3 linked resources in total.' } -Times 1 -Exactly
    }

    It 'imports a module only when it is not loaded yet' {
        Mock Get-Module { [pscustomobject]@{ Name = 'Az.Accounts' } }
        Mock Import-Module { }
        Install-HCSModuleIfMissing -Name 'Az.Accounts'
        Should -Invoke Import-Module -Times 0 -Exactly
        Mock Get-Module { $null } -ParameterFilter { -not $ListAvailable }
        Install-HCSModuleIfMissing -Name 'Az.Accounts'
        Should -Invoke Import-Module -Times 1 -Exactly
    }
}

Describe 'Finding projects across subscriptions' {
    BeforeAll {
        function New-ProjectRow {
            param([string]$Name, [string]$Rg = 'rg1', [string]$Sub = '11111111-1111-1111-1111-111111111111', [string]$SubName = 'Sub One', [string]$Location = 'eastus')
            [pscustomobject]@{ name = $Name; resourceGroup = $Rg; subscriptionId = $Sub; subscriptionName = $SubName; location = $Location }
        }
    }

    It 'queries every visible subscription, follows paging and maps the rows' {
        $script:graphCalls = 0
        Mock Search-AzGraph {
            $script:graphCalls++
            if ($script:graphCalls -eq 1) { return [pscustomobject]@{ Data = @((New-ProjectRow -Name 'zeta'), (New-ProjectRow -Name 'alpha' -Rg 'rg2')); SkipToken = 'more' } }
            [pscustomobject]@{ Data = @(New-ProjectRow -Name 'beta' -Sub '22222222-2222-2222-2222-222222222222' -SubName 'Sub Two'); SkipToken = $null }
        }
        $projects = Find-HCSProject
        Should -Invoke Search-AzGraph -Times 2 -Exactly
        Should -Invoke Search-AzGraph -ParameterFilter { $Query -like "*microsoft.migrate/migrateprojects*" -and -not $Subscription } -Times 2 -Exactly
        # Resource Graph returns a skip token only when id is kept in every outer projection.
        Should -Invoke Search-AzGraph -ParameterFilter {
            $projections = @([regex]::Matches($Query, '(?m)^\| project (.*)$') | ForEach-Object { $_.Groups[1].Value })
            $projections.Count -gt 0 -and @($projections | Where-Object { $_ -notmatch '^id,' }).Count -eq 0
        } -Times 2 -Exactly
        @($projects.Name) | Should -Be @('alpha', 'beta', 'zeta')
        $projects[1].SubscriptionName | Should -Be 'Sub Two'
        $projects[0].ResourceGroup | Should -Be 'rg2'
        @($projects[0].PSObject.Properties.Name) | Should -Be @('Name', 'ResourceGroup', 'SubscriptionId', 'SubscriptionName', 'Location')
    }

    It 'narrows the list to values already given, ignoring case' {
        Mock Search-AzGraph {
            [pscustomobject]@{ Data = @((New-ProjectRow -Name 'p1'), (New-ProjectRow -Name 'p2' -Rg 'rg2'), (New-ProjectRow -Name 'p1' -Rg 'rg3' -Sub '22222222-2222-2222-2222-222222222222')); SkipToken = $null }
        }
        (Find-HCSProject -ResourceGroup 'RG2').Name | Should -Be 'p2'
        $projects = Find-HCSProject -Project 'P1'
        $projects.Count | Should -Be 2
        $projects = Find-HCSProject -Project 'p1' -Subscription '22222222-2222-2222-2222-222222222222'
        $projects.Count | Should -Be 1
        $projects[0].ResourceGroup | Should -Be 'rg3'
    }

    It 'returns an empty list when the identity can see no projects' {
        Mock Search-AzGraph { [pscustomobject]@{ Data = @(); SkipToken = $null } }
        $projects = Find-HCSProject
        $projects.Count | Should -Be 0
    }

    It 'stops with advice when no project is found' {
        { Select-HCSProject -Projects @() -Filter " named 'x'" } | Should -Throw "*No Azure Catalyst project found named 'x'*-ListProjects*"
    }

    It 'uses the only project without asking' {
        Mock Select-HCSFromList { throw 'should not prompt' }
        $one = [pscustomobject]@{ Name = 'p1'; ResourceGroup = 'rg1'; SubscriptionId = 's'; SubscriptionName = 'S'; Location = 'eastus' }
        (Select-HCSProject -Projects @($one) -CanPrompt).Name | Should -Be 'p1'
        Should -Invoke Write-HCSLog -ParameterFilter { $Message -like 'One Azure Catalyst project found: p1*' } -Times 1 -Exactly
    }

    It 'asks which project when several are found and someone can answer' {
        $list = @(
            [pscustomobject]@{ Name = 'p1'; ResourceGroup = 'rg1'; SubscriptionId = 's1'; SubscriptionName = 'S1'; Location = 'eastus' }
            [pscustomobject]@{ Name = 'p2'; ResourceGroup = 'rg2'; SubscriptionId = 's2'; SubscriptionName = ''; Location = 'westus' }
        )
        Mock Select-HCSFromList { $script:labels = @($Items | ForEach-Object { & $Label $_ }); $Items[1] }
        (Select-HCSProject -Projects $list -CanPrompt).Name | Should -Be 'p2'
        $script:labels[0] | Should -Be 'p1  (subscription: S1, resource group: rg1, region: eastus)'
        $script:labels[1] | Should -Be 'p2  (subscription: s2, resource group: rg2, region: westus)'
    }

    It 'stops with advice when several are found and no one can answer' {
        $list = @(
            [pscustomobject]@{ Name = 'p1'; ResourceGroup = 'rg1'; SubscriptionId = 's1' }
            [pscustomobject]@{ Name = 'p2'; ResourceGroup = 'rg2'; SubscriptionId = 's2' }
        )
        { Select-HCSProject -Projects $list } | Should -Throw '*Found 2 Azure Catalyst projects*-ProjectName and -ResourceGroupName*-ListProjects*'
    }
}

Describe 'API versions' {
    It 'uses a Data Replication version Azure still supports' {
        $ApiVersions.DataReplication | Should -Be '2024-09-01'
    }

    It 'uses the stable versions checked against a live project in #24' {
        # 2023-01-01 is in Microsoft's specs for migrateProjects but Azure rejects it; 2020-05-01 is the newest it accepts.
        $ApiVersions.MigrateProject | Should -Be '2020-05-01'
        $ApiVersions.Assessment | Should -Be '2024-01-15'
        $ApiVersions.WebAppAssessment | Should -Be '2024-01-15'
        $ApiVersions.BusinessCase | Should -BeLike '*-preview'
        $ApiVersions.Contains('AssessmentPreview') | Should -BeFalse
    }
}

Describe 'Run folder setup fixes from review' {
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:savedLog = $script:logFile
        $script:logFile = Join-Path $TestDrive "start-$([guid]::NewGuid()).log"
    }
    AfterEach {
        $script:output = $null
        $script:logFile = $script:savedLog
    }

    It 'writes datasets read before the run folder existed, such as the project and its solutions' {
        Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @(@{ id = 'p1'; name = 'p1' }) } }
        [void](Add-HCSDataset -DatasetName 'Project_Solutions' -Path '/project/solutions?api-version=1')
        $run = Initialize-HCSRunFolder -OutputRoot (Join-Path $TestDrive "out-$([guid]::NewGuid())") -Project 'p'
        $script:datasets['Project_Solutions'].Count | Should -Be 0
        Complete-HCSPendingDataset
        @(Import-Csv (Join-Path $run.CsvFolder 'Project_Solutions.csv')).id | Should -Be @('p1')
        Join-Path $run.JsonFolder 'Project_Solutions.json' | Should -Exist
    }

    It 'resolves a relative output path against the PowerShell location, not the process folder' {
        $work = Join-Path $TestDrive "loc-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $work | Out-Null
        Push-Location $work
        try {
            $run = Initialize-HCSRunFolder -OutputRoot 'relative-out' -Project 'p'
            [System.IO.Path]::IsPathRooted($run.RunFolder) | Should -BeTrue
            $run.RunFolder | Should -BeLike (Join-Path $work 'relative-out\p-*')
            Save-HCSDatasetRecord -DatasetName 'Rel' -Records @([pscustomobject]@{ id = 1 })
            Join-Path $run.PartsFolder 'Rel.jsonl' | Should -Exist
        } finally {
            Pop-Location
        }
    }
}

Describe 'Dependency export' {
    BeforeAll {
        $script:mapId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.DependencyMap/maps/map1"
        $script:siteId = "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.OffAzure/VMwareSites/site1"
        $script:statusUri = 'https://management.azure.com/operations/op1?api-version=1'
        $script:blobLink = 'https://acct1.blob.core.windows.net/exports/out.csv?sv=2024&sig=SECRETSIG'
        $script:postPath = "$($script:mapId)/exportDependencies?api-version=2025-07-01-preview"
        $script:locationUri = 'https://management.azure.com/results/r1?api-version=1'
    }
    BeforeEach {
        $script:datasets = [ordered]@{}
        $script:manifest = [System.Collections.Generic.List[object]]::new()
        $script:output = $null
        $script:deniedScopes = [ordered]@{}
        $script:runOut = Join-Path $TestDrive "dep-$([guid]::NewGuid())"
        New-Item -ItemType Directory -Path $script:runOut | Out-Null
        $script:finalBody = @{ status = 'Succeeded'; properties = @{ exportedDataSasUri = $script:blobLink; statusCode = 'Ok' } }
        $script:postResponse = [pscustomobject]@{ StatusCode = 202; Content = ''; Headers = @{ 'Azure-AsyncOperation' = $script:statusUri } }
        Mock Invoke-AzRestMethod {
            if ($Method -eq 'POST') { return $script:postResponse }
            if ($Uri -eq $script:statusUri) { return New-ArmResponse -Body $script:finalBody }
            if ($Uri -eq $script:locationUri) { return New-ArmResponse -Body @{ properties = @{ exportedDataSasUri = $script:blobLink } } }
            New-ArmResponse -Body @{ value = @(@{ id = $script:mapId; name = 'map1' }) }
        }
        Mock Invoke-WebRequest { Set-Content -Path $OutFile -Value 'a,b' }
    }

    Context 'helpers' {
        It 'reads a header from real HTTP headers in any case, and from a dictionary' {
            $message = [System.Net.Http.HttpResponseMessage]::new()
            $message.Headers.Add('Azure-AsyncOperation', 'https://management.azure.com/op')
            Get-HCSResponseHeader -Response ([pscustomobject]@{ Headers = $message.Headers }) -Name 'azure-asyncoperation' | Should -Be 'https://management.azure.com/op'
            Get-HCSResponseHeader -Response ([pscustomobject]@{ Headers = $message.Headers }) -Name 'Location' | Should -Be ''
            Get-HCSResponseHeader -Response ([pscustomobject]@{ Headers = @{ Location = 'https://x/y' } }) -Name 'location' | Should -Be 'https://x/y'
            Get-HCSResponseHeader -Response ([pscustomobject]@{ StatusCode = 200 }) -Name 'Location' | Should -Be ''
        }

        It 'builds the export request itself, and refuses anything that is not a dependency map' {
            $response = Invoke-HCSArmPost -MapId $script:mapId -ApplianceName 'site1', 'site2'
            $response.StatusCode | Should -Be 202
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Path -eq $script:postPath -and $Payload -eq '{"applianceNameList":["site1","site2"]}' }
            foreach ($bad in "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.Migrate/migrateProjects/p",
                "$($script:mapId)?x=1", "$($script:mapId)/exportDependencies", "$($script:mapId)/discoverySources/s1", 'https://evil.example/x',
                "/subscriptions/$($script:sub)/resourceGroups/../providers/Microsoft.DependencyMap/maps/map1",
                "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.DependencyMap/maps/..",
                "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.DependencyMap/maps/m%2F..%2Fx",
                '/subscriptions/not-a-guid/resourceGroups/rg/providers/Microsoft.DependencyMap/maps/map1') {
                { Invoke-HCSArmPost -MapId $bad -ApplianceName 'a' } | Should -Throw '*only starts the dependency map export*'
            }
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly
        }

        It 'follows an operation address only on an Azure management host' {
            Get-HCSOperationAddress -Address '' | Should -Be ''
            Get-HCSOperationAddress -Address 'https://management.azure.com/op?x=1' | Should -Be 'https://management.azure.com/op?x=1'
            Get-HCSOperationAddress -Address 'https://management.usgovcloudapi.net/op' | Should -Be 'https://management.usgovcloudapi.net/op'
            Get-HCSOperationAddress -Address 'https://management.azure.com/op/1?api-version=1&s=a%2Fb..c&t=638' | Should -Be 'https://management.azure.com/op/1?api-version=1&s=a%2Fb..c&t=638'
            Get-HCSOperationAddress -Address "/subscriptions/$($script:sub)/providers/x/operations/1" | Should -Be "/subscriptions/$($script:sub)/providers/x/operations/1"
            foreach ($bad in 'http://management.azure.com/op', 'https://evil.example/op', 'https://management.azure.com.evil.example/op', 'https://management.azure.com@evil.example/op', '//evil.example/op',
                '/subscriptions/x/../../evil', '/subscriptions/x/..', 'https://management.azure.com/a/../b', '/subscriptions/x%2F..%2Fy', '/subscriptions/x\y') {
                { Get-HCSOperationAddress -Address $bad } | Should -Throw '*not on an Azure management host*'
            }
        }

        It 'turns a refused POST into an error that carries the status code' {
            Mock Invoke-AzRestMethod { New-ArmResponse -StatusCode 403 -Body @{ error = @{ code = 'AuthorizationFailed'; message = 'no' } } }
            $caught = $null
            try { Invoke-HCSArmPost -MapId $script:mapId -ApplianceName 'a' } catch { $caught = $_ }
            $caught.Exception.Message | Should -Be 'HTTP 403 AuthorizationFailed: no'
            $caught.Exception.Data['StatusCode'] | Should -Be 403
        }

        It 'waits for a long running operation, and stops on failure or timeout' {
            $script:polls = 0
            Mock Invoke-AzRestMethod { $script:polls++; New-ArmResponse -Body @{ status = $(if ($script:polls -lt 3) { 'Running' } else { 'Succeeded' }); properties = @{ x = 1 } } }
            (Wait-HCSOperation -StatusUri $script:statusUri).properties.x | Should -Be 1
            $script:polls | Should -Be 3
            Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ status = 'Failed'; error = @{ message = 'No data in range.' } } }
            { Wait-HCSOperation -StatusUri $script:statusUri } | Should -Throw 'The export failed. No data in range.'
            Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ status = 'Running' } }
            { Wait-HCSOperation -StatusUri $script:statusUri -TimeoutSeconds 0 } | Should -Throw '*did not finish within 0 seconds*'
        }

        It 'accepts a final result without a status once it holds the file link' {
            Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ properties = @{ exportedDataSasUri = $script:blobLink } } }
            (Wait-HCSOperation -StatusUri $script:statusUri -TimeoutSeconds 0).properties.exportedDataSasUri | Should -Be $script:blobLink
            Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ properties = @{ other = 1 } } }
            { Wait-HCSOperation -StatusUri $script:statusUri -TimeoutSeconds 0 } | Should -Throw '*did not finish*'
        }

        It 'downloads only from Azure blob storage over https, without following redirects' {
            foreach ($bad in 'http://acct1.blob.core.windows.net/x', 'https://evil.example/x?sig=1', 'https://acct1.blob.core.windows.net.evil.example/x', 'https://management.azure.com/x') {
                { Save-HCSExportFile -Link $bad -Path (Join-Path $TestDrive 'f.csv') } | Should -Throw '*not an Azure blob storage address*'
            }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
            Save-HCSExportFile -Link $script:blobLink -Path (Join-Path $TestDrive 'f.csv')
            Save-HCSExportFile -Link 'https://acct1.blob.core.usgovcloudapi.net/x?sig=1' -Path (Join-Path $TestDrive 'g.csv')
            Should -Invoke Invoke-WebRequest -Times 2 -Exactly
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:blobLink -and $OutFile -like '*f.csv.partial' -and $MaximumRedirection -eq 0 }
            Join-Path $TestDrive 'f.csv' | Should -Exist
            Join-Path $TestDrive 'f.csv.partial' | Should -Not -Exist
        }

        It 'leaves no partial file when a download fails, and keeps an earlier good file' {
            $target = Join-Path $TestDrive "keep-$([guid]::NewGuid()).csv"
            Set-Content -Path $target -Value 'good'
            Mock Invoke-WebRequest { Set-Content -Path $OutFile -Value 'half'; throw 'connection lost' }
            { Save-HCSExportFile -Link $script:blobLink -Path $target } | Should -Throw 'connection lost'
            "$target.partial" | Should -Not -Exist
            (Get-Content -Path $target -Raw).Trim() | Should -Be 'good'
        }
    }

    Context 'Export-HCSDependencyData' {
        It 'starts the export for each map, waits, and saves the file unchanged without logging the link' {
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'

            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' -and $Path -eq $script:postPath -and $Payload -eq '{"applianceNameList":["site1"]}' }
            Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:blobLink -and $OutFile -like (Join-Path (Join-Path $script:runOut 'dependencies') 'map1-????????????-dependencies.csv.partial') }
            $saved = @(Get-ChildItem -Path (Join-Path $script:runOut 'dependencies'))
            $saved.Count | Should -Be 1
            $saved[0].Name | Should -Match '^map1-[0-9a-f]{12}-dependencies\.csv$'
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'OK'
            $row.Source | Should -Be "$($script:mapId)/exportDependencies"
            $row.Message | Should -BeLike "Saved dependencies/$($saved[0].Name) *"
            $script:datasets['Dependencies_Maps'][0]._Project | Should -Be 'p'
            $script:datasets.Contains('Dependencies_DiscoverySources') | Should -BeTrue
            (ConvertTo-Json -InputObject @($script:manifest) -Depth 5) | Should -Not -Match 'SECRETSIG'
            Should -Invoke Write-HCSLog -Times 0 -ParameterFilter { $Message -match 'SECRETSIG' }
        }

        It 'reads the final result from Location when the status document has no file link' {
            $script:finalBody = @{ status = 'Succeeded' }
            $script:postResponse = [pscustomobject]@{ StatusCode = 202; Content = ''; Headers = @{ 'Azure-AsyncOperation' = $script:statusUri; Location = $script:locationUri } }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            ($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be 'OK'
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Uri -eq $script:locationUri }
        }

        It 'never sends the sign in token to an operation address off Azure management' {
            $script:postResponse = [pscustomobject]@{ StatusCode = 202; Content = ''; Headers = @{ 'Azure-AsyncOperation' = 'https://evil.example/op?sig=SECRETSIG' } }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'Error'
            $row.Message | Should -BeLike '*not on an Azure management host*'
            Should -Invoke Invoke-AzRestMethod -Times 0 -Exactly -ParameterFilter { $Uri -like '*evil*' }
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }

        It 'keeps the files of maps that share a name apart, and keeps the name stable between runs' {
            $other = "/subscriptions/$($script:sub)/resourceGroups/rg2/providers/Microsoft.DependencyMap/maps/map1"
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId, $other) -OutputFolder $script:runOut -Project 'p'
            $names = @(Get-ChildItem -Path (Join-Path $script:runOut 'dependencies') | ForEach-Object Name)
            $names.Count | Should -Be 2
            @($names | Select-Object -Unique).Count | Should -Be 2
            @($script:manifest | Where-Object { $_.Dataset -eq 'Dependencies_Export' -and $_.Status -eq 'OK' }).Count | Should -Be 2
            $second = Join-Path $TestDrive "again-$([guid]::NewGuid())"
            New-Item -ItemType Directory -Path $second | Out-Null
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId, $other) -OutputFolder $second -Project 'p'
            @(Get-ChildItem -Path (Join-Path $second 'dependencies') | ForEach-Object Name | Sort-Object) | Should -Be @($names | Sort-Object)
        }

        It 'follows the Location header when there is no Azure-AsyncOperation header' {
            $script:postResponse = [pscustomobject]@{ StatusCode = 202; Content = ''; Headers = @{ Location = $script:statusUri } }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            ($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be 'OK'
        }

        It 'uses a result returned straight away, with no operation to follow' {
            $script:postResponse = [pscustomobject]@{ StatusCode = 200; Content = ($script:finalBody | ConvertTo-Json -Depth 5 -Compress); Headers = @{} }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            ($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be 'OK'
        }

        It 'finds the map in the resource group when none is linked' {
            Export-HCSDependencyData -ResourceIds @($script:siteId) -OutputFolder $script:runOut -Project 'p' -Subscription $script:sub -ResourceGroup 'rg'
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Method -eq 'POST' }
            Should -Invoke Invoke-AzRestMethod -Times 1 -Exactly -ParameterFilter { $Path -eq "/subscriptions/$($script:sub)/resourceGroups/rg/providers/Microsoft.DependencyMap/maps?api-version=2025-07-01-preview" }
            ($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be 'OK'
        }

        It 'records NotAvailable, and sends nothing, when the project has no dependency map' {
            Mock Invoke-AzRestMethod { New-ArmResponse -Body @{ value = @() } }
            Export-HCSDependencyData -ResourceIds @($script:siteId) -OutputFolder $script:runOut -Project 'p' -Subscription $script:sub -ResourceGroup 'rg'
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'NotAvailable'
            $row.Message | Should -BeLike 'No dependency map was found*'
            Should -Invoke Invoke-AzRestMethod -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
        }

        It 'does not send the export when no discovery appliance is linked' {
            Export-HCSDependencyData -ResourceIds @($script:mapId) -OutputFolder $script:runOut -Project 'p'
            ($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be 'NotAvailable'
            Should -Invoke Invoke-AzRestMethod -Times 0 -Exactly -ParameterFilter { $Method -eq 'POST' }
        }

        It 'records a refused export as AccessDenied with the permission Azure names, and does not stop' {
            $script:denyText = "The client 'abc' with object id '123' does not have authorization to perform action 'Microsoft.DependencyMap/maps/exportDependencies/action' over scope '/x'."
            Mock Invoke-AzRestMethod {
                if ($Method -eq 'POST') { return New-ArmResponse -StatusCode 403 -Body @{ error = @{ code = 'AuthorizationFailed'; message = $script:denyText } } }
                New-ArmResponse -Body @{ value = @() }
            }
            { Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p' } | Should -Not -Throw
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'AccessDenied'
            $row.Action | Should -Be 'Microsoft.DependencyMap/maps/exportDependencies/action'
            $row.Message | Should -Not -Match "abc|object id '123'"
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }

        It 'records an export that finishes without a file as an Error' {
            $script:finalBody = @{ status = 'Succeeded'; properties = @{ statusCode = 'NoDataAvailable' } }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'Error'
            $row.Message | Should -BeLike '*returned no file (status code NoDataAvailable)*'
        }

        It 'never downloads from an address that is not Azure blob storage' {
            $script:finalBody = @{ status = 'Succeeded'; properties = @{ exportedDataSasUri = 'https://evil.example/x?sig=SECRETSIG' } }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            $row = $script:manifest | Where-Object Dataset -eq 'Dependencies_Export'
            $row.Status | Should -Be 'Error'
            $row.Message | Should -Not -Match 'SECRETSIG|evil.example'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }

        It 'records an export that does not start as NotAvailable on 404 and Error on a server failure' {
            Mock Invoke-AzRestMethod {
                if ($Method -eq 'POST') { return New-ArmResponse -StatusCode $script:postStatus -Body @{ error = @{ code = 'X'; message = 'no' } } }
                New-ArmResponse -Body @{ value = @() }
            }
            $script:postStatus = 404
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            $script:postStatus = 500
            Mock Start-Sleep { }
            Export-HCSDependencyData -ResourceIds @($script:siteId, $script:mapId) -OutputFolder $script:runOut -Project 'p'
            @($script:manifest | Where-Object Dataset -eq 'Dependencies_Export').Status | Should -Be @('NotAvailable', 'Error')
        }
    }

    Context 'planning' {
        It 'lists a dependency map as exported directly only when the Dependencies area is chosen' {
            $ids = @($script:siteId, $script:mapId)
            (Get-HCSExportPlan -ResourceIds $ids -Areas @('Discovery', 'Dependencies') | Where-Object Type -eq 'Microsoft.DependencyMap/maps').Handling | Should -Be 'Exported directly: Dependencies'
            (Get-HCSExportPlan -ResourceIds $ids -Areas @('Discovery') | Where-Object Type -eq 'Microsoft.DependencyMap/maps').Handling | Should -Be 'Not exported: area not selected'
        }
    }
}
