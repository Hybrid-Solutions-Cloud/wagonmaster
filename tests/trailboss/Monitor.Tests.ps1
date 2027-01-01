#Requires -Modules Pester

# Trailboss Monitor on recorded, made up answers. Nothing here signs in to or calls anything.

BeforeAll {
    $root = Join-Path $PSScriptRoot '../..'
    $script:monitor = Join-Path $root 'src/trailboss/monitor'
    foreach ($file in 'Get-HCSValue', 'Invoke-HCSArmGet', 'Get-HCSBlob', 'Read-HCSAzureState', 'Read-HCSRecord', 'Get-HCSServerReading', 'Send-HCSAlert', 'Invoke-HCSDailyExport', 'Invoke-HCSMonitorRun') {
        . (Join-Path $script:monitor "functions/$file.ps1")
    }
    foreach ($file in 'ConvertFrom-HCSJsonByte', 'Test-HCSPlan') {
        . (Join-Path $root "src/trailboss/plan/functions/$file.ps1")
    }
    $script:recorded = Join-Path $PSScriptRoot 'recorded/monitor'
    $script:planText = Get-Content -LiteralPath (Join-Path $root 'samples/trailboss/plans/good.json') -Raw
    $script:planHash = Get-HCSByteHash -Byte ([System.Text.Encoding]::UTF8.GetBytes($script:planText))

    # Stand ins for the Az commands, so the tests need no module and can never call Azure.
    function Invoke-AzRestMethod { param([string]$Path, [string]$Uri, [string]$Method, [string]$Payload) throw 'not mocked' }
    function Get-AzAccessToken { param([string]$ResourceUrl) throw 'not mocked' }
    function Get-AzKeyVaultSecret { param([string]$VaultName, [string]$Name, [switch]$AsPlainText) throw 'not mocked' }

    function Get-Recorded {
        param([string]$Name)
        Get-Content -LiteralPath (Join-Path $script:recorded "$Name.json") -Raw | ConvertFrom-Json -Depth 30
    }

    function Set-Blob {
        param([string]$Container, [string]$Name, $Value, [string]$LastModified)
        $text = if ($Value -is [string]) { $Value } else { ConvertTo-Json -InputObject $Value -Depth 30 -Compress }
        $script:blobs["$Container/$Name"] = @{ Bytes = [System.Text.Encoding]::UTF8.GetBytes($text); LastModified = $LastModified }
    }

    function Get-Blob {
        param([string]$Path)
        [System.Text.Encoding]::UTF8.GetString($script:blobs[$Path].Bytes) | ConvertFrom-Json -Depth 30
    }

    function Add-Journal {
        param([string]$Server, [object[]]$Entry)
        $text = ($Entry | ForEach-Object { ConvertTo-Json -InputObject $_ -Compress }) -join "`n"
        Set-Blob -Container 'journal' -Name "wave-02/$Server.jsonl" -Value $text
    }

    function Add-Approval {
        param([string]$Name, [hashtable]$Data, [string]$Folder = 'wave-02')
        $body = @{ schema = 1; id = [guid]::NewGuid().ToString(); planHash = $script:planHash; by = 'engineer.one@iic.example' } + @{}
        foreach ($key in $Data.Keys) { $body[$key] = $Data[$key] }
        Set-Blob -Container 'approvals' -Name "$Folder/$Name.json" -Value $body
    }

    function Invoke-Run {
        param([string]$At = '2030-01-11T20:00:00Z', [switch]$DryRun, [hashtable]$Change = @{})
        # The script runs under strict mode, so the functions are tested under it.
        Set-StrictMode -Version Latest
        $config = @{ storage_account = 'iicstorage01'; waves = @('wave-02'); run_installed = $false; key_vault_name = 'kv-iic'; alert_secret_name = 'alert-address' }
        foreach ($key in $Change.Keys) { $config[$key] = $Change[$key] }
        Invoke-HCSMonitorRun -Config $config -Now ([datetimeoffset]::Parse($At, [cultureinfo]::InvariantCulture)).UtcDateTime -DryRun:$DryRun
    }
}

