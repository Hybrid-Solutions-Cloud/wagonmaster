<#
    A stand-in for one Windows file server, for the tests of the path script. Nothing real is read
    or changed. It runs under Windows PowerShell 5.1 and PowerShell 7. Fictional data only.
#>

function New-FakeServer {
    $state = @{
        ResourceId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-iic-app/providers/Microsoft.Compute/virtualMachines/iic-file-001'
        Services = @{
            Reports = @{ PathName = '"E:\Apps\reports.exe" -data E:\Data -log E:\Data\log'; StartType = 'Manual'; State = 'Stopped' }
            Index = @{ PathName = 'C:\Tools\index.exe -root F:\Share'; StartType = 'Manual'; State = 'Stopped' }
            Spooler = @{ PathName = 'C:\Windows\System32\spoolsv.exe'; StartType = 'Automatic'; State = 'Running' }
        }
        Tasks = @{
            Nightly = @{ Enabled = $false; Execute = 'C:\Tools\sync.cmd'; Arguments = 'E:\Data'; WorkingDirectory = 'E:\Data' }
            Archive = @{ Enabled = $false; Execute = 'F:\Share\archive.cmd'; Arguments = ''; WorkingDirectory = '' }
        }
        Shares = @{ Data = 'E:\Data'; Tools = 'C:\Tools' }
        Links = @{}
        Closed = New-Object System.Collections.Generic.List[string]
        Calls = New-Object System.Collections.Generic.List[string]
    }
    return $state
}

function New-FakeComputer {
    param([hashtable] $State)
    # A closure does not see the functions of the script under test, so this one is handed to it.
    $newText = ${function:ConvertTo-HCSNewText}
    @{
        GetResourceId = { $State.ResourceId }.GetNewClosure()
        GetServices = {
            foreach ($name in @($State.Services.Keys | Sort-Object)) {
                $s = $State.Services[$name]
                [pscustomobject]@{ Name = $name; PathName = $s.PathName; StartType = $s.StartType; State = $s.State }
            }
        }.GetNewClosure()
        SetServicePath = { param($Name, $Path) $State.Calls.Add("path $Name"); $State.Services[$Name].PathName = $Path }.GetNewClosure()
        SetServiceStartType = { param($Name, $Type) $State.Calls.Add("startType $Name"); $State.Services[$Name].StartType = $Type }.GetNewClosure()
        StartService = { param($Name) $State.Calls.Add("start $Name"); $State.Services[$Name].State = 'Running' }.GetNewClosure()
        GetTasks = {
            foreach ($name in @($State.Tasks.Keys | Sort-Object)) {
                $t = $State.Tasks[$name]
                [pscustomobject]@{
                    Path = '\'; Name = $name; Enabled = $t.Enabled
                    Actions = @([pscustomobject]@{ Execute = $t.Execute; Arguments = $t.Arguments; WorkingDirectory = $t.WorkingDirectory })
                }
            }
        }.GetNewClosure()
        SetTaskPath = {
            param($Task, $Paths)
            $State.Calls.Add("taskPath $($Task.Name)")
            $t = $State.Tasks[$Task.Name]
            foreach ($name in 'Execute', 'Arguments', 'WorkingDirectory') { $t[$name] = & $newText $t[$name] $Paths }
        }.GetNewClosure()
        EnableTask = { param($Task) $State.Calls.Add("enable $($Task.Name)"); $State.Tasks[$Task.Name].Enabled = $true }.GetNewClosure()
        GetShares = { foreach ($name in @($State.Shares.Keys)) { [pscustomobject]@{ Name = $name; Path = $State.Shares[$name]; Description = 'fictional' } } }.GetNewClosure()
        GetShareAccess = { param($Name) 'IIC\file-users: Allow Change' }
        RemoveShare = { param($Name) $State.Calls.Add("removeShare $Name"); $State.Shares.Remove($Name) }.GetNewClosure()
        GetLink = {
            param($Path)
            if (-not $State.Links.ContainsKey($Path)) { return [pscustomobject]@{ Exists = $false; IsLink = $false; Target = $null } }
            [pscustomobject]@{ Exists = $true; IsLink = [bool]$State.Links[$Path]; Target = $State.Links[$Path] }
        }.GetNewClosure()
        NewLink = { param($Path, $Target) $State.Calls.Add("link $Path"); $State.Links[$Path] = $Target }.GetNewClosure()
        OpenPath = { param($Path) if ($State.Closed -contains $Path) { throw 'not there' } }.GetNewClosure()
    }
}

function New-FakePathInput {
    # Data goes to a volume by its own path. Share goes to a DFS path.
    return @{
        schema = 1
        vmResourceId = '/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-iic-app/providers/Microsoft.Compute/virtualMachines/iic-file-001'
        oldDrives = @('D:', 'E:', 'F:')
        paths = @(
            @{ old = 'E:\Data'; new = '\\vol-iic.iic.example\share-iic-2'; volume = '\\vol-iic.iic.example\share-iic-2' }
            @{ old = 'E:\Apps'; new = '\\vol-iic.iic.example\apps'; volume = '\\vol-iic.iic.example\apps' }
            @{ old = 'F:\Share'; new = '\\iic.example\dfs\share'; volume = '\\vol-iic.iic.example\share-iic-3' }
        )
        services = @(
            @{ name = 'Reports'; startType = 'Automatic'; start = $true }
            @{ name = 'Index'; startType = 'AutomaticDelayedStart'; start = $true }
        )
        tasks = @(@{ path = '\'; name = 'Nightly' }, @{ path = '\'; name = 'Archive' })
        removeShares = @('Data')
        checkShares = @('Tools')
        links = @(@{ path = 'C:\Legacy\data'; target = '\\vol-iic.iic.example\share-iic-2' })
    }
}
