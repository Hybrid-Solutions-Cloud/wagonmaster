#Requires -Version 7.0
<# New-WagonmasterApproval.ps1, on stand-ins, with only the rights of the Approvers group. #>

BeforeAll {
    . (Join-Path $PSScriptRoot 'Fakes.ps1')
    $root = Join-Path $PSScriptRoot '../..'
    . (Join-Path $root 'src/trailboss/run/functions/New-HCSBlobStore.ps1')
    . (Join-Path $PSScriptRoot 'FakeBlobService.ps1')
    $script:script = Join-Path $root 'src/trailboss/run/New-WagonmasterApproval.ps1'

    $script:fake = @{}
    function Get-AzContext { $fake.context }
    function Get-AzAccessToken { param($ResourceUrl) $fake.asked = $ResourceUrl; [pscustomobject]@{ Token = 'approvers' } }
    Mock Invoke-WebRequest { Invoke-FakeBlobHttp $fake.service $Method "$Uri" $Headers $Body }

    function Set-SignedIn { param($Name, $Type = 'User') $fake.context = [pscustomobject]@{ Account = [pscustomobject]@{ Id = $Name; Type = $Type } } }
    function Write-Approval { param([hashtable] $With) & $script:script -StorageAccount 'stexample001' @With }
    function Get-Written {
        $keys = @($script:service.Blobs.Keys | Where-Object { $_ -like 'approvals/*' })
        foreach ($key in $keys) { ConvertFrom-HCSJsonByte -Byte $script:service.Blobs[$key].Bytes }
    }
}

