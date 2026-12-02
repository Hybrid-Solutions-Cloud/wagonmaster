#Requires -Version 7.0

<#PSScriptInfo

.VERSION 1.4.0

.GUID 56c8cbb6-d239-4a46-b644-8463577a85a1

.AUTHOR Kristopher Turner

.COMPANYNAME Hybrid Solutions Cloud

.COPYRIGHT (c) 2026 Hybrid Solutions Cloud. MIT License.

.TAGS Azure AzureMigrate AzureCatalyst Migration Export Inventory Assessment Wagonmaster

.LICENSEURI https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/LICENSE

.PROJECTURI https://github.com/Hybrid-Solutions-Cloud/wagonmaster

.EXTERNALMODULEDEPENDENCIES

.REQUIREDSCRIPTS

.EXTERNALSCRIPTDEPENDENCIES

.RELEASENOTES
1.4.0: optional dependency export (-IncludeDependencies), and publishing as a PowerShell Gallery script.

#>

<#
.SYNOPSIS
    Exports all available data from an Azure Catalyst project to CSV and JSON.

.DESCRIPTION
    Azure Catalyst was called Azure Migrate until November 2026. The rename did not change
    the APIs: projects are still Microsoft.Migrate resources and the portal may still show
    the old name.

    Pulls discovery, assessment, business case, and migration data from an Azure Catalyst
    project through the Azure Resource Manager REST APIs and Azure Resource Graph. Every
    dataset is written twice: a flattened CSV (one row per record, ready for Excel or
    Power BI) and a JSON file that keeps the full nested structure.

    Each setting is resolved in this order:
        1. Parameter passed on the command line
        2. Config file (YAML, snake_case keys). Default: .\config\wagonmaster-manifest.yml
        3. Environment variable
        4. Interactive prompt (only when a person is at the keyboard)
    If a required value is still missing and prompting is not possible, the script stops
    with an error that names the parameter, config key, and environment variable to set.

    Supported sign-in methods:
        Interactive       Browser or device code sign-in. Reuses an existing Az session.
        ManagedIdentity   System-assigned, or user-assigned via -ManagedIdentityClientId.
        ServicePrincipal  Client secret or certificate thumbprint.
    Prompts only appear when a person is at the keyboard. Pipelines (Azure DevOps,
    GitHub Actions), Azure Automation, scheduled tasks, pwsh -NonInteractive, and
    -NonInteractive runs never prompt; a missing value stops the run with a clear error
    instead of hanging.

    What is collected (best effort; anything the project does not use is skipped):
        Project      Migrate project, solutions (tools registered to the project),
                     and Microsoft's waves, tasks, migration entities and entity groups
        Discovery    VMware, Hyper-V, physical/other-cloud and import sites, vCenters,
                     Hyper-V hosts and clusters, discovered machines, SQL Server instances,
                     databases and availability groups, IIS and Tomcat web servers and apps,
                     optional per-machine software inventory
        Assessments  Assessment projects, groups, Azure VM, AVS, SQL and web app
                     assessments, assessed machines, SQL instances and databases.
                     Also the project level assessments the current portal creates:
                     servers, AVS, SQL, web apps, AKS, Container Apps, cross workload
                     and compound web app assessments, with their summaries
        Business     Business cases and their evaluated machines and workloads,
                     and their overview, IaaS, PaaS and AVS cost summaries
        Migration    Replication and migration items in linked Recovery Services vaults
        Graph        Every Azure Catalyst record in the MigrateResources Resource Graph table

    Optional: agentless dependency data. Add -IncludeDependencies to start Microsoft's
    dependency map export and save the file it produces, unchanged, under dependencies/.
    This uses Microsoft's preview dependency map API and has not yet been run against a
    real project. Without the switch, export dependency data from the portal (Manage
    Dependencies > Export dependencies).

    The script never changes anything in Azure, and each run writes to a new timestamped
    folder, so it is safe to run as often as needed. Every call is a GET except one: the
    optional dependency export starts with a POST that reads data and changes nothing.

.PARAMETER ConfigPath
    Path to a YAML config file. If omitted, .\config\wagonmaster-manifest.yml next to the script
    is used when it exists. If a path is given but the file is missing, it is created from
    the bundled example and the script stops so the values can be filled in.

.PARAMETER AuthMethod
    Interactive, ManagedIdentity, or ServicePrincipal.
    Config: auth_method. Env: WAGONMASTER_AUTH_METHOD.

.PARAMETER TenantId
    Entra ID tenant. Required for ServicePrincipal, optional otherwise.
    Config: tenant_id. Env: AZURE_TENANT_ID.

.PARAMETER SubscriptionId
    Subscription that holds the Azure Catalyst project. Interactive runs show a picker.
    Config: subscription_id. Env: AZURE_SUBSCRIPTION_ID.

.PARAMETER ResourceGroupName
    Resource group of the Azure Catalyst project. Interactive runs show a picker.
    Config: resource_group_name. Env: WAGONMASTER_RESOURCE_GROUP.

.PARAMETER ProjectName
    Azure Catalyst project name. Interactive runs show a picker.
    Config: project_name. Env: WAGONMASTER_PROJECT_NAME.

.PARAMETER OutputPath
    Folder for the export. A timestamped subfolder is created per run. Default: .\WagonmasterManifest
    Config: output_path. Env: WAGONMASTER_OUTPUT_PATH.

.PARAMETER ClientId
    Application (client) ID of the service principal.
    Config: client_id. Env: AZURE_CLIENT_ID.

.PARAMETER ClientSecret
    Service principal secret as a SecureString. Never put this in the config file.
    Env: AZURE_CLIENT_SECRET.

.PARAMETER CertificateThumbprint
    Thumbprint of a service principal certificate in the local certificate store.
    Used instead of a secret when set. Config: certificate_thumbprint.
    Env: AZURE_CLIENT_CERTIFICATE_THUMBPRINT.

.PARAMETER ManagedIdentityClientId
    Client ID of a user-assigned managed identity. Leave empty for system-assigned.
    Config: managed_identity_client_id. Env: WAGONMASTER_MI_CLIENT_ID.

.PARAMETER Include
    Export only these areas: Discovery, Software, Assessments, BusinessCase, Waves,
    Migration, Dependencies, ResourceGraph. Default: every area except Software and
    Dependencies. Software brings Discovery with it. Config: include_areas. Env: WAGONMASTER_INCLUDE_AREAS (comma separated).

.PARAMETER Exclude
    Export every default area except these. An area cannot be in both -Include and -Exclude.
    Config: exclude_areas. Env: WAGONMASTER_EXCLUDE_AREAS (comma separated).

.PARAMETER UseDeviceCode
    Interactive sign-in with a device code instead of a browser (useful over SSH or RDP).

.PARAMETER IncludeSoftwareInventory
    Also pull installed software for every discovered machine. One API call per machine,
    so this is slow on large estates. Same as adding Software to the areas.

.PARAMETER IncludeDependencies
    Also export agentless dependency data: starts Microsoft's dependency map export for
    each map linked to the project and saves the file it produces under dependencies/.
    Off by default because it sends one POST per map (an export action that changes
    nothing) and needs permission to run it. Same as adding Dependencies to the areas.

.PARAMETER SkipResourceGraph
    Do not query the Azure Resource Graph MigrateResources table. Same as -Exclude ResourceGraph.

.PARAMETER SkipMigrationStatus
    Do not query replication vaults for migration status. Same as -Exclude Migration.

.PARAMETER NonInteractive
    Never prompt. Missing values cause an error. Detected automatically in pipelines,
    Azure Automation and pwsh -NonInteractive sessions.

.PARAMETER DryRun
    Sign in, resolve the project and list the linked resources that would be exported,
    then stop without calling the data APIs or writing any files.

.PARAMETER ListProjects
    Sign in, list every Azure Catalyst project the identity can read across its subscriptions,
    then stop. Writes projects-<time>.csv to the output folder when one is set. Works with
    every sign in method, so automation can find the names to pass.

.EXAMPLE
    .\Export-WagonmasterManifest.ps1
    Fully guided: prompts for sign-in method, then pick subscription and project from a list.

.EXAMPLE
    .\Export-WagonmasterManifest.ps1 -SubscriptionId <sub-id> -ResourceGroupName rg-migrate -ProjectName SA-Migrate

.EXAMPLE
    .\Export-WagonmasterManifest.ps1 -AuthMethod ManagedIdentity -ConfigPath .\config\wagonmaster-manifest.yml

.EXAMPLE
    .\Export-WagonmasterManifest.ps1 -SubscriptionId <sub-id> -ResourceGroupName rg-migrate -ProjectName SA-Migrate -Include Discovery, Assessments
    Exports only discovery and assessments.

