#Requires -Version 7.0
<# Task 7 of the plan: the storage layout and the store, on stand-ins. #>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    $root = Join-Path $PSScriptRoot '../..'
    . (Join-Path $root 'src/trailboss/run/functions/New-HCSBlobStore.ps1')
    . (Join-Path $PSScriptRoot 'FakeBlobService.ps1')
    $script:bicep = Get-Content -Raw (Join-Path $root 'src/trailboss/run/storage/storage.bicep')
    function Get-Bytes { param([string] $Text) , [System.Text.Encoding]::UTF8.GetBytes($Text) }
}

Describe 'the controller cannot write an approval' {
    It 'has one assignment on approvals, and it only reads' {
        $own = @($script:fakeRights.assignments | Where-Object { $_.identity -eq 'controller' -and $_.container -eq 'approvals' })
        $own.Count | Should -Be 1
        $script:fakeRights.roles[$own[0].role].dataActions | Should -Be @('Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read')
    }

    It 'can change blobs only in control, and add only to journal and evidence' {
        foreach ($container in $script:fakeRights.containers.Keys) {
            Test-FakeRight 'controller' $container 'write' | Should -Be ($container -eq 'control')
            Test-FakeRight 'controller' $container 'add/action' | Should -Be ($container -in 'control', 'journal', 'evidence')
        }
    }

    It 'is refused when it tries, in every way the store has' {
        $service = New-FakeBlobService
        $store = New-FakeBlobStore $service 'controller'
        { & $store.PutNew 'approvals' 'wave-02/a.json' (Get-Bytes '{}') } | Should -Throw '*403*'
        { & $store.Put 'approvals' 'wave-02/a.json' (Get-Bytes '{}') } | Should -Throw '*403*'
        { & $store.Append 'approvals' 'wave-02/a.json' (Get-Bytes '{}') 0 } | Should -Throw '*403*'
        { & $store.AcquireLease 'approvals' 'wave-02/a.json' } | Should -Throw '*403*'
        $service.Blobs.Count | Should -Be 0
    }

    It 'gives no identity a right on the account, and none may delete an approval' {
        $script:fakeRights.assignments.container | Should -BeIn @($script:fakeRights.containers.Keys)
        foreach ($identity in @($script:fakeRights.assignments.identity | Sort-Object -Unique)) {
            Test-FakeRight $identity 'approvals' 'delete' | Should -BeFalse
            Test-FakeRight $identity 'approvals' 'write' | Should -BeFalse
        }
        @($script:fakeRights.assignments | Where-Object { $_.container -eq 'approvals' -and $script:fakeRights.roles[$_.role].dataActions -match 'add/action' }).identity |
            Should -Be 'approvers'
    }
}

Describe 'the storage account as written' {
    It 'has shared keys and public access off' {
        $script:bicep | Should -Match 'allowSharedKeyAccess: false'
        $script:bicep | Should -Match 'allowBlobPublicAccess: false'
        $script:bicep | Should -Match "publicNetworkAccess: 'Disabled'"
        $script:bicep | Should -Match "minimumTlsVersion: 'TLS1_2'"
    }

    It 'retains approvals, journal and evidence, with appends only on the journal' {
        $c = $script:fakeRights.containers
        @($c.Keys | Where-Object { $c[$_].retention } | Sort-Object) | Should -Be @('approvals', 'evidence', 'journal')
        @($c.Keys | Where-Object { $c[$_].appends }) | Should -Be 'journal'
        $c.Keys.Count | Should -Be 6
    }

    It 'assigns roles on containers only and never names a role that can manage access' {
        $script:bicep | Should -Match 'scope: scopes\[i\]'
        ([regex]::Matches($script:bicep, 'roleAssignments@')).Count | Should -Be 1
        $all = @($script:fakeRights.roles.Values.dataActions) -join ' '
        $all | Should -Not -Match '\*|Microsoft\.Authorization|manageOwnership|modifyPermissions'
    }
}