Describe 'Trailboss Monitor on recorded answers' {
    BeforeEach {
        $script:blobs = @{}
        $script:calls = [System.Collections.Generic.List[string]]::new()
        $script:writes = [System.Collections.Generic.List[string]]::new()
        $script:posts = [System.Collections.Generic.List[string]]::new()
        $script:teamsStatus = 202
        $script:failProject = $null
        $script:items = Get-Recorded 'migration-items'
        $script:jobs = Get-Recorded 'jobs'
        $script:view = Get-Recorded 'instance-view'
        $script:command = Get-Recorded 'run-command'
        Set-Blob -Container 'plan' -Name 'wave-02/plan.json' -Value $script:planText

        Mock Get-AzAccessToken { [pscustomobject]@{ Token = ConvertTo-SecureString 'made-up' -AsPlainText -Force } }
        Mock Get-AzKeyVaultSecret { 'https://example.invalid/hook' }
        Mock Invoke-AzRestMethod {
            $target = if ($Path) { $Path } else { $Uri }
            $script:calls.Add("$Method $target")
            if ($script:failProject -and $target -match "/migrateProjects/$($script:failProject)/") { return [pscustomobject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed"}}' } }
            $body = switch -Regex ($target) {
                '/solutions\?' { Get-Recorded 'solutions'; break }
                '/replicationMigrationItems\?' { $script:items; break }
                '/replicationJobs\?' { $script:jobs; break }
                '/instanceView\?' { $script:view; break }
                '/runCommands\?' { Get-Recorded 'run-commands'; break }
                '/runCommands/' { $script:command; break }
                default { $null }
            }
            if ($null -eq $body) { return [pscustomobject]@{ StatusCode = 404; Content = '{"error":{"code":"NotFound"}}' } }
            [pscustomobject]@{ StatusCode = 200; Content = (ConvertTo-Json -InputObject $body -Depth 30) }
        }
        Mock Invoke-HCSWeb {
            if ($Method -eq 'POST') {
                $script:posts.Add([System.Text.Encoding]::UTF8.GetString($Body))
                return [pscustomobject]@{ StatusCode = $script:teamsStatus; Bytes = [byte[]]@(); LastModified = $null }
            }
            $address = [uri]$Uri
            $path = [uri]::UnescapeDataString($address.AbsolutePath.TrimStart('/'))
            if ($Method -eq 'PUT') {
                $script:writes.Add($path)
                $script:blobs[$path] = @{ Bytes = $Body; LastModified = $null }
                return [pscustomobject]@{ StatusCode = 201; Bytes = [byte[]]@(); LastModified = $null }
            }
            if ($address.Query -match 'comp=list') {
                $prefix = [uri]::UnescapeDataString([regex]::Match($address.Query, 'prefix=([^&]*)').Groups[1].Value)
                $names = @($script:blobs.Keys | Where-Object { $_.StartsWith("$path/$prefix") } | Sort-Object | ForEach-Object { "<Blob><Name>$($_.Substring($path.Length + 1))</Name></Blob>" })
                $xml = "<EnumerationResults><Blobs>$($names -join '')</Blobs><NextMarker /></EnumerationResults>"
                return [pscustomobject]@{ StatusCode = 200; Bytes = [System.Text.Encoding]::UTF8.GetBytes($xml); LastModified = $null }
            }
            if (-not $script:blobs.ContainsKey($path)) { return [pscustomobject]@{ StatusCode = 404; Bytes = [byte[]]@(); LastModified = $null } }
            [pscustomobject]@{ StatusCode = 200; Bytes = $script:blobs[$path].Bytes; LastModified = $script:blobs[$path].LastModified }
        }
    }

    Context 'A healthy wave without Run and without a journal' {
        It 'shows replication and raises nothing' {
            $result = Invoke-Run
            $result.Due | Should -BeNullOrEmpty
            $status = Get-Blob 'status/status.json'
            @($status.waves[0].servers).Count | Should -Be 3
            $status.waves[0].servers[0].replicationState | Should -Be 'Replicating'
            $status.waves[0].appliances[0].replicating | Should -Be 3
            $result.HeartbeatRenewed | Should -BeTrue
            $script:posts.Count | Should -Be 0
        }

        It 'puts no address and no ID in the status file' {
            $script:items.value[0].properties.health = 'Critical'
            $script:items.value[0].properties.healthErrors = @(@{ summaryMessage = 'Cannot reach 192.0.2.9 for /subscriptions/00000000-0000-0000-0000-000000000000/x' })
            $null = Invoke-Run
            $text = [System.Text.Encoding]::UTF8.GetString($script:blobs['status/status.json'].Bytes)
            $text | Should -Not -Match '192\.0\.2\.'
            $text | Should -Not -Match '/subscriptions/|[0-9a-f]{8}-[0-9a-f]{4}-'
        }

        It 'writes and posts nothing in a dry run' {
            $script:items.value[0].properties.health = 'Critical'
            $result = Invoke-Run -DryRun
            $result.Due.Count | Should -Be 1
            $script:writes.Count | Should -Be 0
            $script:posts.Count | Should -Be 0
        }
    }

    Context 'L15: reading only' {
        It 'sends only GET to Azure management and writes only to status, with every reading used' {
            $script:items.value[1].properties.migrationState = 'MigrationSucceeded'
            $script:items.value[1].properties.lastMigrationTime = '2030-01-11T19:00:00Z'
            $null = Invoke-Run -Change @{ run_installed = $true }
            foreach ($kind in 'solutions', 'replicationMigrationItems', 'replicationJobs', 'instanceView', 'runCommands\?', 'runCommands/') {
                ($script:calls -match $kind) | Should -Not -BeNullOrEmpty -Because $kind
            }
            $script:calls | Where-Object { $_ -notmatch '^GET ' } | Should -BeNullOrEmpty
            $script:writes | Where-Object { $_ -notmatch '^status/' } | Should -BeNullOrEmpty
            Should -Invoke Invoke-HCSWeb -ParameterFilter { $Method -eq 'POST' -and $Uri -notmatch 'example\.invalid' } -Times 0
        }

        It 'has no other way to Azure management and no command that changes anything, in the code' {
            $files = Get-ChildItem -LiteralPath $script:monitor -Recurse -Filter '*.ps1'
            $commands = foreach ($file in $files) {
                $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
                $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
            }
            $az = @($commands | Where-Object { $_.GetCommandName() -match '-Az' })
            $az | ForEach-Object { $_.GetCommandName() } | Sort-Object -Unique |
                Should -Be @('Connect-AzAccount', 'Get-AzAccessToken', 'Get-AzContext', 'Get-AzKeyVaultSecret', 'Invoke-AzRestMethod')
            $rest = @($az | Where-Object { $_.GetCommandName() -eq 'Invoke-AzRestMethod' })
            $rest.Count | Should -Be 1
            $rest[0].Extent.Text | Should -Match '-Method GET$'
        }

        It 'does not follow a next page link to another host' {
            { Invoke-HCSArmGet -Path 'https://example.invalid/next' } | Should -Throw '*outside Azure management*'
        }
    }

    Context 'L13: every fault reaches a person' {
        It 'appliance off: bad health and no new sync' {
            foreach ($item in $script:items.value) {
                $item.properties.health = 'Critical'
                $item.properties.providerSpecificDetails.lastRecoveryPointReceived = '2030-01-10T01:00:00Z'
            }
            $result = Invoke-Run
            @($result.Due -match 'replication health is Critical').Count | Should -Be 3
            @($result.Due -match 'older than 13 hours').Count | Should -Be 3
            $script:posts.Count | Should -Be 1
            $script:posts[0] | Should -Match 'application/vnd\.microsoft\.card\.adaptive'
        }

        It 'bad health is repeated after a day, not at each run' {
            $script:items.value[0].properties.health = 'Warning'
            (Invoke-Run).Sent | Should -Be 1
            (Invoke-Run -At '2030-01-11T20:05:00Z').Sent | Should -Be 0
            (Invoke-Run -At '2030-01-12T20:05:00Z').Due -match 'health' | Should -Not -BeNullOrEmpty
        }

        It 'controller stopped: an old time stamp, only when Run is installed' {
            Set-Blob -Container 'control' -Name 'heartbeat.json' -Value '{}' -LastModified 'Fri, 11 Jan 2030 19:40:00 GMT'
            (Invoke-Run).Due | Should -BeNullOrEmpty
            (Invoke-Run -Change @{ run_installed = $true }).Due -match 'controller' | Should -Not -BeNullOrEmpty
        }

        It 'controller stopped: repeats hourly while a window is open' {
            Add-Approval -Name '20300111T180000Z-approval-a' -Data @{ kind = 'approval'; gate = 'G2'; window = @{ start = '2030-01-11T19:00:00Z'; end = '2030-01-12T04:00:00Z' } }
            $with = @{ run_installed = $true }
            (Invoke-Run -Change $with).Sent | Should -Be 1
            (Invoke-Run -At '2030-01-11T20:30:00Z' -Change $with).Sent | Should -Be 0
            (Invoke-Run -At '2030-01-11T21:01:00Z' -Change $with).Sent | Should -Be 1
        }

        It 'monitor stopped: its time stamp is not renewed once an alert has waited 15 minutes' {
            $script:items.value[0].properties.health = 'Critical'
            $script:teamsStatus = 500
            $heartbeat = Join-Path $TestDrive 'heartbeat.json'
            $with = @{ heartbeat_file = $heartbeat }
            (Invoke-Run -Change $with).HeartbeatRenewed | Should -BeTrue
            (Invoke-Run -At '2030-01-11T20:10:00Z' -Change $with).HeartbeatRenewed | Should -BeTrue
            (Invoke-Run -At '2030-01-11T20:15:00Z' -Change $with).HeartbeatRenewed | Should -BeFalse
            (Get-Content -LiteralPath $heartbeat -Raw) | Should -Match '2030-01-11T20:10:00Z'
            (Get-Blob 'status/status.json').alerts.'health|wave-02|iic-app-024'.pendingSince | Should -Not -BeNullOrEmpty
        }

        It 'an alert that could not be posted is sent later, even if its cause has gone' {
            $script:items.value[0].properties.health = 'Critical'
            $script:teamsStatus = 500
            $null = Invoke-Run
            $script:items.value[0].properties.health = 'Normal'
            $script:teamsStatus = 202
        $script:failProject = $null
            $result = Invoke-Run -At '2030-01-11T20:05:00Z'
            $result.Sent | Should -Be 1
            (Invoke-Run -At '2030-01-11T20:10:00Z').Due | Should -BeNullOrEmpty
        }

        It 'approval missing: a waiting server reaches a person in the daily message, and at once in a window' {
            Add-Journal -Server 'iic-app-024' -Entry @(@{ seq = 1; step = 'O5'; event = 'waiting'; reason = 'no G2 approval' })
            $first = Invoke-Run
            $first.Due -match 'step O5 is waiting for customer and delivery \(G2\): no G2 approval' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T23:00:00Z').Due | Should -BeNullOrEmpty
            (Invoke-Run -At '2030-01-12T20:01:00Z').Due -match 'waiting' | Should -Not -BeNullOrEmpty
        }

        It 'a waiting server already in the daily message is alerted again when its window opens, once' {
            Add-Journal -Server 'iic-app-024' -Entry @(@{ seq = 1; step = 'O7'; event = 'waiting'; reason = 'no G3 approval' })
            Add-Approval -Name '20300111T180000Z-approval-w' -Data @{ kind = 'approval'; gate = 'G2'; window = @{ start = '2030-01-11T21:00:00Z'; end = '2030-01-11T23:00:00Z' } }
            (Invoke-Run).Due -match 'waiting' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T20:30:00Z').Due -match 'waiting' | Should -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T21:05:00Z').Due -match 'waiting' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T22:30:00Z').Due -match 'waiting' | Should -BeNullOrEmpty
        }

        It 'a stopped server is alerted with its reason' {
            Add-Journal -Server 'iic-app-024' -Entry @(@{ seq = 1; step = 'O8'; event = 'stopped'; reason = 'the migrate job failed' })
            (Invoke-Run).Due -match 'STOPPED at step O8: the migrate job failed' | Should -Not -BeNullOrEmpty
            (Get-Blob 'status/status.json').waves[0].stopped | Should -Be 1
        }

        It 'a failed job and an unknown replication state are alerted' {
            $script:jobs.value[0].properties.state = 'Failed'
            $script:items.value[0].properties.migrationState = 'SomethingNew'
            $due = (Invoke-Run).Due
            $due -match 'job IncrementalReplication has state Failed' | Should -Not -BeNullOrEmpty
            $due -match 'unknown replication state' | Should -Not -BeNullOrEmpty
        }

        It 'a new VM whose agent is not ready 30 minutes after the move, not before' {
            $script:items.value[0].properties.migrationState = 'MigrationSucceeded'
            $script:items.value[0].properties.lastMigrationTime = '2030-01-11T19:45:00Z'
            $script:view.vmAgent.statuses[0].displayStatus = 'Not Ready'
            (Invoke-Run).Due | Should -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T20:16:00Z').Due -match 'VM agent is not ready' | Should -Not -BeNullOrEmpty
        }

        It 'a path script that ended with an error code, without its output' {
            $script:items.value[1].properties.migrationState = 'MigrationSucceeded'
            $script:command.properties.instanceView.exitCode = 3
            $due = (Invoke-Run).Due
            $due -match 'script trailboss-path-apply ended Succeeded, exit code 3' | Should -Not -BeNullOrEmpty
            $due -join ' ' | Should -Not -Match 'made up output'
        }

        It 'a copy pass with errors and longer than allowed, once' {
            Add-Approval -Name '20300111T180000Z-confirmation-a' -Data @{ kind = 'confirmation'; step = 'F3'; item = 'passDone'; servers = @('iic-file-001'); start = '2030-01-11T16:00:00Z'; end = '2030-01-11T17:30:00Z'; filesCopied = 10; errors = 2 }
            $due = (Invoke-Run).Due
            $due -match 'had 2 errors' | Should -Not -BeNullOrEmpty
            $due -match 'took 90 minutes, over 60' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-13T20:00:00Z').Due -match 'copy pass' | Should -BeNullOrEmpty
        }

        It 'a withdrawn copy report does not count, and the one before it does' {
            Add-Approval -Name '20300111T170000Z-confirmation-a' -Data @{ id = 'first'; kind = 'confirmation'; step = 'F2'; item = 'firstCopyDone'; servers = @('iic-file-001'); start = '2030-01-11T14:00:00Z'; end = '2030-01-11T14:30:00Z'; errors = 0 }
            Add-Approval -Name '20300111T180000Z-confirmation-b' -Data @{ id = 'wrong'; kind = 'confirmation'; step = 'F3'; item = 'passDone'; servers = @('iic-file-001'); start = '2030-01-11T16:00:00Z'; end = '2030-01-11T18:00:00Z'; errors = 5 }
            Add-Approval -Name '20300111T181000Z-withdrawal-c' -Data @{ kind = 'withdrawal'; withdraws = 'wrong' }
            (Invoke-Run).Due -match 'copy pass' | Should -BeNullOrEmpty
            (Get-Blob 'status/status.json').waves[0].servers[1].lastPass.minutes | Should -Be 30
        }

        It 'an operator request, until it is confirmed' {
            Add-Journal -Server 'iic-file-001' -Entry @(@{ seq = 7; step = 'F2'; event = 'started'; action = 'A5' })
            (Invoke-Run).Due -match 'operator request, start the copy \(iic-file-001-e\)' | Should -Not -BeNullOrEmpty
            Add-Journal -Server 'iic-file-001' -Entry @(@{ seq = 7; step = 'F2'; event = 'started'; action = 'A5' }, @{ seq = 8; step = 'F2'; event = 'handDone' })
            $null = Invoke-Run -At '2030-01-11T20:05:00Z'
            @((Get-Blob 'status/status.json').alerts.PSObject.Properties.Name) -match 'operator' | Should -BeNullOrEmpty
        }

        It 'a refused plan, an ignored approval and the stop switch, once each' {
            Add-Approval -Name '20300111T180000Z-approval-b' -Data @{ kind = 'approval'; gate = 'G1'; planHash = 'old' }
            Add-Approval -Folder '_switch' -Name '20300111T190000Z-stop-c' -Data @{ kind = 'stop' }
            $due = (Invoke-Run).Due
            $due -match 'approval file is ignored because it is for another version' | Should -Not -BeNullOrEmpty
            $due -match 'stop switch was set to stop' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-12T20:00:00Z').Due -match 'approval file|stop switch' | Should -BeNullOrEmpty
            Set-Blob -Container 'plan' -Name 'wave-02/plan.json' -Value '{ "schema": 99 }'
            (Invoke-Run -At '2030-01-12T20:05:00Z').Due -match 'plan file is refused' | Should -Not -BeNullOrEmpty
        }

        It 'a reading that fails is alerted, keeps the last status and stops the time stamp' {
            $null = Invoke-Run
            $script:items = $null
            $result = Invoke-Run -At '2030-01-11T20:05:00Z'
            $result.Due -match 'cannot read it\. HTTP 404' | Should -Not -BeNullOrEmpty
            $result.HeartbeatRenewed | Should -BeFalse
            $wave = (Get-Blob 'status/status.json').waves[0]
            $wave.stale | Should -BeTrue
            @($wave.servers).Count | Should -Be 3
        }
    }

    Context 'Names and versions' {
        It 'takes a wave name that Trailboss Plan takes' {
            { Invoke-Run -DryRun -Change @{ waves = @('wave.01 a') } } | Should -Not -Throw
            { Invoke-Run -DryRun -Change @{ waves = @('../x') } } | Should -Throw '*not valid*'
        }

        It 'uses no hashing call that PowerShell 7.0 lacks' {
            Get-ChildItem -LiteralPath $script:monitor -Filter *.ps1 -Recurse | Select-String -Pattern '::HashData\(|::ToHexString\(' | Should -BeNullOrEmpty
        }
    }

    Context 'The script' {
        It 'runs a dry run from a config file, posting and writing nothing' {
            function Get-AzContext { 'signed in' }
            function ConvertFrom-Yaml { param([Parameter(ValueFromPipeline)]$Text) process { @{ storage_account = 'iicstorage01'; waves = @('wave-02') } } }
            $config = Join-Path $TestDrive 'monitor.yml'
            Set-Content -LiteralPath $config -Value 'storage_account: iicstorage01'
            # Dot sourced in a child scope, so the mocks still see the recorded answers.
            $path = Join-Path $script:monitor 'Watch-WagonmasterTrailboss.ps1'
            $output = & { . $path -ConfigPath $config -DryRun }
            $output -join ' ' | Should -Match 'Alerts sent: 0'
            $output -join ' ' | Should -Not -Match 'cannot read'
            $script:writes.Count | Should -Be 0
            $script:posts.Count | Should -Be 0
            $script:calls | Should -Not -BeNullOrEmpty
        }
    }

    Context 'A fault in a window' {
        It 'repeats a wave that cannot be read every hour while its window is open' {
            Add-Approval -Name '20300111T180000Z-approval-w' -Data @{ kind = 'approval'; gate = 'G2'; window = @{ start = '2030-01-11T19:00:00Z'; end = '2030-01-12T04:00:00Z' } }
            $script:failProject = 'iic-migrate'
            (Invoke-Run).Due -match 'cannot read it' | Should -Not -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T20:30:00Z').Due -match 'cannot read it' | Should -BeNullOrEmpty
            (Invoke-Run -At '2030-01-11T21:01:00Z').Due -match 'cannot read it' | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Daily Manifest export' {
        BeforeEach {
            $script:manifest = Join-Path $TestDrive 'Export.ps1'
            Set-Content -LiteralPath $script:manifest -Value '# made up'
            $script:with = @{ manifest_script = $script:manifest; work_path = (Join-Path $TestDrive 'work') }
            $script:exportCode = 0
            $script:datasetStatus = 'OK'
            Mock Start-HCSManifestProcess {
                $script:arguments = $Argument
                $folder = $Argument[[array]::IndexOf($Argument, '-OutputPath') + 1]
                $null = New-Item -ItemType Directory -Path (Join-Path $folder 'run') -Force
                Set-Content -LiteralPath (Join-Path $folder 'run/_Summary.csv') -Value @('Dataset,Status', ('Migration_Jobs,' + $script:datasetStatus), 'Discovery_Machines,Skipped')
                $script:exportCode
            }
        }

        It 'runs once a day for the Migration area and stores the folder in status' {
            $null = Invoke-Run -Change $script:with
            $null = Invoke-Run -At '2030-01-11T21:00:00Z' -Change $script:with
            Should -Invoke Start-HCSManifestProcess -Times 1 -Exactly
            $script:arguments -join ' ' | Should -Match '-Include Migration '
            $script:arguments | Should -Not -Contain '-IncludeDependencies'
            $script:writes | Should -Contain 'status/export/2030-01-11/iic-migrate/run/_Summary.csv'
            $null = Invoke-Run -At '2030-01-12T00:10:00Z' -Change $script:with
            Should -Invoke Start-HCSManifestProcess -Times 2 -Exactly
        }

        It 'does not count an export with a refused dataset, although Manifest ended well' {
            $script:datasetStatus = 'AccessDenied'
            $null = Invoke-Run -Change $script:with
            $script:writes | Should -Contain 'status/export/2030-01-11/iic-migrate/run/_Summary.csv'
            $status = Get-Blob 'status/status.json'
            $status.exportFailed | Should -BeTrue
            $status.lastExport | Should -BeNullOrEmpty
        }

        It 'exports a project that could not be read earlier in the day' {
            Set-Blob -Container 'plan' -Name 'wave-03/plan.json' -Value $script:planText.Replace('"iic-migrate"', '"iic-migrate-two"')
            $with = $script:with + @{ waves = @('wave-02', 'wave-03') }
            $script:failProject = 'iic-migrate-two'
            $null = Invoke-Run -Change $with
            (Get-Blob 'status/status.json').lastExport | Should -BeNullOrEmpty
            $script:failProject = $null
            $null = Invoke-Run -At '2030-01-11T21:05:00Z' -Change $with
            Should -Invoke Start-HCSManifestProcess -Times 2 -Exactly
            $script:arguments | Should -Contain 'iic-migrate-two'
            (Get-Blob 'status/status.json').lastExport | Should -Not -BeNullOrEmpty
        }

        It 'says when an export failed, and tries again after an hour' {
            $script:exportCode = 1
            $null = Invoke-Run -Change $script:with
            $result = Invoke-Run -At '2030-01-11T20:05:00Z' -Change $script:with
            $result.Due -match 'export failed' | Should -Not -BeNullOrEmpty
            Should -Invoke Start-HCSManifestProcess -Times 1 -Exactly
            $null = Invoke-Run -At '2030-01-11T21:05:00Z' -Change $script:with
            Should -Invoke Start-HCSManifestProcess -Times 2 -Exactly
        }
    }
}

Describe 'Trailboss Monitor web call' {
    BeforeAll {
        . (Join-Path $PSScriptRoot '../../src/trailboss/monitor/functions/Get-HCSBlob.ps1')
    }

    It 'refuses an Azure management address, so management is only reached with GET' {
        Mock Invoke-WebRequest { throw 'must not be called' }
        { Invoke-HCSWeb -Method POST -Uri 'https://management.azure.com/subscriptions' } | Should -Throw '*Invoke-HCSArmGet*'
        Should -Invoke Invoke-WebRequest -Times 0
    }
}