.EXAMPLE
    $env:AZURE_CLIENT_SECRET = '<from your secret store>'
    .\Export-WagonmasterManifest.ps1 -AuthMethod ServicePrincipal -TenantId <tenant-id> -ClientId <app-id> `
        -SubscriptionId <sub-id> -ResourceGroupName rg-migrate -ProjectName SA-Migrate -IncludeSoftwareInventory

.NOTES
    Author: Kristopher Turner
    Contact: kris@hybridsolutions.cloud
    Version: 1.4.0

    ScriptVersion    = "1.4.0"
    TaskReference    = "wagonmaster/manifest"
    DocumentationRef = "docs/manifest/usage.md"
    LastUpdated      = "2026-12-02"
    UpdatedBy        = "Kristopher Turner"
    ChangeLog        = @(
        "1.4.0 - 2026-12-02 - Optional dependency export (-IncludeDependencies) through the preview dependency map API, the only POST; Gallery script metadata"
        "1.3.1 - 2026-12-02 - Project level machine assessments: the list comes back as a bare JSON array; each assessment is now its own record and its assessed machines and summaries are exported"
        "1.3.0 - 2026-12-01 - First release checked against a real project: project level assessments, waves, choose areas, project search, live log, streaming to disk, AccessDenied status, stable API versions"
        "1.2.1 - 2026-11-12 - First CI run: script parses and static tests pass; documented suppression for the service principal secret environment variable"
        "1.2.0 - 2026-11-12 - Renamed to Wagonmaster Manifest (Export-WagonmasterManifest.ps1); config file, environment variables and output folder renamed to match"
        "1.1.0 - 2026-11-12 - Review fixes: fail when project is unreadable; prompt for service principal values; process-scoped sign-in for MI and SPN; CSV formula guard, BOM and column collision fix; input validation"
        "1.0.0 - 2026-11-12 - Initial implementation"
    )

    Required permissions: Reader on the resource group that holds the Azure Catalyst
    project (and on any linked Recovery Services vault if it lives elsewhere).
    -IncludeDependencies also needs the dependency map export action,
    Microsoft.DependencyMap/maps/exportDependencies/action, on the dependency map.

    Parameters are intentionally not marked Mandatory. Mandatory would force PowerShell's
    own prompt before the config file and environment variables are read, which breaks
    the parameter > config > environment > prompt order and unattended runs.

    Modules: Az.Accounts, Az.Resources, Az.ResourceGraph, and powershell-yaml (only when a
    config file is used). Missing modules are installed for the current user.
#>
[CmdletBinding()]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '',
    Justification = 'AZURE_CLIENT_SECRET is the standard environment variable for a service principal secret. It is converted in memory and never written to disk or logs.')]
param(
    [string]$ConfigPath = '',

    [ValidateSet('Interactive', 'ManagedIdentity', 'ServicePrincipal')]
    [string]$AuthMethod,

    [string]$TenantId = '',
    [string]$SubscriptionId = '',
    [string]$ResourceGroupName = '',
    [string]$ProjectName = '',
    [string]$OutputPath = '',
    [string]$ClientId = '',
    [securestring]$ClientSecret,
    [string]$CertificateThumbprint = '',
    [string]$ManagedIdentityClientId = '',
    [string[]]$Include = @(),
    [string[]]$Exclude = @(),

    [switch]$UseDeviceCode,
    [switch]$IncludeSoftwareInventory,
    [switch]$IncludeDependencies,
    [switch]$SkipResourceGraph,
    [switch]$SkipMigrationStatus,
    [switch]$NonInteractive,
    [switch]$DryRun,
    [switch]$ListProjects
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

# === Settings ===

# API versions per resource provider. Adjust here if Microsoft retires a version.
# Every path the script calls was checked against Microsoft Learn on 2026-11-30 at these
# versions. Newer stable versions exist for some; see docs/manifest/api-reference.md.
$ApiVersions = @{
    MigrateProject   = '2020-05-01'
    OffAzure         = '2023-06-06'
    Assessment       = '2024-01-15'
    WebAppAssessment = '2024-01-15'
    BusinessCase     = '2023-04-01-preview'
    RecoveryServices = '2024-04-01'
    DataReplication  = '2024-09-01'
    ProjectAssessment = '2024-03-03-preview'
    ContainerAppsAssessment = '2025-09-09-preview'
    MigrateProjectWaves = '2026-06-01-preview'
    DependencyMap = '2025-07-01-preview'
}

# Project level assessments: the model the current portal creates. They sit directly under
# the assessment project, not under a group, so the group based calls never return them.
# Each entry is one list call, then one list call per child for every assessment found.
# Paths are from the ListByParent operations in Microsoft's REST API specs.
$ProjectAssessmentTypes = @(
    @{ Dataset = 'AssessmentV2_Machine'; Path = 'assessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ AssessedMachines = 'assessedMachines'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_AVS'; Path = 'avsAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ AssessedMachines = 'avsAssessedMachines'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_SQL'; Path = 'sqlAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ AssessedMachines = 'assessedSqlMachines'; AssessedInstances = 'assessedSqlInstances'; AssessedDatabases = 'assessedSqlDatabases'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_WebApp'; Path = 'webAppAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ AssessedWebApps = 'assessedWebApps'; ServicePlans = 'webAppServicePlans'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_AKS'; Path = 'aksAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ AssessedWebApps = 'assessedWebApps'; Clusters = 'clusters'; CostDetails = 'costDetails'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_ContainerApps'; Path = 'containerAppsAssessments'; Version = 'ContainerAppsAssessment'
       Children = [ordered]@{ AssessedWebApps = 'assessedWebApps'; ManagedEnvironments = 'managedEnvironments'; CostDetails = 'costDetails'; Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_Heterogeneous'; Path = 'heterogeneousAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ Summaries = 'summaries' } }
    @{ Dataset = 'AssessmentV2_WebAppCompound'; Path = 'webAppCompoundAssessments'; Version = 'ProjectAssessment'
       Children = [ordered]@{ Summaries = 'summaries' } }
)

$DefaultConfigPath = Join-Path $PSScriptRoot 'config/wagonmaster-manifest.yml'
$DefaultOutputPath = Join-Path (Get-Location).Path 'WagonmasterManifest'
$ExcelCellLimit    = 32000

$script:logFile  = Join-Path ([System.IO.Path]::GetTempPath()) "hcs-Export-WagonmasterManifest-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
$script:config   = @{}
$script:canPrompt = $false
$script:datasets = [ordered]@{}
$script:manifest = [System.Collections.Generic.List[object]]::new()
# Set by Initialize-HCSRunFolder. While null (dry runs, unit tests), records stay in memory.
$script:output = $null
$script:lastPageCount = 0
# Calls Azure refused with 403, keyed by dataset and top-level resource, with the action it
# named. Later calls for the same dataset under the same resource are skipped, since one AKS
# child type can otherwise be denied once per assessment. Another site or vault is still tried.
$script:deniedScopes = [ordered]@{}

# === Functions ===

function Write-HCSLog {
    param([string]$Message, [string]$Level = 'INFO')
    $ts   = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$ts] [$Level] $Message"
    $line | Out-File -FilePath $script:logFile -Append -Encoding utf8
    switch ($Level) {
        'PASS'    { Write-Host $line -ForegroundColor Green }
        'FAIL'    { Write-Host $line -ForegroundColor Red }
        'WARN'    { Write-Host $line -ForegroundColor Yellow }
        'HEADER'  { Write-Host $line -ForegroundColor Cyan }
        'TRACE'   { Write-Debug $line }   # Detail for export.log only, such as one line per call
        'VERBOSE' { Write-Verbose $line }
        'DEBUG'   { Write-Debug $line }
        default   { Write-Host $line }
    }
}

function Install-HCSModuleIfMissing {
    param([Parameter(Mandatory)][string]$Name)
    if (-not (Get-Module -Name $Name -ListAvailable)) {
        Write-HCSLog "Installing PowerShell module '$Name' for the current user..." 'HEADER'
        try {
            Install-Module -Name $Name -Force -Scope CurrentUser -AllowClobber -Repository PSGallery
        } catch {
            Write-HCSLog "Could not install module '$Name': $($_.Exception.Message)" 'FAIL'
            throw
        }
    }
    # Az modules write a "Loaded Module" information record for themselves and each module
    # they load, which pipelines and Automation show. Import each module once, quietly.
    if (-not (Get-Module -Name $Name)) { Import-Module $Name -ErrorAction Stop 6>$null }
}

function Test-HCSInteractiveHost {
    # A person can answer prompts only in an interactive user session that was not
    # started with pwsh -NonInteractive (pipelines, Automation, scheduled tasks).
    if (-not [Environment]::UserInteractive) { return $false }
    $startedNonInteractive = [Environment]::GetCommandLineArgs() | Where-Object { $_ -match '^-noni' }
    if ($startedNonInteractive) { return $false }
    if ($env:TF_BUILD -or $env:GITHUB_ACTIONS -or $env:AUTOMATION_ASSET_ACCOUNTID) { return $false }
    return $true
}

function Import-HCSConfig {
    param([string]$Path, [bool]$WasRequested)
    if (-not (Test-Path -Path $Path)) {
        if (-not $WasRequested) { return @{} }
        $examplePath = $Path -replace '\.ya?ml$', '.example.yml'
        $bundledExample = Join-Path $PSScriptRoot 'config/wagonmaster-manifest.example.yml'
        $source = if (Test-Path $examplePath) { $examplePath } elseif (Test-Path $bundledExample) { $bundledExample } else { $null }
        if ($source) {
            $parent = Split-Path -Path $Path -Parent
            if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            Copy-Item -Path $source -Destination $Path
            Write-HCSLog "Created '$Path' from the example. Fill in your values and run again." 'WARN'
        }
        throw "Config file not found: $Path"
    }
    Install-HCSModuleIfMissing -Name 'powershell-yaml'
    try {
        $parsed = Get-Content -Path $Path -Raw | ConvertFrom-Yaml
    } catch {
        Write-HCSLog "Config file '$Path' is not valid YAML: $($_.Exception.Message)" 'FAIL'
        throw
    }
    if ($null -eq $parsed) { return @{} }
    if ($parsed -isnot [System.Collections.IDictionary]) { throw "Config file '$Path' must contain key: value pairs." }
    # Accept either flat keys or keys nested under wagonmaster_manifest:
    if ($parsed.Contains('wagonmaster_manifest') -and $parsed['wagonmaster_manifest'] -is [System.Collections.IDictionary]) {
        $parsed = $parsed['wagonmaster_manifest']
    }
    $clean = @{}
    foreach ($key in $parsed.Keys) {
        if ([string]$key -eq 'client_secret') {
            Write-HCSLog "Ignoring 'client_secret' in the config file. Use -ClientSecret or AZURE_CLIENT_SECRET instead." 'WARN'
            continue
        }
        $clean[[string]$key] = $parsed[$key]
    }
    Write-HCSLog "Loaded config file '$Path'." 'PASS'
    return $clean
}

function Get-HCSListSetting {
    # A list setting from the parameter, else the config key (a YAML list or comma separated
    # text), else the environment variable (comma separated). Returns an empty array if unset.
    param([string[]]$ParameterValue, [string]$ConfigKey, [string]$EnvVarName)
    $split = { param($items) @($items | ForEach-Object { ([string]$_) -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    $fromParameter = @(& $split $ParameterValue)
    if ($fromParameter.Count -gt 0) { return , $fromParameter }
    if ($ConfigKey -and $script:config.ContainsKey($ConfigKey)) {
        $fromConfig = @(& $split $script:config[$ConfigKey])
        if ($fromConfig.Count -gt 0) { return , $fromConfig }
    }
    if ($EnvVarName) {
        $fromEnv = @(& $split ([Environment]::GetEnvironmentVariable($EnvVarName)))
        if ($fromEnv.Count -gt 0) { return , $fromEnv }
    }
    return , @()
}

function Resolve-HCSExportArea {
    <#
        Works out which areas to export. Default: every area except Software and Dependencies. -Include limits
        the run to the areas named; -Exclude removes areas. The older switches still work:
        -IncludeSoftwareInventory adds Software, -IncludeDependencies adds Dependencies, -SkipMigrationStatus and -SkipResourceGraph
        exclude Migration and ResourceGraph. Software needs the discovered machine lists, so
        it brings Discovery with it. Returns the areas in export order.
    #>
    param(
        [string[]]$Include = @(),
        [string[]]$Exclude = @(),
        [switch]$IncludeSoftwareInventory,
        [switch]$IncludeDependencies,
        [switch]$SkipMigrationStatus,
        [switch]$SkipResourceGraph
    )
    $all = @('Discovery', 'Software', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'Dependencies', 'ResourceGraph')
    $normalize = {
        param($names, $source)
        foreach ($name in @($names)) {
            $match = $all | Where-Object { $_ -eq $name } | Select-Object -First 1
            if (-not $match) { throw "Unknown export area '$name' in $source. Valid areas: $($all -join ', ')." }
            $match
        }
    }
    $includeSet = @(& $normalize $Include '-Include')
    $excludeSet = @(& $normalize $Exclude '-Exclude')
    $conflict = @($includeSet | Where-Object { $excludeSet -contains $_ })
    if ($conflict.Count -gt 0) { throw "Area '$($conflict -join "', '")' is both included and excluded. Name each area in only one of -Include and -Exclude." }

    if ($SkipMigrationStatus) { $excludeSet += 'Migration' }
    if ($SkipResourceGraph) { $excludeSet += 'ResourceGraph' }
    $chosen = if ($includeSet.Count -gt 0) { $includeSet } else { $all | Where-Object { $_ -notin @('Software', 'Dependencies') } }
    if ($IncludeSoftwareInventory) { $chosen = @($chosen) + 'Software' }
    if ($IncludeDependencies) { $chosen = @($chosen) + 'Dependencies' }
    $chosen = @($chosen | Where-Object { $excludeSet -notcontains $_ })
    if ($chosen -contains 'Software' -and $chosen -notcontains 'Discovery') {
        if ($excludeSet -contains 'Discovery') { throw "Software needs Discovery, which is excluded. Remove Discovery from -Exclude or Software from the areas." }
        $chosen += 'Discovery'
    }
    $ordered = @($all | Where-Object { $chosen -contains $_ })
    if ($ordered.Count -eq 0) { throw "No export areas left after -Include and -Exclude. Valid areas: $($all -join ', ')." }
    return , $ordered
}

function Add-HCSSkippedArea {
    # Records each area not chosen, so _Summary.csv shows it as Skipped rather than leaving it out.
    param([Parameter(Mandatory)][string[]]$Areas)
    $all = @('Discovery', 'Software', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'Dependencies', 'ResourceGraph')
    foreach ($area in $all | Where-Object { $Areas -notcontains $_ }) {
        Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset "Area: $area" -Source 'not selected' -Records 0 -Status 'Skipped' `
            -Message "Not exported. Add it with -Include $area, or remove it from -Exclude.")
    }
}

function Resolve-HCSSetting {
    <#
        Returns the first non-empty value from: parameter, config key, environment variable,
        interactive prompt, default. Throws if required and nothing is found.
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$ParameterValue,
        [string]$ConfigKey,
        [string]$EnvVarName,
        [string]$PromptText,
        [string]$DefaultValue,
        [switch]$Optional
    )
    if (-not [string]::IsNullOrWhiteSpace($ParameterValue)) {
        Write-HCSLog "$Name set from parameter." 'VERBOSE'
        return $ParameterValue.Trim()
    }
    if ($ConfigKey -and $script:config.ContainsKey($ConfigKey) -and -not [string]::IsNullOrWhiteSpace([string]$script:config[$ConfigKey])) {
        Write-HCSLog "$Name set from config key '$ConfigKey'." 'VERBOSE'
        return ([string]$script:config[$ConfigKey]).Trim()
    }
    if ($EnvVarName) {
        $envValue = [Environment]::GetEnvironmentVariable($EnvVarName)
        if (-not [string]::IsNullOrWhiteSpace($envValue)) {
            Write-HCSLog "$Name set from environment variable '$EnvVarName'." 'VERBOSE'
            return $envValue.Trim()
        }
    }
    if ($script:canPrompt -and $PromptText) {
        $suffix = if ($DefaultValue) { " [$DefaultValue]" } else { '' }
        $answer = Read-Host -Prompt "$PromptText$suffix"
        if (-not [string]::IsNullOrWhiteSpace($answer)) { return $answer.Trim() }
    }
    if ($DefaultValue) { return $DefaultValue }
    if ($Optional) { return '' }

    $hints = @("-$Name")
    if ($ConfigKey)  { $hints += "config key '$ConfigKey'" }
    if ($EnvVarName) { $hints += "environment variable '$EnvVarName'" }
    throw "Missing required value '$Name'. Provide it with $($hints -join ', or ')."
}

function Find-HCSProject {
    <#
        Lists every Azure Catalyst project the signed in identity can read, across all its
        subscriptions in the current tenant, with one paged Resource Graph query. Read only;
        Reader on a project's resource group is enough for it to appear. Optional filters
        narrow the list to values the user already gave.
    #>
    param([string]$Subscription = '', [string]$ResourceGroup = '', [string]$Project = '')
    # Every projection keeps id: Resource Graph returns a skip token only when id is in the results.
    $query = @'
resources
| where type =~ 'microsoft.migrate/migrateprojects'
| project id, name, resourceGroup, subscriptionId, location
| join kind=leftouter (resourcecontainers | where type =~ 'microsoft.resources/subscriptions' | project subscriptionId, subscriptionName = name) on subscriptionId
| project id, name, resourceGroup, subscriptionId, subscriptionName, location
'@
    $rows = [System.Collections.Generic.List[object]]::new()
    $skipToken = $null
    do {
        $result = Invoke-HCSGraphPage -Query $query -SkipToken $skipToken
        foreach ($row in @(if ($result.PSObject.Properties['Data']) { $result.Data } else { $result })) {
            if ($null -ne $row) { $rows.Add($row) }
        }
        $skipToken = if ($result.PSObject.Properties['SkipToken']) { $result.SkipToken } else { $null }
    } while ($skipToken)

    $projects = foreach ($row in $rows) {
        $subscriptionName = [string](Get-HCSPropertyValue -InputObject $row -Name 'subscriptionName')
        [pscustomobject][ordered]@{
            Name             = [string](Get-HCSPropertyValue -InputObject $row -Name 'name')
            ResourceGroup    = [string](Get-HCSPropertyValue -InputObject $row -Name 'resourceGroup')
            SubscriptionId   = [string](Get-HCSPropertyValue -InputObject $row -Name 'subscriptionId')
            SubscriptionName = $subscriptionName
            Location         = [string](Get-HCSPropertyValue -InputObject $row -Name 'location')
        }
    }
    $projects = @($projects | Where-Object {
            (-not $Subscription -or $_.SubscriptionId -eq $Subscription) -and
            (-not $ResourceGroup -or $_.ResourceGroup -eq $ResourceGroup) -and
            (-not $Project -or $_.Name -eq $Project)
        } | Sort-Object Name, SubscriptionName, ResourceGroup)
    return , $projects
}

function Select-HCSProject {
    # Picks one project from Find-HCSProject results: the only one, the user's choice, or an
    # error that says how to narrow the list when no one can be asked.
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Projects, [switch]$CanPrompt, [string]$Filter = '')
    if ($Projects.Count -eq 0) {
        throw "No Azure Catalyst project found$Filter. The identity needs Reader on the resource group that holds the project. Run with -ListProjects to see the projects it can read."
    }
    if ($Projects.Count -eq 1) {
        Write-HCSLog "One Azure Catalyst project found: $($Projects[0].Name) (resource group: $($Projects[0].ResourceGroup))." 'PASS'
        return $Projects[0]
    }
    if (-not $CanPrompt) {
        throw "Found $($Projects.Count) Azure Catalyst projects$Filter. Set -ProjectName and -ResourceGroupName (and -SubscriptionId if names repeat), or run with -ListProjects to see them."
    }
    return Select-HCSFromList -Title 'Select the Azure Catalyst project:' -Items $Projects -Label {
        param($p)
        $subscriptionLabel = if ($p.SubscriptionName) { $p.SubscriptionName } else { $p.SubscriptionId }
        "$($p.Name)  (subscription: $subscriptionLabel, resource group: $($p.ResourceGroup), region: $($p.Location))"
    }
}

function Select-HCSFromList {
    param(
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][object[]]$Items,
        [Parameter(Mandatory)][scriptblock]$Label
    )
    if ($Items.Count -eq 1) { return $Items[0] }
    Write-Host ''
    Write-Host $Title -ForegroundColor Cyan
    for ($i = 0; $i -lt $Items.Count; $i++) {
        Write-Host ('  [{0}] {1}' -f ($i + 1), (& $Label $Items[$i]))
    }
    while ($true) {
        $answer = Read-Host -Prompt "Enter a number (1-$($Items.Count))"
        $number = 0
        if ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Items.Count) {
            return $Items[$number - 1]
        }
        Write-Host 'Invalid selection, try again.' -ForegroundColor Yellow
    }
}