Describe 'New-WagonmasterApproval' {
    BeforeEach {
        $script:service = New-FakeBlobService
        $fake.service = $script:service
        $script:bytes = [System.IO.File]::ReadAllBytes($script:goodPlan)
        $script:plan = ConvertFrom-HCSJsonByte -Byte $script:bytes
        $owner = New-FakeBlobStore $script:service 'owner'
        [void](& $owner.PutNew 'plan' 'wave-02/plan.json' $script:bytes)
        $script:server = @($script:plan['servers'] | Where-Object { $_['type'] -eq 'ordinary' })[0]['name']
        Set-SignedIn 'engineer.one@iic.example'
    }

    It 'writes a G1 that the controller counts' {
        $result = Write-Approval @{ Kind = 'approval'; Gate = 'G1'; Wave = 'wave-02'; Server = $server }
        $result.Written | Should -BeTrue
        $result.Path | Should -BeLike 'approvals/wave-02/*-approval-*.json'
        $file = Get-Written
        $file['by'] | Should -Be 'engineer.one@iic.example'
        $file['planHash'] | Should -Be (Get-HCSByteHash -Byte $bytes)
        Test-HCSApprovalContent -Data $file -Plan $plan -PlanHash (Get-HCSByteHash -Byte $bytes) | Should -BeNullOrEmpty
        $fake.asked | Should -Be 'https://storage.azure.com/'
        $service.Refused | Should -BeNullOrEmpty
    }

    It 'takes the writer from the sign-in: there is no way to name another' {
        (Get-Command $script:script).Parameters.Keys | Should -Not -Contain 'By'
    }

    It 'refuses a sign-in that is not a person' {
        foreach ($type in 'ServicePrincipal', 'ManagedService') {
            Set-SignedIn 'engineer.one@iic.example' $type
            { Write-Approval @{ Kind = 'approval'; Gate = 'G1'; Wave = 'wave-02'; Server = $server } } | Should -Throw '*sign in as yourself*'
        }
        $fake.context = $null
        { Write-Approval @{ Kind = 'stop'; Reason = 'x' } } | Should -Throw 'Sign in to Azure*'
        Get-Written | Should -BeNullOrEmpty
    }

    It 'writes nothing that the plan does not let this person give' {
        Set-SignedIn 'someone.else@iic.example'
        { Write-Approval @{ Kind = 'approval'; Gate = 'G1'; Wave = 'wave-02'; Server = $server } } | Should -Throw '*may not give G1*'
        Get-Written | Should -BeNullOrEmpty
    }

    It 'refuses a server that is not in the plan' {
        { Write-Approval @{ Kind = 'approval'; Gate = 'G1'; Wave = 'wave-02'; Server = 'nope' } } | Should -Throw "*no server 'nope'*"
    }

    It 'writes a G2 with its window, ending with it' {
        $start = [datetime]::UtcNow.AddHours(1).ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        $end = [datetime]::UtcNow.AddHours(5).ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        $result = Write-Approval @{ Kind = 'approval'; Gate = 'G2'; Wave = 'wave-02'; Server = $server; WindowStart = $start; WindowEnd = $end }
        $result.Content.expires | Should -Be $result.Content.window.end
        { Write-Approval @{ Kind = 'approval'; Gate = 'G2'; Wave = 'wave-02'; Server = $server; WindowStart = '2030-01-11 22:00'; WindowEnd = $end } } | Should -Throw '*with a zone*'
    }

    It 'gives G3 and G4 only inside a window the server has entered' {
        Set-SignedIn 'owner.one@iic.example'
        { Write-Approval @{ Kind = 'approval'; Gate = 'G3'; Wave = 'wave-02'; Server = $server } } | Should -Throw '*has not entered a cutover window*'
        $end = [datetime]::UtcNow.AddHours(3).ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        $owner = New-FakeBlobStore $service 'owner'
        $line = [System.Text.Encoding]::UTF8.GetBytes("{`"event`":`"entered`",`"window`":{`"start`":`"2030-01-01T00:00:00Z`",`"end`":`"$end`"}}`n")
        [void](& $owner.Append 'journal' "wave-02/$server.jsonl" $line 0)
        (Write-Approval @{ Kind = 'approval'; Gate = 'G3'; Wave = 'wave-02'; Server = $server }).Content.expires | Should -Be $end
        $service.Refused | Should -BeNullOrEmpty
    }

    It 'writes a confirmation only for a step and item the controller reads' {
        (Write-Approval @{ Kind = 'confirmation'; Wave = 'wave-02'; Server = $server; Step = 'O9'; Item = 'bootPicture' }).Written | Should -BeTrue
        { Write-Approval @{ Kind = 'confirmation'; Wave = 'wave-02'; Server = $server; Step = 'O9'; Item = 'bootPhoto' } } | Should -Throw '*would be ignored*'
    }

    It 'needs the figures of a copy pass' {
        $file = @($plan['servers'] | Where-Object { $_['type'] -eq 'fileServer' })[0]['name']
        $with = @{ Kind = 'confirmation'; Wave = 'wave-02'; Server = $file; Step = 'F3'; Item = 'passDone'; PassStart = '2030-01-11T10:00:00Z'; PassEnd = '2030-01-11T11:00:00Z' }
        { Write-Approval $with } | Should -Throw '*needs -FilesCopied and -Errors*'
        (Write-Approval ($with + @{ FilesCopied = 10; Errors = 0 })).Content.filesCopied | Should -Be 10
    }

    It 'stops without reading anything, and resumes only for a delivery approver with stop' {
        Set-SignedIn 'anyone@iic.example'
        $result = Write-Approval @{ Kind = 'stop'; Reason = 'Freeze' }
        $result.Path | Should -BeLike 'approvals/_switch/*-stop-*.json'
        { Write-Approval @{ Kind = 'resume'; Wave = 'wave-02'; Reason = 'Done' } } | Should -Throw '*may not write resume*'
        Set-SignedIn 'engineer.one@iic.example'
        (Write-Approval @{ Kind = 'resume'; Wave = 'wave-02'; Reason = 'Done' }).Path | Should -BeLike 'approvals/_switch/*-resume-*.json'
    }

    It 'writes nothing with -DryRun' {
        (Write-Approval @{ Kind = 'approval'; Gate = 'G1'; Wave = 'wave-02'; Server = $server; DryRun = $true }).Written | Should -BeFalse
        Get-Written | Should -BeNullOrEmpty
    }

    It 'never overwrites: each file has its own name' {
        1..2 | ForEach-Object { [void](Write-Approval @{ Kind = 'stop'; Reason = 'x' }) }
        @(Get-Written).Count | Should -Be 2
    }
}

Describe 'what Trailboss Monitor reads of what Run writes' {
    BeforeAll {
        foreach ($name in 'Get-HCSValue', 'Read-HCSRecord') { . (Join-Path $PSScriptRoot "../../src/trailboss/monitor/functions/$name.ps1") }
    }

    It 'reads a copy pass that the approval script wrote' {
        $script:service = New-FakeBlobService
        $fake.service = $script:service
        $bytes = [System.IO.File]::ReadAllBytes($script:goodPlan)
        $plan = ConvertFrom-HCSJsonByte -Byte $bytes
        [void](& (New-FakeBlobStore $script:service 'owner').PutNew 'plan' 'wave-02/plan.json' $bytes)
        $file = @($plan['servers'] | Where-Object { $_['type'] -eq 'fileServer' })[0]['name']
        Set-SignedIn 'engineer.one@iic.example'
        [void](Write-Approval @{ Kind = 'confirmation'; Wave = 'wave-02'; Server = $file; Step = 'F3'; Item = 'passDone'; PassStart = '2030-01-11T10:00:00Z'; PassEnd = '2030-01-11T11:30:00Z'; FilesCopied = 10; Errors = 2 })
        $written = @(Get-Written)[0]
        $pass = Get-HCSLastPass -Approval @([pscustomobject]@{ Name = 'a'; Data = (ConvertTo-Json $written -Depth 5 | ConvertFrom-Json) }) -Server $file
        $pass.Minutes | Should -Be 90
        $pass.Errors | Should -Be 2
    }

    It 'reads the journal of the engine: where a server is, and an open request to an operator' {
        $db = New-FakeWorld
        $file = @($db.Plan['servers'] | Where-Object { $_['type'] -eq 'fileServer' })[0]['name']
        [void](Step-FakeServer $db $file -Until 'O3')
        $text = [System.Text.Encoding]::UTF8.GetString($db.Blobs["journal/wave-02/$file.jsonl"].Bytes)
        $read = Read-HCSJournal -Text $text
        $read.Status | Should -Not -Be 'stopped'
        $read.Unreadable | Should -Be 0
        @($read.OperatorRequest).Action | Should -Be 'A5'

        # Once the first copy is confirmed and the server is past F2d, the request is closed.
        [void](Step-FakeServer $db $file -Until 'F3')
        $text = [System.Text.Encoding]::UTF8.GetString($db.Blobs["journal/wave-02/$file.jsonl"].Bytes)
        @((Read-HCSJournal -Text $text).OperatorRequest) | Should -BeNullOrEmpty
    }
}