Describe 'the store over the Blob service' {
    BeforeEach {
        $script:service = New-FakeBlobService
        $script:store = New-FakeBlobStore $script:service 'owner'
    }

    It 'creates once and reads back the same bytes' {
        & $store.PutNew 'plan' 'wave-02/plan.json' (Get-Bytes 'one') | Should -BeTrue
        & $store.PutNew 'plan' 'wave-02/plan.json' (Get-Bytes 'two') | Should -BeFalse
        $blob = & $store.Get 'plan' 'wave-02/plan.json'
        [System.Text.Encoding]::UTF8.GetString($blob.Bytes) | Should -Be 'one'
        $blob.Length | Should -Be 3
        & $store.ETag 'plan' 'wave-02/plan.json' | Should -Be $blob.ETag
    }

    It 'answers nothing for a blob that is not there' {
        & $store.Get 'plan' 'none.json' | Should -BeNullOrEmpty
    }

    It 'lists every page' {
        foreach ($i in 1..5) { [void](& $store.PutNew 'approvals' "wave-02/$i.json" (Get-Bytes '{}')) }
        [void](& $store.PutNew 'approvals' 'wave-03/6.json' (Get-Bytes '{}'))
        $files = @(& $store.List 'approvals' 'wave-02/')
        $files.Name | Should -Be @(1..5 | ForEach-Object { "wave-02/$_.json" })
        $files[0].Created | Should -BeOfType [System.DateTimeOffset]
    }

    It 'appends only at the position given' {
        & $store.Append 'journal' 'w/s.jsonl' (Get-Bytes 'a') 0 | Should -BeTrue
        & $store.Append 'journal' 'w/s.jsonl' (Get-Bytes 'b') 0 | Should -BeFalse
        & $store.Append 'journal' 'w/s.jsonl' (Get-Bytes 'b') 1 | Should -BeTrue
        [System.Text.Encoding]::UTF8.GetString((& $store.Get 'journal' 'w/s.jsonl').Bytes) | Should -Be 'ab'
    }

    It 'makes the lock blob and gives one lease at a time' {
        $id = & $store.AcquireLease 'control' 'w/s.lock'
        $id | Should -Not -BeNullOrEmpty
        & $store.AcquireLease 'control' 'w/s.lock' | Should -BeNullOrEmpty
        & $store.RenewLease 'control' 'w/s.lock' $id | Should -BeTrue
        & $store.ReleaseLease 'control' 'w/s.lock' $id
        & $store.AcquireLease 'control' 'w/s.lock' | Should -Not -BeNullOrEmpty
    }

    It 'takes a SecureString token and sends no key or signature' {
        $seen = @{}
        $notFound = New-FakeAnswer 404
        $store = New-HCSBlobStore -AccountName 'stexample001' -GetToken { ConvertTo-SecureString 'abc' -AsPlainText -Force } -Send {
            param($Method, $Uri, $Headers) $seen.Uri = $Uri; $seen.Headers = $Headers; $notFound
        }.GetNewClosure()
        [void](& $store.Get 'plan' 'a b/plan.json')
        $seen.Headers.Authorization | Should -Be 'Bearer abc'
        $seen.Uri | Should -Be 'https://stexample001.blob.core.windows.net/plan/a%20b/plan.json'
    }

    It 'answers false for a name that is taken, for one who may only add' {
        $controller = New-FakeBlobStore $script:service 'controller'
        & $controller.PutNew 'evidence' 'a.json' (Get-Bytes '1') | Should -BeTrue
        & $controller.PutNew 'evidence' 'a.json' (Get-Bytes '2') | Should -BeFalse
        & $controller.Append 'journal' 'a.jsonl' (Get-Bytes 'a') 0 | Should -BeTrue
        & $controller.Append 'journal' 'a.jsonl' (Get-Bytes 'b') 0 | Should -BeFalse
        [System.Text.Encoding]::UTF8.GetString((& $controller.Get 'journal' 'a.jsonl').Bytes) | Should -Be 'a'
    }

    It 'says the status, not the token, when storage refuses' {
        $store = New-FakeBlobStore $script:service 'nobody'
        { & $store.Get 'plan' 'x' } | Should -Throw 'Storage answered 403 to reading plan/x.'
    }
}

Describe 'the engine with only the rights of the controller' {
    It 'runs a server through the store, with nothing refused' {
        $service = New-FakeBlobService
        $owner = New-FakeBlobStore $service 'owner'
        $db = New-FakeWorld
        # Fake plan, plan review and confirmations, copied into the service as their writers left them.
        $db.Now = [System.DateTimeOffset]'2030-01-11T10:00:00Z'
        $copy = {
            foreach ($key in @($db.Blobs.Keys)) {
                $container, $name = $key -split '/', 2
                $service.Now = $db.Blobs[$key].Created
                [void](& $owner.PutNew $container $name $db.Blobs[$key].Bytes)
            }
            $db.Blobs.Clear()
        }
        $server = @($db.Plan['servers'] | Where-Object { $_['type'] -eq 'ordinary' })[0]['name']
        [void](Add-FakeConfirmation $db $server 'O1' 'prepared')
        [void](Add-FakeConfirmation $db $server 'O1' 'addressApproved')
        [void](Add-FakeGate $db $server 'G1')
        & $copy
        $controller = New-FakeBlobStore $service 'controller'
        $clock = { $db.Now }.GetNewClosure()
        $result = $null
        foreach ($i in 1..6) {
            $db.Now = $db.Now.AddMinutes(1)
            [void](& $owner.Put 'status' 'heartbeat.json' (Get-Bytes "{`"at`":`"$(Format-HCSTime $db.Now)`"}"))
            $run = Invoke-HCSRun -Store $controller -Module $db.Module -Wave 'wave-02' -Mode control -Only @{ Wave = 'wave-02'; Server = $server; Step = '*' } -Clock $clock
            $result = Get-FakeServer $run $server
        }
        $service.Refused | Should -BeNullOrEmpty
        $result.step | Should -Not -Be 'O1'
        @($service.Blobs.Keys | Where-Object { $_ -like "journal/wave-02/$server.jsonl" }).Count | Should -Be 1
        @($service.Blobs.Keys | Where-Object { $_ -like 'evidence/*' }) | Should -Not -BeNullOrEmpty
    }
}