function Connect-HCSAzure {
    param(
        [Parameter(Mandatory)][string]$Method,
        [string]$Tenant,
        [string]$AppId,
        [securestring]$Secret,
        [string]$Thumbprint,
        [string]$IdentityClientId,
        [string]$Subscription,
        [switch]$DeviceCode
    )
    try {
        switch ($Method) {
            'Interactive' {
                $context = Get-AzContext -ErrorAction SilentlyContinue
                $reuse = $context -and $context.Account -and ([string]::IsNullOrWhiteSpace($Tenant) -or $context.Tenant.Id -eq $Tenant)
                if ($reuse) {
                    Write-HCSLog "Reusing existing Azure session for '$($context.Account.Id)'." 'PASS'
                    return
                }
                if (-not $script:canPrompt) {
                    throw 'No existing Azure session to reuse and this run cannot prompt. Sign in first (Connect-AzAccount, or the pipeline Azure PowerShell task), or use -AuthMethod ManagedIdentity or ServicePrincipal.'
                }
                $connectParams = @{ ErrorAction = 'Stop' }
                if ($Tenant)       { $connectParams['Tenant'] = $Tenant }
                if ($Subscription) { $connectParams['Subscription'] = $Subscription }
                if ($DeviceCode)   { $connectParams['UseDeviceAuthentication'] = $true }
                Write-HCSLog 'Signing in interactively...' 'HEADER'
                Connect-AzAccount @connectParams | Out-Null
            }
            'ManagedIdentity' {
                # Scope Process: do not overwrite the saved Azure context of whoever runs this.
                $connectParams = @{ Identity = $true; Scope = 'Process'; ErrorAction = 'Stop' }
                if ($IdentityClientId) { $connectParams['AccountId'] = $IdentityClientId }
                if ($Tenant)           { $connectParams['Tenant'] = $Tenant }
                $label = if ($IdentityClientId) { "user-assigned identity '$IdentityClientId'" } else { 'system-assigned identity' }
                Write-HCSLog "Signing in with managed $label..." 'HEADER'
                Connect-AzAccount @connectParams | Out-Null
            }
            'ServicePrincipal' {
                if ($Thumbprint) {
                    Write-HCSLog "Signing in as service principal '$AppId' with certificate..." 'HEADER'
                    Connect-AzAccount -ServicePrincipal -ApplicationId $AppId -CertificateThumbprint $Thumbprint -Tenant $Tenant -Scope Process -ErrorAction Stop | Out-Null
                } else {
                    Write-HCSLog "Signing in as service principal '$AppId' with client secret..." 'HEADER'
                    $credential = [pscredential]::new($AppId, $Secret)
                    Connect-AzAccount -ServicePrincipal -Credential $credential -Tenant $Tenant -Scope Process -ErrorAction Stop | Out-Null
                }
            }
        }
    } catch {
        Write-HCSLog "Azure sign-in failed ($Method): $($_.Exception.Message)" 'FAIL'
        throw
    }
    $context = Get-AzContext
    Write-HCSLog "Signed in as '$($context.Account.Id)' in tenant '$($context.Tenant.Id)'." 'PASS'
}

function Invoke-HCSArmRequest {
    # GET against ARM with retry on throttling and transient errors. Accepts a path or a full URI.
    param([Parameter(Mandatory)][string]$Path)
    $attempt = 0
    while ($true) {
        $attempt++
        $requestParams = if ($Path -match '^https://') { @{ Uri = $Path } } else { @{ Path = $Path } }
        $response = Invoke-AzRestMethod @requestParams -Method GET
        $status = [int]$response.StatusCode
        if ($status -ge 200 -and $status -lt 300) {
            if ([string]::IsNullOrWhiteSpace($response.Content)) { return $null }
            return ($response.Content | ConvertFrom-Json -Depth 100)
        }
        if (($status -in @(429, 500, 502, 503, 504)) -and ($attempt -lt 6)) {
            $delay = [math]::Min(60, [math]::Pow(2, $attempt) * 2)
            Write-HCSLog "HTTP $status, retrying in $delay seconds (attempt $attempt)..." 'WARN'
            Start-Sleep -Seconds $delay
            continue
        }
        $detail = $response.Content
        try {
            $errorBody = $response.Content | ConvertFrom-Json -Depth 20
            if ($errorBody.PSObject.Properties['error']) { $detail = "$($errorBody.error.code): $($errorBody.error.message)" }
        } catch { Write-HCSLog 'Error response body was not JSON.' 'DEBUG' }
        if ($detail -and $detail.Length -gt 400) { $detail = $detail.Substring(0, 400) + '...' }
        $exception = [System.Exception]::new("HTTP $status $detail")
        $exception.Data['StatusCode'] = $status
        throw $exception
    }
}

function Get-HCSArmCollection {
    # Returns every item of a list endpoint, following nextLink. A single-object response is returned as one item.
    # Long lists log a "still reading" line every 5 pages so export.log shows progress.
    param([Parameter(Mandatory)][string]$Path, [string]$Label = '')
    $items = [System.Collections.Generic.List[object]]::new()
    $next = $Path
    $pages = 0
    while ($next) {
        $page = Invoke-HCSArmRequest -Path $next
        $pages++
        $next = $null
        if ($null -eq $page) { break }
        if ($page -is [System.Array]) {
            # Some preview APIs (project level machine assessments, 2024-03-03-preview) answer
            # with a bare JSON array instead of {"value":[...]}. There is no nextLink to follow.
            foreach ($entry in $page) {
                if ($null -ne $entry) { $items.Add($entry) }
            }
            continue
        }
        $valueProperty = $page.PSObject.Properties['value']
        if ($valueProperty) {
            foreach ($entry in @($valueProperty.Value)) {
                if ($null -ne $entry) { $items.Add($entry) }
            }
            $nextProperty = $page.PSObject.Properties['nextLink']
            if ($nextProperty -and -not [string]::IsNullOrWhiteSpace([string]$nextProperty.Value)) {
                $next = [string]$nextProperty.Value
            }
        } else {
            $items.Add($page)
        }
        if ($next -and $pages % 5 -eq 0) {
            Write-HCSLog "Still reading $(if ($Label) { $Label } else { $Path -replace '\?.*$', '' }): $($items.Count) records so far ($pages pages)." 'TRACE'
        }
    }
    $script:lastPageCount = $pages
    return , $items
}

function ConvertTo-HCSCallLogRow {
    # One row of _CallLog.csv. Every row has the same columns so the file can be appended to.
    param([string]$Dataset, [string]$Source, [int]$Records, [string]$Status, [string]$Message = '', [int]$Pages = 0, [double]$Seconds = 0, [string]$Action = '')
    [pscustomobject][ordered]@{
        Dataset = $Dataset; Source = $Source; Records = $Records; Status = $Status
        Pages = $Pages; Seconds = [math]::Round($Seconds, 1); Action = $Action; Message = $Message
    }
}

function ConvertTo-HCSSafeMessage {
    # Azure's 403 text names the signed in account and its object ID. Exports are shared, so
    # replace them before the message reaches the log or the summary files.
    param([AllowEmptyString()][string]$Message)
    if (-not $Message) { return '' }
    $safe = $Message -replace "(?i)The client '[^']*' with object id '[^']*'", 'The signed in identity'
    $safe = $safe -replace "(?i)client '[^']*'", 'the signed in identity'
    return ($safe -replace "(?i)object id '[^']*'", 'its object ID')
}

function Get-HCSTopLevelResourceId {
    # The first resource under the provider in an ARM path, such as an assessment project,
    # a site or a vault. Child paths share their parent's role assignments in practice.
    param([Parameter(Mandatory)][string]$Path)
    if ($Path -match '(?i)^(/subscriptions/[^/]+/resourceGroups/[^/]+/providers/[^/]+/[^/]+/[^/?]+)') { return $Matches[1] }
    return ($Path -replace '\?.*$', '')
}

function Get-HCSDeniedAction {
    # The permission Azure named in a 403 AuthorizationFailed message, or an empty string.
    param([AllowEmptyString()][string]$Message)
    if ($Message -match "(?i)perform action '([^']+)'") { return $Matches[1] }
    return ''
}

function ConvertTo-HCSSummary {
    # One row per dataset for _Summary.csv, from the call log rows.
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$CallLog)
    $CallLog | Group-Object Dataset | ForEach-Object {
        $statuses = @($_.Group | Select-Object -ExpandProperty Status -Unique)
        $failed = $statuses -contains 'Error' -or $statuses -contains 'AccessDenied'
        $overall = if ($statuses -contains 'OK') { if ($failed) { 'Partial' } else { 'OK' } }
                   elseif ($statuses -contains 'AccessDenied') { 'AccessDenied' }
                   elseif ($statuses -contains 'Error') { 'Error' }
                   elseif ($statuses -contains 'NotAvailable') { 'NotAvailable' }
                   elseif ($statuses -contains 'Skipped') { 'Skipped' }
                   else { 'NotAvailable' }
        $records = ($_.Group | Measure-Object -Property Records -Sum).Sum
        [pscustomobject][ordered]@{
            Dataset            = $_.Name
            Records            = $records
            Status             = $overall
            Calls              = @($_.Group | Where-Object Status -ne 'Skipped').Count
            Skipped            = @($_.Group | Where-Object Status -eq 'Skipped').Count
            MissingPermissions = (@($_.Group | Where-Object { $_.Status -eq 'AccessDenied' -and $_.Action } | Select-Object -ExpandProperty Action -Unique) -join '; ')
            Errors             = (@($_.Group | Where-Object Status -eq 'Error' | Select-Object -ExpandProperty Message -Unique) -join ' | ')
            CsvFile            = if ($records -gt 0) { "csv/$($_.Name -replace '[^\w\-]', '_').csv" } else { '' }
        }
    } | Sort-Object Dataset
}

function Write-HCSAccessReport {
    # Lists each permission Azure refused, once, at the end of the run.
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$CallLog)
    $denied = @($CallLog | Where-Object Status -eq 'AccessDenied')
    if ($denied.Count -eq 0) { return }
    $datasets = @($denied | Select-Object -ExpandProperty Dataset -Unique)
    $skipped = @($CallLog | Where-Object Status -eq 'Skipped').Count
    Write-HCSLog "Access denied for $($datasets.Count) datasets ($skipped further calls skipped). Missing permissions:" 'WARN'
    foreach ($group in ($denied | Group-Object { if ($_.Action) { $_.Action } else { 'not named by Azure' } } | Sort-Object Name)) {
        Write-HCSLog "  $($group.Name)  ($(@($group.Group.Dataset | Select-Object -Unique) -join ', '))" 'WARN'
    }
    Write-HCSLog 'Reader on the resource group that holds the project covers all of these. If Reader comes from PIM, check that the activation has not expired. See docs/manifest/security.md.' 'WARN'
}

function Add-HCSCallLogRow {
    # Records a call in the manifest and, during a real run, appends it to _CallLog.csv at once.
    param([Parameter(Mandatory)][pscustomobject]$Row)
    $script:manifest.Add($Row)
    if ($script:output) {
        try {
            $Row | Export-Csv -Path $script:output.CallLogPath -Append -Encoding utf8BOM
        } catch {
            Write-HCSLog "Could not append to the call log: $($_.Exception.Message)" 'DEBUG'
        }
    }
}

function Save-HCSDatasetRecord {
    # Stores records for a dataset. During a real run they are appended to a temporary JSON
    # lines file in the run folder and released from memory; the dataset's CSV and JSON are
    # written when its stage finishes. Without a run folder (dry runs, unit tests) they stay
    # in $script:datasets.
    param([Parameter(Mandatory)][string]$DatasetName, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records)
    if (-not $script:datasets.Contains($DatasetName)) {
        $script:datasets[$DatasetName] = [System.Collections.Generic.List[object]]::new()
    }
    if (-not $script:output) {
        foreach ($record in $Records) { $script:datasets[$DatasetName].Add($record) }
        return
    }
    if ($Records.Count -eq 0) { return }
    $lines = foreach ($record in $Records) { ConvertTo-Json -InputObject $record -Depth 100 -Compress }
    $partPath = Join-Path $script:output.PartsFolder "$($DatasetName -replace '[^\w\-]', '_').jsonl"
    [System.IO.File]::AppendAllLines($partPath, [string[]]@($lines), [System.Text.UTF8Encoding]::new($false))
    [void]$script:output.Pending.Add($DatasetName)
}

function Add-HCSDataset {
    <#
        Calls an ARM endpoint, tags each record with context columns, and stores it under
        a dataset name. Failures are logged and recorded in the manifest, never fatal.
    #>
    param(
        [Parameter(Mandatory)][string]$DatasetName,
        [Parameter(Mandatory)][string]$Path,
        [System.Collections.Specialized.OrderedDictionary]$Context = [ordered]@{}
    )
    $records = [System.Collections.Generic.List[object]]::new()
    $source = $Path -replace '\?.*$', ''
    $denyKey = "$DatasetName|$(Get-HCSTopLevelResourceId -Path $source)"
    if ($script:deniedScopes.Contains($denyKey)) {
        # Azure already refused this dataset under the same resource; the call for another child would be refused too.
        $deniedAction = $script:deniedScopes[$denyKey]
        Save-HCSDatasetRecord -DatasetName $DatasetName -Records @()
        Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset $DatasetName -Source $source -Records 0 -Status 'Skipped' -Action $deniedAction `
            -Message 'Skipped: access was denied for this dataset under the same resource on an earlier call.')
        return , $records
    }
    $status = 'OK'
    $message = ''
    $action = ''
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $script:lastPageCount = 0
    try {
        $items = Get-HCSArmCollection -Path $Path -Label $DatasetName
        foreach ($item in $items) {
            $records.Add((Join-HCSContext -Item $item -Context $Context))
        }
    } catch {
        $statusCode = if ($_.Exception.Data.Contains('StatusCode')) { [int]$_.Exception.Data['StatusCode'] } else { 0 }
        $message = ConvertTo-HCSSafeMessage -Message $_.Exception.Message
        if ($statusCode -eq 403) {
            $status = 'AccessDenied'
            $action = Get-HCSDeniedAction -Message $message
            $script:deniedScopes[$denyKey] = $action
            $needs = if ($action) { "needs $action" } else { 'Azure did not name the permission' }
            Write-HCSLog "$DatasetName`: access denied ($needs). Later calls for this dataset under the same resource are skipped." 'WARN'
        } elseif ($statusCode -eq 400 -and $message -match 'UnsupportedApiVersion|InvalidApiVersion|NoRegisteredProviderFound') {
            # A retired or unknown api-version is a script problem, not a missing feature.
            $status = 'Error'
            $message = "The API version in the script is not supported by Azure. Update `$ApiVersions at the top of the script. $message"
            Write-HCSLog "$DatasetName failed: $message" 'WARN'
        } elseif ($statusCode -in @(400, 404)) {
            $status = 'NotAvailable'
            Write-HCSLog "$DatasetName not available for this project ($message)." 'VERBOSE'
        } else {
            $status = 'Error'
            Write-HCSLog "$DatasetName failed: $message" 'WARN'
        }
    }
    $timer.Stop()
    Save-HCSDatasetRecord -DatasetName $DatasetName -Records $records.ToArray()
    Write-HCSLog ('{0}: {1} records, {2} pages, {3}, {4:N1}s' -f $DatasetName, $records.Count, $script:lastPageCount, $status, $timer.Elapsed.TotalSeconds) 'TRACE'
    Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset $DatasetName -Source $source -Records $records.Count -Status $status `
        -Message $message -Pages $script:lastPageCount -Seconds $timer.Elapsed.TotalSeconds -Action $action)
    return , $records
}

function Add-HCSDatasetRecord {
    # Stores records that were already retrieved (for example from Resource Graph).
    param(
        [Parameter(Mandatory)][string]$DatasetName,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Items,
        [string]$Source = '',
        [System.Collections.Specialized.OrderedDictionary]$Context = [ordered]@{}
    )
    $records = foreach ($item in $Items) { Join-HCSContext -Item $item -Context $Context }
    Save-HCSDatasetRecord -DatasetName $DatasetName -Records @($records)
    Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset $DatasetName -Source $Source -Records $Items.Count -Status 'OK')
}

function Join-HCSContext {
    # Puts context columns (project, site, group, assessment) in front of the API record.
    param($Item, [System.Collections.Specialized.OrderedDictionary]$Context)
    $combined = [ordered]@{}
    foreach ($key in $Context.Keys) { $combined["_$key"] = $Context[$key] }
    if ($Item -is [System.Management.Automation.PSCustomObject]) {
        foreach ($property in $Item.PSObject.Properties) {
            if (-not $combined.Contains($property.Name)) { $combined[$property.Name] = $property.Value }
        }
    } elseif ($Item -is [System.Collections.IDictionary]) {
        foreach ($key in $Item.Keys) { if (-not $combined.Contains([string]$key)) { $combined[[string]$key] = $Item[$key] } }
    } else {
        $combined['value'] = $Item
    }
    return [pscustomobject]$combined
}

function Get-HCSPropertyValue {
    # Safe property read under StrictMode. Supports dotted paths like 'properties.sites'.
    param($InputObject, [Parameter(Mandatory)][string]$Name)
    $current = $InputObject
    foreach ($segment in $Name.Split('.')) {
        if ($null -eq $current) { return $null }
        if ($current -is [System.Collections.IDictionary]) {
            $current = if ($current.Contains($segment)) { $current[$segment] } else { $null }
            continue
        }
        $property = $current.PSObject.Properties[$segment]
        $current = if ($property) { $property.Value } else { $null }
    }
    return $current
}

function ConvertTo-HCSFlatRecord {
    # Flattens nested objects into dotted column names for CSV. Lists of simple values are
    # joined with '; ', lists of objects are kept as compact JSON in a single cell.
    param($InputObject, [string]$Prefix = '', [Parameter(Mandatory)][System.Collections.IDictionary]$Target, [int]$Depth = 0)

    if ($null -eq $InputObject) {
        if ($Prefix) { $Target[$Prefix] = $null }
        return
    }
    $isObject = ($InputObject -is [System.Management.Automation.PSCustomObject]) -or ($InputObject -is [System.Collections.IDictionary])
    if ($isObject -and $Depth -ge 8) {
        $Target[$Prefix] = ($InputObject | ConvertTo-Json -Depth 50 -Compress)
        return
    }
    if ($InputObject -is [System.Collections.IDictionary]) {
        foreach ($key in $InputObject.Keys) {
            $childName = if ($Prefix) { "$Prefix.$key" } else { [string]$key }
            ConvertTo-HCSFlatRecord -InputObject $InputObject[$key] -Prefix $childName -Target $Target -Depth ($Depth + 1)
        }
        return
    }
    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        foreach ($property in $InputObject.PSObject.Properties) {
            $childName = if ($Prefix) { "$Prefix.$($property.Name)" } else { $property.Name }
            ConvertTo-HCSFlatRecord -InputObject $property.Value -Prefix $childName -Target $Target -Depth ($Depth + 1)
        }
        return
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        $elements = @($InputObject)
        $allSimple = $true
        foreach ($element in $elements) {
            if ($null -ne $element -and -not ($element -is [string] -or $element -is [ValueType])) { $allSimple = $false; break }
        }
        $Target[$Prefix] = if ($elements.Count -eq 0) { '' }
                           elseif ($allSimple) { ($elements | ForEach-Object { [string]$_ }) -join '; ' }
                           else { ConvertTo-Json -InputObject $elements -Depth 50 -Compress }
        return
    }
    if ($InputObject -is [datetime]) {
        $Target[$Prefix] = $InputObject.ToUniversalTime().ToString('o')
        return
    }
    $Target[$Prefix] = $InputObject
}

function ConvertTo-HCSCsvRow {
    # Flattens one record for CSV: dotted column names, the 'properties.' prefix dropped unless
    # it would collide, long text truncated, and formula-like text made safe for Excel.
    param([Parameter(Mandatory)]$Record)
    $flat = [ordered]@{}
    ConvertTo-HCSFlatRecord -InputObject $Record -Target $flat
    $renamed = [ordered]@{}
    foreach ($key in $flat.Keys) {
        $shortKey = $key
        if ($key -like 'properties.*') {
            $candidate = $key.Substring(11)
            # Keep the long name when a top-level column already uses the short one.
            if (-not $flat.Contains($candidate)) { $shortKey = $candidate }
        }
        $value = $flat[$key]
        if ($value -is [string]) {
            if ($value.Length -gt $ExcelCellLimit) {
                $value = $value.Substring(0, $ExcelCellLimit) + ' ...[truncated, see JSON]'
            }
            # Discovered data comes from customer servers. Stop Excel from running a
            # cell as a formula (CSV injection). The JSON copy keeps the raw value.
            if ($value -match '^[=+\-@\t\r]') { $value = "'" + $value }
        }
        $renamed[$shortKey] = $value
    }
    return $renamed
}

function Write-HCSCsvFile {
    # Writes flattened rows with the union of their columns, in first seen order.
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Rows, [Parameter(Mandatory)][string]$Path)
    $columns = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $Rows) {
        foreach ($key in $row.Keys) { if ($seen.Add([string]$key)) { $columns.Add([string]$key) } }
    }
    if ($columns.Count -eq 0) {
        Set-Content -Path $Path -Value '' -Encoding utf8
        return
    }
    $Rows | ForEach-Object {
        $row = $_
        $line = [ordered]@{}
        foreach ($column in $columns) { $line[$column] = if ($row.Contains($column)) { $row[$column] } else { $null } }
        [pscustomobject]$line
    } | Export-Csv -Path $Path -Encoding utf8BOM
}

function Export-HCSDataset {
    # Writes a dataset held in memory as JSON and CSV.
    param(
        [Parameter(Mandatory)][string]$DatasetName,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records,
        [Parameter(Mandatory)][string]$CsvFolder,
        [Parameter(Mandatory)][string]$JsonFolder
    )
    $safeName = $DatasetName -replace '[^\w\-]', '_'
    ConvertTo-Json -InputObject @($Records) -Depth 100 | Set-Content -Path (Join-Path $JsonFolder "$safeName.json") -Encoding utf8
    $rows = @(foreach ($record in $Records) { ConvertTo-HCSCsvRow -Record $record })
    Write-HCSCsvFile -Rows $rows -Path (Join-Path $CsvFolder "$safeName.csv")
}

function Write-HCSDatasetFromPart {
    # Writes a dataset from its JSON lines file. The JSON file is a valid array with one
    # record per line, built from the stored text without parsing it again. Only the CSV
    # rows, which are flat strings, are held in memory, one dataset at a time.
    param([Parameter(Mandatory)][string]$DatasetName)
    $safeName = $DatasetName -replace '[^\w\-]', '_'
    $partPath = Join-Path $script:output.PartsFolder "$safeName.jsonl"
    if (-not (Test-Path $partPath)) { return $false }
    $utf8 = [System.Text.UTF8Encoding]::new($false)
    $writer = [System.IO.StreamWriter]::new((Join-Path $script:output.JsonFolder "$safeName.json"), $false, $utf8)
    $rows = [System.Collections.Generic.List[object]]::new()
    try {
        $writer.WriteLine('[')
        $first = $true
        foreach ($line in [System.IO.File]::ReadLines($partPath, $utf8)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            if (-not $first) { $writer.WriteLine(',') }
            $writer.Write('  ' + $line)
            $first = $false
            $rows.Add((ConvertTo-HCSCsvRow -Record ($line | ConvertFrom-Json -Depth 100)))
        }
        $writer.WriteLine()
        $writer.WriteLine(']')
    } finally {
        $writer.Dispose()
    }
    Write-HCSCsvFile -Rows $rows.ToArray() -Path (Join-Path $script:output.CsvFolder "$safeName.csv")
    return $true
}

function Initialize-HCSRunFolder {
    # Creates the run folder before any data call and moves the log into it, so progress can
    # be followed live in export.log and a stopped run keeps what it finished.
    param([Parameter(Mandatory)][string]$OutputRoot, [Parameter(Mandatory)][string]$Project)
    $safeProject = $Project -replace '[^\w\-]', '_'
    # .NET file APIs resolve relative paths against the process folder, not PowerShell's
    # current location, so work with an absolute path from here on.
    $absoluteRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputRoot)
    $runFolder = Join-Path $absoluteRoot "$safeProject-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    $state = [pscustomobject]@{
        RunFolder   = $runFolder
        CsvFolder   = Join-Path $runFolder 'csv'
        JsonFolder  = Join-Path $runFolder 'json'
        PartsFolder = Join-Path $runFolder '.parts'
        CallLogPath = Join-Path $runFolder '_CallLog.csv'
        Pending     = [System.Collections.Generic.HashSet[string]]::new()
        Written     = [System.Collections.Generic.HashSet[string]]::new()
    }
    try {
        foreach ($folder in $state.CsvFolder, $state.JsonFolder, $state.PartsFolder) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
    } catch {
        Write-HCSLog "Cannot create output folder '$runFolder': $($_.Exception.Message)" 'FAIL'
        throw
    }
    $liveLog = Join-Path $runFolder 'export.log'
    if (Test-Path $script:logFile) { Copy-Item -Path $script:logFile -Destination $liveLog }
    $script:logFile = $liveLog
    $script:output = $state
    foreach ($row in $script:manifest) {
        $row | Export-Csv -Path $state.CallLogPath -Append -Encoding utf8BOM
    }
    # Datasets read before the run folder existed (the project and its solutions) are still in
    # memory. Move them to disk so they are written with the first stage.
    foreach ($name in @($script:datasets.Keys)) {
        $buffered = @($script:datasets[$name])
        $script:datasets[$name] = [System.Collections.Generic.List[object]]::new()
        if ($buffered.Count -gt 0) { Save-HCSDatasetRecord -DatasetName $name -Records $buffered }
    }
    Write-HCSLog "Export folder: $runFolder" 'PASS'
    Write-HCSLog "Follow progress with: Get-Content -Path '$liveLog' -Wait" 'INFO'
    return $state
}

function Complete-HCSPendingDataset {
    # Writes the CSV and JSON of every dataset that received records since the last call.
    # Runs after each stage, so finished stages are on disk even if a later stage fails.
    param([string]$Stage = '')
    if (-not $script:output -or $script:output.Pending.Count -eq 0) { return }
    $names = @($script:output.Pending)
    $script:output.Pending.Clear()
    foreach ($name in $names) {
        try {
            if (Write-HCSDatasetFromPart -DatasetName $name) { [void]$script:output.Written.Add($name) }
        } catch {
            Write-HCSLog "Failed to write '$name': $($_.Exception.Message)" 'FAIL'
        }
    }
    Write-HCSLog "$(if ($Stage) { "${Stage}: " })wrote $($names.Count) datasets to '$($script:output.RunFolder)'." 'INFO'
}


function Get-HCSLinkedResourceId {
    <#
        Finds the discovery sites, assessment projects and vaults that belong to the Migrate
        project by reading the resource IDs registered in its solutions. Falls back to every
        Azure Catalyst resource in the resource group when none are found.
    #>
    param([object[]]$Solutions, [Parameter(Mandatory)][string]$ResourceGroup)

    $pattern = '(?i)/subscriptions/[0-9a-f\-]{36}/resourceGroups/[^/"\\]+/providers/(Microsoft\.OffAzure/[A-Za-z]+Sites|Microsoft\.Migrate/assessmentProjects|Microsoft\.RecoveryServices/vaults|Microsoft\.DataReplication/replicationVaults)/[^/"\\?]+'
    $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($Solutions -and $Solutions.Count -gt 0) {
        $solutionJson = ConvertTo-Json -InputObject @($Solutions) -Depth 50 -Compress
        foreach ($match in [regex]::Matches($solutionJson, $pattern)) { [void]$ids.Add($match.Value) }
    }

    if ($ids.Count -gt 0) {
        Write-HCSLog "Found $($ids.Count) resources linked to the project through its solutions." 'PASS'
    } else {
        Write-HCSLog "No linked resource IDs in the project solutions. Using all Azure Catalyst resources in '$ResourceGroup'." 'WARN'
        $typePattern = '^(Microsoft\.OffAzure/[A-Za-z]+Sites|Microsoft\.Migrate/assessmentProjects|Microsoft\.RecoveryServices/vaults|Microsoft\.DataReplication/replicationVaults)$'
        try {
            Get-AzResource -ResourceGroupName $ResourceGroup -ErrorAction Stop |
                Where-Object { $_.ResourceType -match $typePattern } |
                ForEach-Object { [void]$ids.Add($_.ResourceId) }
        } catch {
            Write-HCSLog "Could not list resources in '$ResourceGroup': $($_.Exception.Message)" 'FAIL'
            throw
        }
        Write-HCSLog "Found $($ids.Count) Azure Catalyst resources in the resource group." 'PASS'
    }

    # Master sites list the VMware, Hyper-V and server sites they aggregate, and on newer
    # projects also application sites (Oracle, Mongo, PostgreSQL, storage), discovery hubs
    # and dependency maps.
    $beforeExpansion = $ids.Count
    foreach ($masterSiteId in @($ids | Where-Object { $_ -match '/MasterSites/' })) {
        try {
            $masterSite = Invoke-HCSArmRequest -Path "$($masterSiteId)?api-version=$($ApiVersions.OffAzure)"
            foreach ($siteId in @(Get-HCSPropertyValue -InputObject $masterSite -Name 'properties.sites')) {
                if ($siteId) { [void]$ids.Add([string]$siteId) }
            }
        } catch {
            Write-HCSLog "Could not read master site '$masterSiteId': $($_.Exception.Message)" 'WARN'
        }
    }
    if ($ids.Count -gt $beforeExpansion) {
        Write-HCSLog "Master sites list $($ids.Count - $beforeExpansion) more sites: $($ids.Count) linked resources in total." 'PASS'
    }
    return , @($ids)
}

function Get-HCSExportPlan {
    <#
        Says how each linked resource will be exported, so a dry run can show it. Discovery
        sites, assessment projects and vaults are read directly. Other types that master
        sites list (application sites, discovery hubs) have no direct calls; their records come only
        through Resource Graph. Dependency maps are read directly, but only with the opt in
        Dependencies area.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ResourceIds,
        [string[]]$Areas = @(),
        [string]$Subscription = '',
        [string]$ResourceGroup = ''
    )
    # The Resource Graph query covers only the project's subscription and resource group.
    $graphScope = if ($Subscription -and $ResourceGroup) { "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/" } else { '' }
    $direct = @(
        @{ Pattern = '/providers/Microsoft\.OffAzure/(VMwareSites|HyperVSites|ServerSites|ImportSites|MasterSites)/'; Stage = 'Discovery'; Needs = @('Discovery') }
        @{ Pattern = '/providers/Microsoft\.Migrate/assessmentProjects/'; Stage = 'Assessments and business cases'; Needs = @('Assessments', 'BusinessCase') }
        @{ Pattern = '/providers/(Microsoft\.RecoveryServices/vaults|Microsoft\.DataReplication/replicationVaults)/'; Stage = 'Migration status'; Needs = @('Migration') }
        @{ Pattern = '/providers/Microsoft\.DependencyMap/maps/'; Stage = 'Dependencies'; Needs = @('Dependencies') }
    )
    foreach ($id in $ResourceIds | Sort-Object) {
        $type = if ($id -match '(?i)/providers/([^/]+/[^/]+)/') { $Matches[1] } else { 'unknown' }
        $rule = $direct | Where-Object { $id -match "(?i)$($_.Pattern)" } | Select-Object -First 1
        # Resource Graph returns every Azure Catalyst record in the project's resource group,
        # whatever areas are chosen, so it covers any resource there that its direct stage does not.
        $inGraph = ($Areas -contains 'ResourceGraph') -and (-not $graphScope -or $id.StartsWith($graphScope, [System.StringComparison]::OrdinalIgnoreCase))
        $handling = if ($rule -and @($rule.Needs | Where-Object { $Areas -contains $_ }).Count -gt 0) {
            "Exported directly: $($rule.Stage)"
        } elseif ($rule -and $inGraph) {
            'Resource Graph only: its own area is not selected'
        } elseif ($rule) {
            'Not exported: area not selected'
        } elseif ($inGraph) {
            'Resource Graph only'
        } elseif ($Areas -contains 'ResourceGraph') {
            'Not exported: no direct calls, and outside the resource group Resource Graph queries'
        } else {
            'Not exported: no direct calls, and ResourceGraph is not selected'
        }
        [pscustomobject][ordered]@{ Handling = $handling; Type = $type; Name = (Get-HCSResourceName $id); Id = $id }
    }
}

function Get-HCSResourceName {
    param([string]$ResourceId)
    return ($ResourceId -split '/')[-1]
}

function Export-HCSDiscoveryData {
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ResourceIds, [string]$Project, [switch]$IncludeSoftware)
    $api = "api-version=$($ApiVersions.OffAzure)"
    $machineCollections = [System.Collections.Generic.List[object]]::new()

    foreach ($siteId in $ResourceIds | Where-Object { $_ -match '/providers/Microsoft\.OffAzure/' }) {
        $siteName = Get-HCSResourceName $siteId
        $context = [ordered]@{ Project = $Project; Site = $siteName }

        switch -Regex ($siteId) {
            '/VMwareSites/' {
                Write-HCSLog "Discovery: VMware site '$siteName'" 'HEADER'
                [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$($siteId)?$api" -Context $context)
                [void](Add-HCSDataset -DatasetName 'Discovery_VMware_vCenters' -Path "$siteId/vCenters?$api" -Context $context)
                $machines = Add-HCSDataset -DatasetName 'Discovery_VMware_Machines' -Path "$siteId/machines?$api" -Context $context
                $machineCollections.Add(@{ Records = $machines; Context = $context })
            }
            '/HyperVSites/' {
                Write-HCSLog "Discovery: Hyper-V site '$siteName'" 'HEADER'
                [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$($siteId)?$api" -Context $context)
                [void](Add-HCSDataset -DatasetName 'Discovery_HyperV_Hosts' -Path "$siteId/hosts?$api" -Context $context)
                [void](Add-HCSDataset -DatasetName 'Discovery_HyperV_Clusters' -Path "$siteId/clusters?$api" -Context $context)
                $machines = Add-HCSDataset -DatasetName 'Discovery_HyperV_Machines' -Path "$siteId/machines?$api" -Context $context
                $machineCollections.Add(@{ Records = $machines; Context = $context })
            }
            '/ServerSites/' {
                Write-HCSLog "Discovery: physical/other-cloud site '$siteName'" 'HEADER'
                [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$($siteId)?$api" -Context $context)
                $machines = Add-HCSDataset -DatasetName 'Discovery_Physical_Machines' -Path "$siteId/machines?$api" -Context $context
                $machineCollections.Add(@{ Records = $machines; Context = $context })
            }
            '/ImportSites/' {
                Write-HCSLog "Discovery: import site '$siteName'" 'HEADER'
                [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$($siteId)?$api" -Context $context)
                [void](Add-HCSDataset -DatasetName 'Discovery_Imported_Machines' -Path "$siteId/machines?$api" -Context $context)
            }
            '/MasterSites/' {
                Write-HCSLog "Discovery: master site '$siteName' (SQL and web apps)" 'HEADER'
                [void](Add-HCSDataset -DatasetName 'Discovery_Sites' -Path "$($siteId)?$api" -Context $context)
                $sqlSites = Add-HCSDataset -DatasetName 'Discovery_SqlSites' -Path "$siteId/sqlSites?$api" -Context $context
                foreach ($sqlSite in $sqlSites) {
                    $sqlSiteId = [string](Get-HCSPropertyValue -InputObject $sqlSite -Name 'id')
                    if (-not $sqlSiteId) { continue }
                    $sqlContext = [ordered]@{ Project = $Project; Site = $siteName; SqlSite = (Get-HCSResourceName $sqlSiteId) }
                    [void](Add-HCSDataset -DatasetName 'Discovery_Sql_Servers' -Path "$sqlSiteId/sqlServers?$api" -Context $sqlContext)
                    [void](Add-HCSDataset -DatasetName 'Discovery_Sql_Databases' -Path "$sqlSiteId/sqlDatabases?$api" -Context $sqlContext)
                    [void](Add-HCSDataset -DatasetName 'Discovery_Sql_AvailabilityGroups' -Path "$sqlSiteId/sqlAvailabilityGroups?$api" -Context $sqlContext)
                }
                $webAppSites = Add-HCSDataset -DatasetName 'Discovery_WebAppSites' -Path "$siteId/webAppSites?$api" -Context $context
                foreach ($webAppSite in $webAppSites) {
                    $webAppSiteId = [string](Get-HCSPropertyValue -InputObject $webAppSite -Name 'id')
                    if (-not $webAppSiteId) { continue }
                    $webContext = [ordered]@{ Project = $Project; Site = $siteName; WebAppSite = (Get-HCSResourceName $webAppSiteId) }
                    [void](Add-HCSDataset -DatasetName 'Discovery_IIS_WebServers' -Path "$webAppSiteId/iisWebServers?$api" -Context $webContext)
                    [void](Add-HCSDataset -DatasetName 'Discovery_IIS_WebApps' -Path "$webAppSiteId/iisWebApplications?$api" -Context $webContext)
                    [void](Add-HCSDataset -DatasetName 'Discovery_Tomcat_WebServers' -Path "$webAppSiteId/tomcatWebServers?$api" -Context $webContext)
                    [void](Add-HCSDataset -DatasetName 'Discovery_Tomcat_WebApps' -Path "$webAppSiteId/tomcatWebApplications?$api" -Context $webContext)
                }
            }
            default { Write-HCSLog "Skipping unrecognized site type: $siteId" 'VERBOSE' }
        }
    }

    if ($IncludeSoftware) {
        $total =($machineCollections | ForEach-Object { $_.Records.Count } | Measure-Object -Sum).Sum
        Write-HCSLog "Software inventory: querying $total machines (one call each)..." 'HEADER'
        $done = 0
        foreach ($collection in $machineCollections) {
            foreach ($machine in $collection.Records) {
                $done++
                $machineId = [string](Get-HCSPropertyValue -InputObject $machine -Name 'id')
                if (-not $machineId) { continue }
                $machineName = Get-HCSPropertyValue -InputObject $machine -Name 'properties.displayName'
                if (-not $machineName) { $machineName = Get-HCSResourceName $machineId }
                $context = [ordered]@{ Project = $Project; Site = $collection.Context['Site']; Machine = $machineName; MachineId = $machineId }
                [void](Add-HCSDataset -DatasetName 'Discovery_SoftwareInventory' -Path "$machineId/softwareInventories?$api" -Context $context)
                if ($done % 50 -eq 0) { Write-HCSLog "Software inventory: $done of $total machines done." 'INFO' }
            }
        }
    }
}

function Export-HCSAssessmentData {
    # Assessments and business cases both live under the assessment project. -Areas picks
    # which of the two run; by default both do.
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ResourceIds,
        [string]$Project,
        [string[]]$Areas = @('Assessments', 'BusinessCase')
    )
    $api = "api-version=$($ApiVersions.Assessment)"
    $webAppApi = "api-version=$($ApiVersions.WebAppAssessment)"
    $businessCaseApi = "api-version=$($ApiVersions.BusinessCase)"
    $doAssessments = $Areas -contains 'Assessments'
    $doBusinessCases = $Areas -contains 'BusinessCase'

    foreach ($assessmentProjectId in $ResourceIds | Where-Object { $_ -match '/providers/Microsoft\.Migrate/assessmentProjects/' }) {
        $assessmentProjectName = Get-HCSResourceName $assessmentProjectId
        Write-HCSLog "Assessments: assessment project '$assessmentProjectName'" 'HEADER'
        $context = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName }

        $groups = @()
        if ($doAssessments) {
            [void](Add-HCSDataset -DatasetName 'Assessment_Projects' -Path "$($assessmentProjectId)?$api" -Context $context)
            [void](Add-HCSDataset -DatasetName 'Assessment_ProjectMachines' -Path "$assessmentProjectId/machines?$api" -Context $context)
            $groups = Add-HCSDataset -DatasetName 'Assessment_Groups' -Path "$assessmentProjectId/groups?$api" -Context $context
        }

        $groupIndex = 0
        foreach ($group in $groups) {
            $groupIndex++
            $groupId = [string](Get-HCSPropertyValue -InputObject $group -Name 'id')
            if (-not $groupId) { continue }
            $groupName = Get-HCSResourceName $groupId
            Write-HCSLog "Assessments: group $groupIndex of $($groups.Count) '$groupName'" 'INFO'
            $groupContext = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Group = $groupName }

            # Azure VM assessments
            foreach ($assessment in (Add-HCSDataset -DatasetName 'Assessment_AzureVM' -Path "$groupId/assessments?$api" -Context $groupContext)) {
                $assessmentId = [string](Get-HCSPropertyValue -InputObject $assessment -Name 'id')
                if (-not $assessmentId) { continue }
                $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Group = $groupName; Assessment = (Get-HCSResourceName $assessmentId) }
                [void](Add-HCSDataset -DatasetName 'Assessment_AzureVM_AssessedMachines' -Path "$assessmentId/assessedMachines?$api" -Context $ctx)
            }

            # Azure VMware Solution assessments
            foreach ($assessment in (Add-HCSDataset -DatasetName 'Assessment_AVS' -Path "$groupId/avsAssessments?$api" -Context $groupContext)) {
                $assessmentId = [string](Get-HCSPropertyValue -InputObject $assessment -Name 'id')
                if (-not $assessmentId) { continue }
                $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Group = $groupName; Assessment = (Get-HCSResourceName $assessmentId) }
                [void](Add-HCSDataset -DatasetName 'Assessment_AVS_AssessedMachines' -Path "$assessmentId/avsAssessedMachines?$api" -Context $ctx)
            }

            # SQL assessments
            foreach ($assessment in (Add-HCSDataset -DatasetName 'Assessment_SQL' -Path "$groupId/sqlAssessments?$api" -Context $groupContext)) {
                $assessmentId = [string](Get-HCSPropertyValue -InputObject $assessment -Name 'id')
                if (-not $assessmentId) { continue }
                $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Group = $groupName; Assessment = (Get-HCSResourceName $assessmentId) }
                [void](Add-HCSDataset -DatasetName 'Assessment_SQL_AssessedMachines' -Path "$assessmentId/assessedSqlMachines?$api" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_SQL_AssessedInstances' -Path "$assessmentId/assessedSqlInstances?$api" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_SQL_AssessedDatabases' -Path "$assessmentId/assessedSqlDatabases?$api" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_SQL_RecommendedEntities' -Path "$assessmentId/recommendedAssessedEntities?$api" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_SQL_Summaries' -Path "$assessmentId/summaries?$api" -Context $ctx)
            }

            # Web app assessments (preview API)
            foreach ($assessment in (Add-HCSDataset -DatasetName 'Assessment_WebApp' -Path "$groupId/webAppAssessments?$webAppApi" -Context $groupContext)) {
                $assessmentId = [string](Get-HCSPropertyValue -InputObject $assessment -Name 'id')
                if (-not $assessmentId) { continue }
                $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Group = $groupName; Assessment = (Get-HCSResourceName $assessmentId) }
                [void](Add-HCSDataset -DatasetName 'Assessment_WebApp_AssessedWebApps' -Path "$assessmentId/assessedWebApps?$webAppApi" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_WebApp_Summaries' -Path "$assessmentId/summaries?$webAppApi" -Context $ctx)
                [void](Add-HCSDataset -DatasetName 'Assessment_WebApp_ServicePlans' -Path "$assessmentId/webAppServicePlans?$webAppApi" -Context $ctx)
            }
        }

        if ($doAssessments) { Export-HCSProjectAssessmentData -AssessmentProjectId $assessmentProjectId -Project $Project }
        if (-not $doBusinessCases) { continue }

        # Business cases (preview API)
        $businessCases = Add-HCSDataset -DatasetName 'BusinessCase' -Path "$assessmentProjectId/businessCases?$businessCaseApi" -Context $context
        if ($businessCases.Count -gt 0) { Write-HCSLog "Business cases: $($businessCases.Count) found." 'INFO' }
        foreach ($businessCase in $businessCases) {
            $businessCaseId = [string](Get-HCSPropertyValue -InputObject $businessCase -Name 'id')
            if (-not $businessCaseId) { continue }
            $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; BusinessCase = (Get-HCSResourceName $businessCaseId) }
            [void](Add-HCSDataset -DatasetName 'BusinessCase_EvaluatedMachines' -Path "$businessCaseId/evaluatedMachines?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_EvaluatedAvsMachines' -Path "$businessCaseId/evaluatedAvsMachines?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_EvaluatedSqlEntities' -Path "$businessCaseId/evaluatedSqlEntities?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_EvaluatedWebApps' -Path "$businessCaseId/evaluatedWebApps?$businessCaseApi" -Context $ctx)
            # Summaries hold the totals shown on the business case overview in the portal.
            [void](Add-HCSDataset -DatasetName 'BusinessCase_OverviewSummaries' -Path "$businessCaseId/overviewSummaries?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_IaasSummaries' -Path "$businessCaseId/iaasSummaries?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_PaasSummaries' -Path "$businessCaseId/paasSummaries?$businessCaseApi" -Context $ctx)
            [void](Add-HCSDataset -DatasetName 'BusinessCase_AvsSummaries' -Path "$businessCaseId/avsSummaries?$businessCaseApi" -Context $ctx)
        }
    }
}

function Export-HCSProjectAssessmentData {
    # Exports every project level assessment type in $ProjectAssessmentTypes, then each
    # assessment's children. A type the project does not use returns 400 or 404 and is
    # recorded as NotAvailable, so older projects export exactly as before.
    param([Parameter(Mandatory)][string]$AssessmentProjectId, [string]$Project)
    $assessmentProjectName = Get-HCSResourceName $AssessmentProjectId
    $context = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName }

    foreach ($type in $ProjectAssessmentTypes) {
        $api = "api-version=$($ApiVersions[$type.Version])"
        $found = Add-HCSDataset -DatasetName $type.Dataset -Path "$AssessmentProjectId/$($type.Path)?$api" -Context $context
        if ($found.Count -gt 0) { Write-HCSLog "$($type.Dataset): $($found.Count) assessments, $($type.Children.Count) calls each." 'INFO' }
        $index = 0
        foreach ($assessment in $found) {
            $index++
            $assessmentId = [string](Get-HCSPropertyValue -InputObject $assessment -Name 'id')
            if (-not $assessmentId) { continue }
            $ctx = [ordered]@{ Project = $Project; AssessmentProject = $assessmentProjectName; Assessment = (Get-HCSResourceName $assessmentId) }
            Write-HCSLog "$($type.Dataset): assessment $index of $($found.Count) '$($ctx.Assessment)'" 'TRACE'
            foreach ($child in $type.Children.Keys) {
                [void](Add-HCSDataset -DatasetName "$($type.Dataset)_$child" -Path "$assessmentId/$($type.Children[$child])?$api" -Context $ctx)
            }
        }
    }
}

function Export-HCSWaveData {
    # Microsoft's own migration planning: waves, the tasks inside them, and the migration
    # entities (workloads) and entity groups (applications) assigned to them. These types
    # exist only at the newer migrateProjects preview versions. A project that does not
    # use waves returns empty lists or NotAvailable.
    param([Parameter(Mandatory)][string]$ProjectId, [string]$Project)
    $api = "api-version=$($ApiVersions.MigrateProjectWaves)"
    $context = [ordered]@{ Project = $Project }
    Write-HCSLog 'Waves and migration entities' 'HEADER'
    [void](Add-HCSDataset -DatasetName 'Project_Waves' -Path "$ProjectId/waves?$api" -Context $context)
    [void](Add-HCSDataset -DatasetName 'Project_Tasks' -Path "$ProjectId/tasks?$api" -Context $context)
    [void](Add-HCSDataset -DatasetName 'Project_MigrationEntities' -Path "$ProjectId/migrationEntities?$api" -Context $context)
    [void](Add-HCSDataset -DatasetName 'Project_MigrationEntityGroups' -Path "$ProjectId/migrationEntityGroups?$api" -Context $context)
}

function Get-HCSResponseHeader {
    # One header value from an Invoke-AzRestMethod response, or an empty string.
    param($Response, [Parameter(Mandatory)][string]$Name)
    $property = $Response.PSObject.Properties['Headers']
    if (-not $property -or $null -eq $property.Value) { return '' }
    $headers = $property.Value
    if ($headers -is [System.Net.Http.Headers.HttpHeaders]) {
        $values = $null
        if ($headers.TryGetValues($Name, [ref]$values)) { return [string]($values | Select-Object -First 1) }
        return ''
    }
    if ($headers -is [System.Collections.IDictionary]) {
        foreach ($key in $headers.Keys) {
            if ([string]$key -ieq $Name) { return [string](@($headers[$key])[0]) }
        }
    }
    return ''
}

function Invoke-HCSArmPost {
    <#
        The only call in this script that is not a GET. It starts the dependency map export,
        an action that reads data and changes nothing in the project. It takes only a map ID
        and appliance names and builds the path and body itself, so no other POST can be sent
        through it, whatever the caller passes.
    #>
    param([Parameter(Mandatory)][string]$MapId, [Parameter(Mandatory)][string[]]$ApplianceName)
    # Every segment is checked, so a crafted ID cannot carry dot segments, encoded separators or a query.
    if ($MapId -notmatch '(?i)^/subscriptions/[0-9a-f\-]{36}/resourceGroups/(?!\.+/)[A-Za-z0-9_\-\.\(\)]{1,90}/providers/Microsoft\.DependencyMap/maps/(?!\.+$)[A-Za-z0-9_\-\.]{1,260}$') {
        throw 'Invoke-HCSArmPost only starts the dependency map export.'
    }
    $path = "$MapId/exportDependencies?api-version=$($ApiVersions.DependencyMap)"
    $body = ConvertTo-Json -InputObject ([ordered]@{ applianceNameList = @($ApplianceName) }) -Depth 5 -Compress
    $response = Invoke-AzRestMethod -Path $path -Method POST -Payload $body
    $status = [int]$response.StatusCode
    if ($status -ge 200 -and $status -lt 300) { return $response }
    $detail = [string]$response.Content
    try {
        $errorBody = $response.Content | ConvertFrom-Json -Depth 20
        if ($errorBody.PSObject.Properties['error']) { $detail = "$($errorBody.error.code): $($errorBody.error.message)" }
    } catch { Write-HCSLog 'Error response body was not JSON.' 'DEBUG' }
    if ($detail -and $detail.Length -gt 400) { $detail = $detail.Substring(0, 400) + '...' }
    $exception = [System.Exception]::new("HTTP $status $detail")
    $exception.Data['StatusCode'] = $status
    throw $exception
}

function Get-HCSOperationAddress {
    # Validates an operation address from a response header before it is followed. The sign in
    # token goes with every request to it, so only Azure Resource Manager is accepted: a path
    # on the current host, or an https address on an Azure management host.
    param([AllowEmptyString()][string]$Address)
    if (-not $Address) { return '' }
    $onAzure = $Address -match '(?i)^/subscriptions/' -or $Address -match '(?i)^https://management\.(azure\.com|usgovcloudapi\.net|chinacloudapi\.cn)/'
    # Dot segments, backslashes and encoded separators in the path could make the address resolve somewhere other than
    # the prefix checked above. The query string is left alone, since Azure's tokens there can contain encoded characters.
    $pathPart = ($Address -split '\?', 2)[0]
    if ($onAzure -and $pathPart -notmatch '(?i)(^|/)\.{1,2}(/|$)|\\|%2f|%5c' -and $Address -notmatch '\s') { return $Address }
    throw 'Azure returned an operation address that is not on an Azure management host, so it was not followed.'
}

function Wait-HCSOperation {
    # Polls an Azure long running operation with GET until it succeeds, and returns its body.
    param([Parameter(Mandatory)][string]$StatusUri, [int]$TimeoutSeconds = 900, [int]$IntervalSeconds = 10)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $operation = Invoke-HCSArmRequest -Path $StatusUri
        $state = [string](Get-HCSPropertyValue -InputObject $operation -Name 'status')
        if ($state -eq 'Succeeded') { return $operation }
        # The final result fetched from a Location address is the export itself and has no status.
        if (-not $state -and (Get-HCSPropertyValue -InputObject $operation -Name 'properties.exportedDataSasUri')) { return $operation }
        if ($state -in @('Failed', 'Canceled', 'Cancelled')) {
            $reason = [string](Get-HCSPropertyValue -InputObject $operation -Name 'error.message')
            throw "The export $($state.ToLower()). $reason".Trim()
        }
        if ((Get-Date) -ge $deadline) { throw "The export did not finish within $TimeoutSeconds seconds (last status '$state')." }
        Start-Sleep -Seconds $IntervalSeconds
    }
}

function Save-HCSExportFile {
    # Downloads the exported file from the temporary link Azure returns. The link carries its
    # own access signature, so it is fetched without the Azure sign in, only from Azure blob
    # storage, without following redirects, and never written to a log.
    param([Parameter(Mandatory)][string]$Link, [Parameter(Mandatory)][string]$Path)
    if ($Link -notmatch '(?i)^https://[a-z0-9\-]+\.blob\.core\.(windows\.net|usgovcloudapi\.net|chinacloudapi\.cn)/') {
        throw 'Azure returned a download link that is not an Azure blob storage address, so it was not used.'
    }
    # Redirects are off so the download cannot leave Azure blob storage. The file is written
    # beside its final name and moved into place only when the whole download worked.
    $partial = "$Path.partial"
    try {
        Invoke-WebRequest -Uri $Link -OutFile $partial -MaximumRedirection 0 -TimeoutSec 600 -ErrorAction Stop
        Move-Item -Path $partial -Destination $Path -Force
    } finally {
        Remove-Item -Path $partial -Force -ErrorAction SilentlyContinue
    }
}

function Export-HCSDependencyData {
    <#
        Opt in. Starts Microsoft's dependency map export for each dependency map linked to
        the project, waits for it, and saves the file Microsoft produces exactly as it comes.
        The file is not parsed, so it is the same CSV the portal's Export dependencies gives.
        Nothing here has been run against a real project yet: the request and result shapes
        follow Microsoft's published SDK models for api-version 2025-07-01-preview. Any
        failure is recorded as a dataset error and never stops the run.
    #>
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ResourceIds,
        [Parameter(Mandatory)][string]$OutputFolder,
        [string]$Project,
        [string]$Subscription = '',
        [string]$ResourceGroup = '',
        [int]$TimeoutSeconds = 900
    )
    $api = "api-version=$($ApiVersions.DependencyMap)"
    $context = [ordered]@{ Project = $Project }
    Write-HCSLog 'Dependencies (this run sends one POST per dependency map to start the export)' 'HEADER'

    $mapIds = @($ResourceIds | Where-Object { $_ -match '(?i)/providers/Microsoft\.DependencyMap/maps/[^/]+$' })
    if ($mapIds.Count -gt 0) {
        foreach ($mapId in $mapIds) { [void](Add-HCSDataset -DatasetName 'Dependencies_Maps' -Path "$($mapId)?$api" -Context $context) }
    } elseif ($Subscription -and $ResourceGroup) {
        $listed = Add-HCSDataset -DatasetName 'Dependencies_Maps' -Path "/subscriptions/$Subscription/resourceGroups/$ResourceGroup/providers/Microsoft.DependencyMap/maps?$api" -Context $context
        $mapIds = @($listed | ForEach-Object { [string](Get-HCSPropertyValue -InputObject $_ -Name 'id') } | Where-Object { $_ -match '(?i)/providers/Microsoft\.DependencyMap/maps/[^/]+$' })
    }
    foreach ($mapId in $mapIds) {
        [void](Add-HCSDataset -DatasetName 'Dependencies_DiscoverySources' -Path "$mapId/discoverySources?$api" -Context ([ordered]@{ Project = $Project; Map = (Get-HCSResourceName $mapId) }))
    }

    $appliances = @($ResourceIds | Where-Object { $_ -match '(?i)/providers/Microsoft\.OffAzure/(VMwareSites|HyperVSites|ServerSites)/' } |
        ForEach-Object { Get-HCSResourceName $_ } | Sort-Object -Unique)
    if ($mapIds.Count -eq 0 -or $appliances.Count -eq 0) {
        $why = if ($mapIds.Count -eq 0) { 'No dependency map was found for this project, so agentless dependency analysis is not set up or is not on the new dependency map.' }
               else { 'No discovery appliance sites are linked to the project, so there is nothing to export dependencies for.' }
        Write-HCSLog "Dependencies: $why" 'WARN'
        Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset 'Dependencies_Export' -Source 'dependency map' -Records 0 -Status 'NotAvailable' -Message $why)
        return
    }

    foreach ($mapId in $mapIds) {
        $mapName = Get-HCSResourceName $mapId
        $source = "$mapId/exportDependencies"
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        $status = 'OK'
        $message = ''
        $action = ''
        try {
            $response = Invoke-HCSArmPost -MapId $mapId -ApplianceName $appliances
            Write-HCSLog "Dependencies: export started for map '$mapName' ($($appliances.Count) appliances). Waiting for it to finish." 'INFO'
            $asyncUri = Get-HCSOperationAddress -Address (Get-HCSResponseHeader -Response $response -Name 'Azure-AsyncOperation')
            $locationUri = Get-HCSOperationAddress -Address (Get-HCSResponseHeader -Response $response -Name 'Location')
            $statusUri = if ($asyncUri) { $asyncUri } else { $locationUri }
            $result = $null
            if ($statusUri) {
                $result = Wait-HCSOperation -StatusUri $statusUri -TimeoutSeconds $TimeoutSeconds
            } elseif (-not [string]::IsNullOrWhiteSpace($response.Content)) {
                $result = $response.Content | ConvertFrom-Json -Depth 100
            }
            $link = [string](Get-HCSPropertyValue -InputObject $result -Name 'properties.exportedDataSasUri')
            if (-not $link -and $asyncUri -and $locationUri) {
                # The status document may carry only the outcome; the file's link is in the final result.
                $final = Invoke-HCSArmRequest -Path $locationUri
                $link = [string](Get-HCSPropertyValue -InputObject $final -Name 'properties.exportedDataSasUri')
                if (-not $link) { $result = $final }
            }
            if (-not $link) {
                $code = [string](Get-HCSPropertyValue -InputObject $result -Name 'properties.statusCode')
                throw "The export finished but returned no file$(if ($code) { " (status code $code)" }). There may be no dependency data in the time range."
            }
            $blobName = [System.IO.Path]::GetFileName(([uri]$link).AbsolutePath)
            $extension = [System.IO.Path]::GetExtension($blobName)
            if ($extension -notmatch '^\.[A-Za-z0-9]{1,5}$') { $extension = '.zip' }
            $folder = Join-Path $OutputFolder 'dependencies'
            New-Item -ItemType Directory -Path $folder -Force | Out-Null
            # A short hash of the full map ID keeps maps that share a name, or that sanitize to the same name, apart.
            $hasher = [System.Security.Cryptography.SHA256]::Create()
            try { $mapHash = $hasher.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($mapId.ToLowerInvariant())) } finally { $hasher.Dispose() }
            $mapKey = ([System.BitConverter]::ToString($mapHash) -replace '-', '').Substring(0, 12).ToLowerInvariant()
            $fileName = "$($mapName -replace '[^\w\-]', '_')-$mapKey-dependencies$extension"
            Save-HCSExportFile -Link $link -Path (Join-Path $folder $fileName)
            $size = (Get-Item -Path (Join-Path $folder $fileName)).Length
            $message = "Saved dependencies/$fileName ($([math]::Round($size / 1KB, 1)) KB), as Microsoft produced it."
            Write-HCSLog "Dependencies: $message" 'PASS'
        } catch {
            $statusCode = if ($_.Exception.Data.Contains('StatusCode')) { [int]$_.Exception.Data['StatusCode'] } else { 0 }
            $message = ConvertTo-HCSSafeMessage -Message ($_.Exception.Message -replace 'https://\S+', '[link removed]')
            if ($statusCode -eq 403) {
                $status = 'AccessDenied'
                $action = Get-HCSDeniedAction -Message $message
                Write-HCSLog "Dependencies: access denied for map '$mapName' ($(if ($action) { "needs $action" } else { 'Azure did not name the permission' }))." 'WARN'
            } elseif ($statusCode -in @(400, 404)) {
                $status = 'NotAvailable'
                Write-HCSLog "Dependencies: export not available for map '$mapName' ($message)." 'WARN'
            } else {
                $status = 'Error'
                Write-HCSLog "Dependencies: export failed for map '$mapName': $message" 'WARN'
            }
        }
        $timer.Stop()
        Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset 'Dependencies_Export' -Source $source -Records 0 -Status $status `
            -Message $message -Seconds $timer.Elapsed.TotalSeconds -Action $action)
    }
}

function Export-HCSMigrationData {
    param([Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ResourceIds, [string]$Project)
    foreach ($vaultId in $ResourceIds | Where-Object { $_ -match '/providers/Microsoft\.RecoveryServices/vaults/' }) {
        $vaultName = Get-HCSResourceName $vaultId
        Write-HCSLog "Migration: Recovery Services vault '$vaultName'" 'HEADER'
        $api = "api-version=$($ApiVersions.RecoveryServices)"
        $context = [ordered]@{ Project = $Project; Vault = $vaultName }
        [void](Add-HCSDataset -DatasetName 'Migration_ReplicationMigrationItems' -Path "$vaultId/replicationMigrationItems?$api" -Context $context)
        [void](Add-HCSDataset -DatasetName 'Migration_ReplicationProtectedItems' -Path "$vaultId/replicationProtectedItems?$api" -Context $context)
        [void](Add-HCSDataset -DatasetName 'Migration_ReplicationJobs' -Path "$vaultId/replicationJobs?$api" -Context $context)
    }
    foreach ($vaultId in $ResourceIds | Where-Object { $_ -match '/providers/Microsoft\.DataReplication/replicationVaults/' }) {
        $vaultName = Get-HCSResourceName $vaultId
        Write-HCSLog "Migration: replication vault '$vaultName'" 'HEADER'
        $api = "api-version=$($ApiVersions.DataReplication)"
        $context = [ordered]@{ Project = $Project; Vault = $vaultName }
        [void](Add-HCSDataset -DatasetName 'Migration_DataReplication_ProtectedItems' -Path "$vaultId/protectedItems?$api" -Context $context)
        [void](Add-HCSDataset -DatasetName 'Migration_DataReplication_Jobs' -Path "$vaultId/jobs?$api" -Context $context)
    }
}

function Get-HCSGraphErrorText {
    # Search-AzGraph errors carry the useful detail (code, message, inner details) in the
    # exception body, while the exception message is only "invalid status code 'BadRequest'".
    param([Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord)
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add($ErrorRecord.Exception.Message)
    $bodyProperty = $ErrorRecord.Exception.PSObject.Properties['Body']
    $errorObject = if ($bodyProperty -and $bodyProperty.Value) { Get-HCSPropertyValue -InputObject $bodyProperty.Value -Name 'Error' }
    if ($errorObject) {
        $code = Get-HCSPropertyValue -InputObject $errorObject -Name 'Code'
        $text = Get-HCSPropertyValue -InputObject $errorObject -Name 'Message'
        if ($code -or $text) { $parts.Add("$code $text".Trim()) }
        foreach ($detail in @(Get-HCSPropertyValue -InputObject $errorObject -Name 'Details')) {
            if ($null -eq $detail) { continue }
            $detailCode = Get-HCSPropertyValue -InputObject $detail -Name 'Code'
            $detailText = Get-HCSPropertyValue -InputObject $detail -Name 'Message'
            if ($detailCode -or $detailText) { $parts.Add("$detailCode $detailText".Trim()) }
        }
    }
    return ($parts -join ' | ')
}

function Invoke-HCSGraphPage {
    # Reads one Resource Graph page. A BadRequest part way through a long query is retried
    # with smaller pages (1000, 500, 100), since a page of large records can exceed the
    # response size limit. Throttling and server errors are retried with a short wait.
    # Without -Subscription the query covers every subscription the identity can see.
    param([Parameter(Mandatory)][string]$Query, [string]$Subscription = '', [string]$SkipToken)
    $pageSizes = @(1000, 500, 100)
    $sizeIndex = 0
    $transientRetries = 0
    while ($true) {
        $graphParams = @{ Query = $Query; First = $pageSizes[$sizeIndex]; ErrorAction = 'Stop' }
        if ($Subscription) { $graphParams['Subscription'] = $Subscription }
        if ($SkipToken) { $graphParams['SkipToken'] = $SkipToken }
        try {
            return Search-AzGraph @graphParams
        } catch {
            $text = Get-HCSGraphErrorText -ErrorRecord $_
            if ($text -match 'BadRequest' -and $sizeIndex -lt $pageSizes.Count - 1) {
                $sizeIndex++
                Write-HCSLog "Resource Graph page failed ($text). Retrying with $($pageSizes[$sizeIndex]) records per page." 'WARN'
            } elseif ($text -match 'TooManyRequests|RateLimiting|InternalServerError|ServiceUnavailable|GatewayTimeout' -and $transientRetries -lt 3) {
                $transientRetries++
                Write-HCSLog "Resource Graph page failed ($text). Waiting before retry $transientRetries of 3." 'WARN'
                Start-Sleep -Seconds (5 * $transientRetries)
            } else {
                throw
            }
        }
    }
}

function Export-HCSResourceGraphData {
    param([Parameter(Mandatory)][string]$Subscription, [Parameter(Mandatory)][string]$ResourceGroup, [string]$Project)
    Write-HCSLog 'Resource Graph: querying MigrateResources table...' 'HEADER'
    $query = "migrateresources | where subscriptionId =~ '$Subscription' and resourceGroup =~ '$ResourceGroup'"
    # Each page is stored as it arrives, so large projects never hold every row at once.
    $context = [ordered]@{ Project = $Project }
    $types = [System.Collections.Generic.HashSet[string]]::new()
    $total = 0
    $pages = 0
    try {
        $skipToken = $null
        do {
            $result = Invoke-HCSGraphPage -Query $query -Subscription $Subscription -SkipToken $skipToken
            $pages++
            $page = @(if ($result.PSObject.Properties['Data']) { $result.Data } else { $result }) | Where-Object { $null -ne $_ }
            foreach ($typeGroup in ($page | Group-Object -Property { [string](Get-HCSPropertyValue -InputObject $_ -Name 'type') })) {
                $typeTail = (($typeGroup.Name -replace '^microsoft\.offazure/', '') -replace '^microsoft\.migrate/', '') -replace '/', '_'
                if (-not $typeTail) { $typeTail = 'unknown' }
                [void]$types.Add($typeTail)
                Add-HCSDatasetRecord -DatasetName "ResourceGraph_$typeTail" -Items @($typeGroup.Group) -Source "migrateresources type '$($typeGroup.Name)'" -Context $context
            }
            $total += @($page).Count
            if ($pages % 10 -eq 0) { Write-HCSLog "Resource Graph: $total records so far ($pages pages)." 'TRACE' }
            $skipToken = if ($result.PSObject.Properties['SkipToken']) { $result.SkipToken } else { $null }
        } while ($skipToken)
    } catch {
        $reason = ConvertTo-HCSSafeMessage -Message (Get-HCSGraphErrorText -ErrorRecord $_)
        if ($reason -match 'Forbidden|AuthorizationFailed') {
            $action = 'Microsoft.ResourceGraph/resources/read'
            $reason = "Resource Graph refused the query. The identity needs Reader on the resource group, which includes $action. $reason"
            Write-HCSLog "Resource Graph: access denied after $total records. $reason" 'WARN'
            Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset 'ResourceGraph' -Source 'migrateresources' -Records 0 -Status 'AccessDenied' -Message $reason -Pages $pages -Action $action)
        } else {
            Write-HCSLog "Resource Graph query failed after $total records: $reason" 'WARN'
            Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset 'ResourceGraph' -Source 'migrateresources' -Records 0 -Status 'Error' -Message $reason -Pages $pages)
        }
        # The per type datasets already written hold only the pages read so far, for example
        # when a PIM activation expires part way. An Error row next to their OK rows makes
        # _Summary.csv show them as Partial.
        foreach ($typeTail in $types) {
            Add-HCSCallLogRow -Row (ConvertTo-HCSCallLogRow -Dataset "ResourceGraph_$typeTail" -Source 'migrateresources' -Records 0 -Status 'Error' `
                -Message "Incomplete: the Resource Graph query stopped after $total records. $reason")
        }
        return
    }
    Write-HCSLog "Resource Graph: $total records across $($types.Count) types." 'PASS'
}

# Dot-sourcing loads the functions and settings without running the export. The unit tests
# in tests/manifest use this; running the script normally is unaffected.
if ($MyInvocation.InvocationName -eq '.') { return }

# === Main ===

Write-HCSLog 'Azure Catalyst project export' 'HEADER'

# Modules
foreach ($moduleName in @('Az.Accounts', 'Az.Resources')) { Install-HCSModuleIfMissing -Name $moduleName }

# Config file (optional)
$configRequested = -not [string]::IsNullOrWhiteSpace($ConfigPath)
$resolvedConfigPath = if ($configRequested) { $ConfigPath } else { $DefaultConfigPath }
$script:config = Import-HCSConfig -Path $resolvedConfigPath -WasRequested $configRequested

# What to export
$areas = Resolve-HCSExportArea `
    -Include (Get-HCSListSetting -ParameterValue $Include -ConfigKey 'include_areas' -EnvVarName 'WAGONMASTER_INCLUDE_AREAS') `
    -Exclude (Get-HCSListSetting -ParameterValue $Exclude -ConfigKey 'exclude_areas' -EnvVarName 'WAGONMASTER_EXCLUDE_AREAS') `
    -IncludeSoftwareInventory:$IncludeSoftwareInventory -IncludeDependencies:$IncludeDependencies -SkipMigrationStatus:$SkipMigrationStatus -SkipResourceGraph:$SkipResourceGraph
Write-HCSLog "Areas to export: $($areas -join ', ')" 'INFO'
if ($areas -contains 'ResourceGraph') { Install-HCSModuleIfMissing -Name 'Az.ResourceGraph' }

# Sign-in method decides whether prompting is allowed
$script:canPrompt = (-not $NonInteractive) -and (Test-HCSInteractiveHost)
$authMethodValue = Resolve-HCSSetting -Name 'AuthMethod' -ParameterValue $AuthMethod -ConfigKey 'auth_method' -EnvVarName 'WAGONMASTER_AUTH_METHOD' -Optional
if (-not $authMethodValue) {
    if (-not $script:canPrompt) {
        throw "Missing required value 'AuthMethod'. Use -AuthMethod, config key 'auth_method', or environment variable 'WAGONMASTER_AUTH_METHOD' (Interactive, ManagedIdentity, ServicePrincipal)."
    }
    $authMethodValue = Select-HCSFromList -Title 'How do you want to sign in to Azure?' -Items @('Interactive', 'ManagedIdentity', 'ServicePrincipal') -Label { param($item) $item }
}
$validMethods = @('Interactive', 'ManagedIdentity', 'ServicePrincipal')
$authMethodValue = $validMethods | Where-Object { $_ -eq $authMethodValue } | Select-Object -First 1
if (-not $authMethodValue) { throw "AuthMethod must be one of: $($validMethods -join ', ')." }
if (-not $script:canPrompt) {
    Write-HCSLog 'Non-interactive run: prompts are disabled, all values must come from parameters, config or environment.' 'INFO'
}

# Sign-in values
$isServicePrincipal = $authMethodValue -eq 'ServicePrincipal'
$tenantPrompt = if ($isServicePrincipal) { 'Tenant ID of the service principal' } else { '' }
$tenantIdValue = Resolve-HCSSetting -Name 'TenantId' -ParameterValue $TenantId -ConfigKey 'tenant_id' -EnvVarName 'AZURE_TENANT_ID' -PromptText $tenantPrompt -Optional:(-not $isServicePrincipal)
$clientIdValue = ''
$clientSecretValue = $null
$thumbprintValue = ''
$miClientIdValue = ''
switch ($authMethodValue) {
    'ServicePrincipal' {
        $clientIdValue   = Resolve-HCSSetting -Name 'ClientId' -ParameterValue $ClientId -ConfigKey 'client_id' -EnvVarName 'AZURE_CLIENT_ID' -PromptText 'Application (client) ID of the service principal'
        $thumbprintValue = Resolve-HCSSetting -Name 'CertificateThumbprint' -ParameterValue $CertificateThumbprint -ConfigKey 'certificate_thumbprint' -EnvVarName 'AZURE_CLIENT_CERTIFICATE_THUMBPRINT' -Optional
        if (-not $thumbprintValue) {
            if ($ClientSecret) {
                $clientSecretValue = $ClientSecret
            } elseif (-not [string]::IsNullOrWhiteSpace($env:AZURE_CLIENT_SECRET)) {
                $clientSecretValue = ConvertTo-SecureString -String $env:AZURE_CLIENT_SECRET -AsPlainText -Force
            } elseif ($script:canPrompt) {
                $clientSecretValue = Read-Host -Prompt "Client secret for service principal '$clientIdValue'" -AsSecureString
            } else {
                throw "Service principal sign-in needs -ClientSecret, the AZURE_CLIENT_SECRET environment variable, or a certificate thumbprint (-CertificateThumbprint / AZURE_CLIENT_CERTIFICATE_THUMBPRINT)."
            }
        }
    }
    'ManagedIdentity' {
        $miClientIdValue = Resolve-HCSSetting -Name 'ManagedIdentityClientId' -ParameterValue $ManagedIdentityClientId -ConfigKey 'managed_identity_client_id' -EnvVarName 'WAGONMASTER_MI_CLIENT_ID' -Optional
    }
}

# Subscription (if already known, it is passed to sign-in so Az does not show its own picker)
$subscriptionIdValue = Resolve-HCSSetting -Name 'SubscriptionId' -ParameterValue $SubscriptionId -ConfigKey 'subscription_id' -EnvVarName 'AZURE_SUBSCRIPTION_ID' -Optional
if ($subscriptionIdValue -and $subscriptionIdValue -notmatch '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$') {
    throw "SubscriptionId '$subscriptionIdValue' is not a valid subscription GUID."
}

Connect-HCSAzure -Method $authMethodValue -Tenant $tenantIdValue -AppId $clientIdValue -Secret $clientSecretValue `
    -Thumbprint $thumbprintValue -IdentityClientId $miClientIdValue -Subscription $subscriptionIdValue -DeviceCode:$UseDeviceCode

$resourceGroupValue = Resolve-HCSSetting -Name 'ResourceGroupName' -ParameterValue $ResourceGroupName -ConfigKey 'resource_group_name' -EnvVarName 'WAGONMASTER_RESOURCE_GROUP' -Optional
$projectNameValue   = Resolve-HCSSetting -Name 'ProjectName' -ParameterValue $ProjectName -ConfigKey 'project_name' -EnvVarName 'WAGONMASTER_PROJECT_NAME' -Optional

# Find the project: one Resource Graph query across every subscription the identity can see.
if ($ListProjects -or -not ($subscriptionIdValue -and $resourceGroupValue -and $projectNameValue)) {
    if ($authMethodValue -eq 'Interactive' -and -not $tenantIdValue -and $script:canPrompt) {
        # An account in several tenants sees only the current tenant's subscriptions, so let it choose.
        $tenants = @(Get-AzTenant -ErrorAction SilentlyContinue | Sort-Object Name)
        if ($tenants.Count -gt 1) {
            $chosenTenant = Select-HCSFromList -Title 'Select the tenant that holds the Azure Catalyst project:' -Items $tenants -Label { param($t) "$($t.Name)  ($($t.Id))" }
            Set-AzContext -Tenant $chosenTenant.Id -ErrorAction Stop | Out-Null
            Write-HCSLog "Tenant: $($chosenTenant.Name)" 'PASS'
        }
    }
    $foundProjects = $null
    try {
        Install-HCSModuleIfMissing -Name 'Az.ResourceGraph'
        $foundProjects = Find-HCSProject -Subscription $subscriptionIdValue -ResourceGroup $resourceGroupValue -Project $projectNameValue
        Write-HCSLog "Resource Graph lists $($foundProjects.Count) Azure Catalyst projects this identity can read." 'INFO'
    } catch {
        if ($ListProjects) { throw }
        Write-HCSLog "Could not search for projects with Resource Graph ($(ConvertTo-HCSSafeMessage -Message $_.Exception.Message)). Falling back to choosing a subscription first." 'WARN'
    }

    if ($ListProjects) {
        Write-Host ''
        if ($foundProjects.Count -eq 0) {
            Write-HCSLog 'No Azure Catalyst projects found. The identity needs Reader on the resource group that holds a project.' 'WARN'
        } else {
            $foundProjects | Format-Table Name, SubscriptionName, ResourceGroup, Location, SubscriptionId -AutoSize | Out-String -Width 250 | Write-Host
        }
        $listFolder = Resolve-HCSSetting -Name 'OutputPath' -ParameterValue $OutputPath -ConfigKey 'output_path' -EnvVarName 'WAGONMASTER_OUTPUT_PATH' -Optional
        if ($listFolder -and $foundProjects.Count -gt 0) {
            $listFolder = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($listFolder)
            if (-not (Test-Path -Path $listFolder)) { New-Item -ItemType Directory -Path $listFolder -Force | Out-Null }
            $listPath = Join-Path $listFolder "projects-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
            $foundProjects | Export-Csv -Path $listPath -Encoding utf8BOM
            Write-HCSLog "Project list written to '$listPath'." 'PASS'
        }
        return
    }

    if ($null -ne $foundProjects) {
        $filter = (@(
            if ($subscriptionIdValue) { " in subscription '$subscriptionIdValue'" }
            if ($resourceGroupValue) { " in resource group '$resourceGroupValue'" }
            if ($projectNameValue) { " named '$projectNameValue'" }
        ) -join '')
        $chosenProject = Select-HCSProject -Projects $foundProjects -CanPrompt:$script:canPrompt -Filter $filter
        $subscriptionIdValue = $chosenProject.SubscriptionId
        $resourceGroupValue = $chosenProject.ResourceGroup
        $projectNameValue = $chosenProject.Name
    }
}

# Fallback when Resource Graph could not be searched: pick a subscription, then a project in it.
if (-not $subscriptionIdValue) {
    $subscriptionParams = @{ ErrorAction = 'Stop' }
    if ($tenantIdValue) { $subscriptionParams['TenantId'] = $tenantIdValue }
    $subscriptions = @(Get-AzSubscription @subscriptionParams | Where-Object { $_.State -eq 'Enabled' } | Sort-Object Name)
    if ($subscriptions.Count -eq 0) { throw 'The signed-in account cannot see any enabled subscriptions.' }
    if ($subscriptions.Count -eq 1) {
        $subscriptionIdValue = $subscriptions[0].Id
    } elseif ($script:canPrompt) {
        $chosen = Select-HCSFromList -Title 'Select the subscription that holds the Azure Catalyst project:' -Items $subscriptions -Label { param($s) "$($s.Name)  ($($s.Id))" }
        $subscriptionIdValue = $chosen.Id
    } else {
        throw "Missing required value 'SubscriptionId'. Use -SubscriptionId, config key 'subscription_id', or environment variable 'AZURE_SUBSCRIPTION_ID'."
    }
}
try {
    Set-AzContext -Subscription $subscriptionIdValue -ErrorAction Stop | Out-Null
} catch {
    Write-HCSLog "Cannot switch to subscription '$subscriptionIdValue': $($_.Exception.Message)" 'FAIL'
    throw
}
Write-HCSLog "Subscription: $subscriptionIdValue" 'PASS'

# Resource group and project, when the Resource Graph search above did not settle them
if (-not ($resourceGroupValue -and $projectNameValue)) {
    $projectQuery = @{ ResourceType = 'Microsoft.Migrate/migrateProjects'; ErrorAction = 'Stop' }
    if ($resourceGroupValue) { $projectQuery['ResourceGroupName'] = $resourceGroupValue }
    $projects = @(Get-AzResource @projectQuery | Sort-Object ResourceGroupName, Name)
    if ($projectNameValue) { $projects = @($projects | Where-Object { $_.Name -eq $projectNameValue }) }
    if ($projects.Count -eq 0) {
        throw "No Azure Catalyst project found in subscription '$subscriptionIdValue'$(if ($resourceGroupValue) { " resource group '$resourceGroupValue'" })$(if ($projectNameValue) { " named '$projectNameValue'" })."
    }
    if ($projects.Count -gt 1 -and -not $script:canPrompt) {
        throw "Found $($projects.Count) Azure Catalyst projects. Set -ProjectName and -ResourceGroupName (or config/environment values) to choose one."
    }
    $chosenProject = Select-HCSFromList -Title 'Select the Azure Catalyst project:' -Items $projects -Label { param($p) "$($p.Name)  (resource group: $($p.ResourceGroupName))" }
    $resourceGroupValue = $chosenProject.ResourceGroupName
    $projectNameValue = $chosenProject.Name
}
# These values go into REST paths and a Resource Graph query, so reject anything unexpected.
if ($resourceGroupValue -notmatch '^[\w\-\.\(\)]{1,90}$') { throw "ResourceGroupName '$resourceGroupValue' contains characters that are not valid in a resource group name." }
if ($projectNameValue -notmatch '^[\w\-\.]{1,260}$') { throw "ProjectName '$projectNameValue' contains characters that are not valid in a project name." }
Write-HCSLog "Project: $projectNameValue (resource group: $resourceGroupValue)" 'PASS'

$outputRoot = Resolve-HCSSetting -Name 'OutputPath' -ParameterValue $OutputPath -ConfigKey 'output_path' -EnvVarName 'WAGONMASTER_OUTPUT_PATH' -PromptText 'Output folder' -DefaultValue $DefaultOutputPath

# Read the project and find what is linked to it
$projectId = "/subscriptions/$subscriptionIdValue/resourceGroups/$resourceGroupValue/providers/Microsoft.Migrate/migrateProjects/$projectNameValue"
$projectApi = "api-version=$($ApiVersions.MigrateProject)"
$projectRecords = Add-HCSDataset -DatasetName 'Project' -Path "$($projectId)?$projectApi" -Context ([ordered]@{ Project = $projectNameValue })
if ($projectRecords.Count -eq 0) {
    $reason = ($script:manifest | Where-Object Dataset -eq 'Project' | Select-Object -Last 1).Message
    throw "Cannot read Azure Catalyst project '$projectNameValue' in resource group '$resourceGroupValue'. Check the names and that this identity has Reader on the resource group. Detail: $reason"
}
$solutions = Add-HCSDataset -DatasetName 'Project_Solutions' -Path "$projectId/solutions?$projectApi" -Context ([ordered]@{ Project = $projectNameValue })
$linkedIds = Get-HCSLinkedResourceId -Solutions @($solutions) -ResourceGroup $resourceGroupValue

if ($DryRun) {
    Write-Host ''
    Write-Host "DRY RUN: areas that would be exported: $($areas -join ', ')" -ForegroundColor Yellow
    Write-Host "DRY RUN: $(@($linkedIds).Count) resources linked to the project:" -ForegroundColor Yellow
    foreach ($group in (Get-HCSExportPlan -ResourceIds @($linkedIds) -Areas $areas -Subscription $subscriptionIdValue -ResourceGroup $resourceGroupValue | Group-Object Handling | Sort-Object Name)) {
        Write-Host "  $($group.Name) ($($group.Count))" -ForegroundColor Yellow
        foreach ($item in $group.Group) { Write-Host "    $($item.Type)  $($item.Name)" -ForegroundColor Yellow }
    }
    if ($areas -contains 'ResourceGraph') { Write-Host "  Resource Graph: one query of the migrateresources table in '$resourceGroupValue'" -ForegroundColor Yellow }
    Write-Host "DRY RUN: output would be written under '$outputRoot'. No data APIs called, no files written." -ForegroundColor Yellow
    Write-HCSLog "Log file: $script:logFile" 'INFO'
    return
}

# Run folder first: export.log and _CallLog.csv fill in live, and each stage's files are
# written as soon as the stage finishes.
$run = Initialize-HCSRunFolder -OutputRoot $outputRoot -Project $projectNameValue
$runFolder = $run.RunFolder

# Collect the chosen areas
Add-HCSSkippedArea -Areas $areas
if ($areas -contains 'Discovery') {
    Export-HCSDiscoveryData -ResourceIds $linkedIds -Project $projectNameValue -IncludeSoftware:($areas -contains 'Software')
    Complete-HCSPendingDataset -Stage 'Discovery'
}
if ($areas -contains 'Assessments' -or $areas -contains 'BusinessCase') {
    Export-HCSAssessmentData -ResourceIds $linkedIds -Project $projectNameValue -Areas $areas
    Complete-HCSPendingDataset -Stage 'Assessments and business cases'
}
if ($areas -contains 'Waves') {
    Export-HCSWaveData -ProjectId $projectId -Project $projectNameValue
    Complete-HCSPendingDataset -Stage 'Waves'
}
if ($areas -contains 'Migration') {
    Export-HCSMigrationData -ResourceIds $linkedIds -Project $projectNameValue
    Complete-HCSPendingDataset -Stage 'Migration status'
}
if ($areas -contains 'Dependencies') {
    Export-HCSDependencyData -ResourceIds $linkedIds -OutputFolder $runFolder -Project $projectNameValue -Subscription $subscriptionIdValue -ResourceGroup $resourceGroupValue
    Complete-HCSPendingDataset -Stage 'Dependencies'
}
if ($areas -contains 'ResourceGraph') {
    Export-HCSResourceGraphData -Subscription $subscriptionIdValue -ResourceGroup $resourceGroupValue -Project $projectNameValue
    Complete-HCSPendingDataset -Stage 'Resource Graph'
}
Complete-HCSPendingDataset
$exported = $run.Written.Count
Remove-Item -Path $run.PartsFolder -Recurse -Force -ErrorAction SilentlyContinue

# Manifest: one row per dataset, so a PM can see what was found at a glance
$summary = @(ConvertTo-HCSSummary -CallLog @($script:manifest))

$summary | Export-Csv -Path (Join-Path $runFolder '_Summary.csv') -Encoding utf8BOM
$script:manifest | Export-Csv -Path (Join-Path $runFolder '_CallLog.csv') -Encoding utf8BOM
[pscustomobject]@{
    ExportedAtUtc   = (Get-Date).ToUniversalTime().ToString('o')
    ScriptVersion   = '1.4.0'
    SubscriptionId  = $subscriptionIdValue
    ResourceGroup   = $resourceGroupValue
    Project         = $projectNameValue
    AuthMethod      = $authMethodValue
    SignedInAs      = (Get-AzContext).Account.Id
    LinkedResources = @($linkedIds | Sort-Object)
    Areas           = @($areas)
    SkippedAreas    = @('Discovery', 'Software', 'Assessments', 'BusinessCase', 'Waves', 'Migration', 'Dependencies', 'ResourceGraph' | Where-Object { $areas -notcontains $_ })
    ApiVersions     = $ApiVersions
    Datasets        = @($summary)
    Notes           = if ($areas -contains 'Dependencies') { 'Dependency data was requested through the preview dependency map API. See the Dependencies_Export rows in _CallLog.csv and the dependencies folder.' } else { 'Agentless dependency data was not requested. Add -IncludeDependencies, or export it from the portal: Manage Dependencies > Export dependencies.' }
} | ConvertTo-Json -Depth 10 | Set-Content -Path (Join-Path $runFolder '_Manifest.json') -Encoding utf8


Write-Host ''
$summary | Where-Object Records -gt 0 | Format-Table Dataset, Records, Status -AutoSize | Out-String | Write-Host
$errorCount = @($summary | Where-Object Status -in 'Error', 'Partial').Count
if ($errorCount -gt 0) {
    Write-HCSLog "$errorCount datasets had errors. See _Summary.csv for details." 'WARN'
}
Write-HCSAccessReport -CallLog @($script:manifest)
Write-HCSLog "Done. $exported datasets exported to '$runFolder'." 'PASS'
if ($areas -notcontains 'Dependencies') {
    Write-HCSLog 'Dependency data was not exported. Add -IncludeDependencies, or export it from the portal (Manage Dependencies > Export dependencies).' 'INFO'
}
