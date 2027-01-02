# Security and access

Script version 1.4.0. Last updated 2026-12-02. [Download this page as a Word document](/downloads/wagonmaster-manifest-security.docx){target="_self"}.

## Summary

Every identity that runs `Export-WagonmasterManifest.ps1` needs one thing: the Azure RBAC **Reader** role on the resource group that holds the Azure Catalyst (formerly Azure Migrate) project. It needs no Microsoft Entra directory role, no Microsoft Graph permission and no admin consent. This is the same for an interactive user, a managed identity and a service principal.

The script makes read (GET) calls to Azure Resource Manager and Azure Resource Graph. It does not touch any data plane: no Key Vault secrets, no storage blobs, no appliance credentials. The one exception is the optional dependency export, which is off unless you pass `-IncludeDependencies`. See [Dependency export (optional)](#dependency-export-optional).

| Resource provider | What is read |
| --- | --- |
| `Microsoft.Migrate` | The project, its solutions, assessment projects, groups, assessments, business cases |
| `Microsoft.OffAzure` | Discovery sites, machines, SQL and web app inventory, software inventory |
| `Microsoft.RecoveryServices`, `Microsoft.DataReplication` | Replication and migration status in linked vaults |
| `Microsoft.Resources` | Subscription list and resource group contents, used only when the project search fails, and the linked resource fallback |
| `Microsoft.ResourceGraph` | The project search across subscriptions and the `migrateresources` query. Resource Graph returns only what the identity can already read, so Reader is enough. |
| `Microsoft.DependencyMap` | Only with `-IncludeDependencies`: the dependency map, its discovery sources, and the export action |

## Required Azure RBAC

Assign Reader at the resource group that holds the Azure Catalyst project, never at the subscription. If a linked Recovery Services vault lives in another resource group, add Reader there too, or run with `-SkipMigrationStatus`.

| Role option | Use it when | Notes |
| --- | --- | --- |
| **Reader** (built in) | Default. Recommended. | Read only on everything in the resource group. Cannot read secrets, keys or blob contents. |
| **Custom role** (below) | Policy forbids broad Reader | Limits reads to Azure Catalyst resource types. Not yet tested against a live project. |
| Azure Migrate Owner, Decide and Plan Expert, Execute Expert | Not for this script | Microsoft kept the Azure Migrate name on these roles after the rename. These [built in roles](https://learn.microsoft.com/azure/migrate/prepare-azure-accounts?view=migrate) allow discovery, assessment creation or migration. That is more than an export needs. |
| Azure Local Migrate Owner, Azure Local Migrate Execute Expert | Not for this script | Built in roles for projects that migrate to Azure Local. They allow project creation, replication and migration. That is more than an export needs. |
| Azure Migrate Service Reader | Not for people | Microsoft grants it to the project's own system assigned managed identity. Do not assign it to the identity that runs Manifest. |
| Migrate Arc Discovery Reader (preview) | Not for this script | Needed on the Arc scope by people who create projects that discover Azure Arc enabled servers. Manifest does not read Arc resources. |

Optional custom role, scoped to the one resource group:

```json
{
  "Name": "Wagonmaster Manifest Reader",
  "Description": "Read only access to Azure Catalyst project data for export.",
  "Actions": [
    "Microsoft.Migrate/migrateProjects/read",
    "Microsoft.Migrate/migrateProjects/*/read",
    "Microsoft.Migrate/assessmentProjects/read",
    "Microsoft.Migrate/assessmentProjects/*/read",
    "Microsoft.OffAzure/*/read",
    "Microsoft.RecoveryServices/vaults/read",
    "Microsoft.RecoveryServices/vaults/*/read",
    "Microsoft.DataReplication/replicationVaults/read",
    "Microsoft.DataReplication/replicationVaults/*/read",
    "Microsoft.Resources/subscriptions/resourceGroups/read",
    "Microsoft.Resources/subscriptions/resourceGroups/resources/read"
  ],
  "NotActions": [],
  "AssignableScopes": [
    "/subscriptions/<subscription-id>/resourceGroups/<azure-migrate-resource-group>"
  ]
}
```

```powershell
New-AzRoleDefinition -InputFile .\wagonmaster-manifest-reader.json
```

`Microsoft.Migrate/migrateProjects/*/read` covers the project's solutions and Microsoft's waves, tasks, migration entities and entity groups. Every action in the role is a read.

Validate a custom role with `-DryRun` and then one full run. Any dataset that the role blocks shows as AccessDenied in `_Summary.csv`, with the permission it lacks in the `MissingPermissions` column. With the custom role, the project search lists only projects the role can read. If it lists nothing, pass `-ResourceGroupName` and `-ProjectName` explicitly.

**Known gap in this role.** Data that comes from Azure Resource Graph (applications, file shares, Oracle, PostgreSQL, MongoDB, MySQL and code scans) is left out without an error when the identity cannot read it, so `_Summary.csv` does not show it as AccessDenied. The role above does not grant those reads. Use Reader until the [corrected role](/manifest/design#least-privilege-role-6) has been tested.

### When access is denied

When Azure refuses a call with HTTP 403, Manifest:

- records the dataset as **AccessDenied**, not Error, with the permission Azure named, such as `Microsoft.Migrate/migrateProjects/waves/read`
- skips the rest of the calls for that dataset under the same resource, such as the same assessment project, recorded as Skipped in `_CallLog.csv`, because Azure would refuse them too. Another site or vault is still tried, since access can differ between resources.
- lists every missing permission once at the end of the run, in the console and in `export.log`
- removes the account name and object ID that Azure puts in its error text before writing it to the log or the summary files

Reader on the resource group covers every permission Manifest needs. If the identity holds Reader through Privileged Identity Management (PIM), the activation must stay active for the whole run. A large project can take over an hour to export, so activate for long enough or the later stages are refused.

## Dependency export (optional)

Reader is enough for every default run. The optional dependency export (`-IncludeDependencies`) needs one more permission, because Microsoft exposes the export as an action, not a read.

| What | Detail |
| --- | --- |
| Extra permission | `Microsoft.DependencyMap/maps/exportDependencies/action` on the dependency map |
| Calls | GET on `Microsoft.DependencyMap/maps` and `maps/discoverySources`, then one POST to `maps/{map}/exportDependencies`, then GET calls on the operation it returns |
| What the POST does | Starts a server side export and returns a temporary link to a file. It reads dependency data and changes nothing in the project. |
| The download | The file comes from a time limited link on Azure blob storage that carries its own signature. Manifest uses it without your sign in, accepts only Azure blob storage addresses, does not follow redirects, and never writes the link to a log or a file. |
| Operation addresses | Manifest follows an operation address from Azure only if it is on an Azure management host, so your sign in token is never sent anywhere else. |
| Where the POST is allowed | One function, `Invoke-HCSArmPost`, builds the request itself from a dependency map ID. A test fails if any other call is not a GET. |

To allow it with least privilege, add these three actions to the custom role above, or make a second role for the identity that runs with `-IncludeDependencies`:

```json
"Microsoft.DependencyMap/maps/read",
"Microsoft.DependencyMap/maps/*/read",
"Microsoft.DependencyMap/maps/exportDependencies/action"
```

This has not been validated against a real project. If Azure names a different permission in an AccessDenied row, use that one and [open an issue](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/issues) so this page can be corrected.

## Access by sign in method

The Azure role is identical for all three methods. What differs is the credential and who can use it.

| | Interactive | Managed identity | Service principal |
| --- | --- | --- | --- |
| Who signs in | A named person | An Azure resource (VM, Automation account, Arc enabled server) | An app registration |
| Azure RBAC | Reader on the project resource group | Reader on the project resource group | Reader on the project resource group |
| Entra directory role | None | None | None |
| Graph or API permissions, admin consent | None | None | None. Leave API permissions empty. |
| Credential | The person's own sign in, with MFA | None to manage. Azure issues tokens to the host. | Certificate (preferred) or client secret |
| Conditional Access | Applies in full | Not applicable | Only with workload identity policies |
| Can it prompt | Yes | No | Only if a person runs it at a console |
| Best for | A PM or engineer running it on demand | Scheduled runs on Azure hosted or Arc enabled compute | Pipelines and hosts outside Azure |

Notes per method:

- **Interactive.** Sign in goes through Microsoft's own Azure PowerShell application, so no app registration is needed. Guest accounts work if they hold the Reader assignment. If Reader is granted through Privileged Identity Management, activate it before the run. `-UseDeviceCode` can be blocked by Conditional Access; use the browser sign in instead.
- **Managed identity.** Works only where the script runs on a resource that has the identity. Anyone who can run code on that host can use the identity, so control who can log on to the VM or edit the runbook.
- **Service principal.** Use only when a managed identity is not possible. The certificate or secret is the whole security boundary, so protect and rotate it.
- **Pipelines with a service connection.** When an Azure PowerShell task has already signed in, run with `-AuthMethod Interactive -NonInteractive`. The script reuses that session and never prompts. The service connection identity needs the same Reader assignment.

## Create the service principal

Create it with a certificate, no secret, no API permissions and one Reader assignment on one resource group. Run these steps in PowerShell 7 on the Windows machine that will run the export, signed in as the account that will run it. The commands have not been run in a test environment yet, so test them once in a non production subscription.

```powershell
$subscriptionId    = '<subscription-id>'
$resourceGroupName = '<azure-migrate-resource-group>'
$displayName       = 'sp-wagonmaster-manifest-prd'
$scope             = "/subscriptions/$subscriptionId/resourceGroups/$resourceGroupName"

Connect-AzAccount -Subscription $subscriptionId

# 1. Certificate. The private key is created on this machine and cannot be exported.
$certificate = New-SelfSignedCertificate -Subject "CN=$displayName" `
    -CertStoreLocation 'Cert:\CurrentUser\My' -KeyExportPolicy NonExportable `
    -KeySpec Signature -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 `
    -NotAfter (Get-Date).AddMonths(6)
$certValue = [Convert]::ToBase64String($certificate.GetRawCertData())

# 2. App registration and service principal. No role and no secret are created.
$servicePrincipal = New-AzADServicePrincipal -DisplayName $displayName -CertValue $certValue `
    -StartDate $certificate.NotBefore -EndDate $certificate.NotAfter

# 3. Reader on the one resource group. Retry while the new identity replicates.
foreach ($attempt in 1..6) {
    try {
        New-AzRoleAssignment -ObjectId $servicePrincipal.Id -RoleDefinitionName 'Reader' `
            -Scope $scope -ErrorAction Stop | Out-Null
        break
    } catch {
        if ($attempt -eq 6) { throw }
        Start-Sleep -Seconds 10
    }
}

# 4. Values the export script needs. None of these is a secret.
[pscustomobject]@{
    TenantId              = (Get-AzContext).Tenant.Id
    ClientId              = $servicePrincipal.AppId
    CertificateThumbprint = $certificate.Thumbprint
}
```

Then run the export:

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod ServicePrincipal -TenantId <tenant-id> `
    -ClientId <client-id> -CertificateThumbprint <thumbprint> `
    -SubscriptionId <subscription-id> -ResourceGroupName <resource-group> -ProjectName <project-name>
```

Rules for this identity:

- Per [Microsoft's guidance](https://learn.microsoft.com/powershell/azure/create-azure-service-principal-azureps), a certificate based service principal gets no default role. Confirm that Reader on the resource group is its only assignment.
- Do not add API permissions, redirect URIs or extra owners. Name two owners so it is not orphaned.
- One certificate per machine. For a second machine, create a certificate there and add it with `New-AzADSpCredential -ObjectId $servicePrincipal.Id -CertValue <value>`.
- If `New-SelfSignedCertificate` fails in PowerShell 7, run step 1 in Windows PowerShell 5.1, or use a certificate from your internal CA.
- If a client secret is unavoidable, create it with `New-AzADSpCredential -ObjectId $servicePrincipal.Id -EndDate (Get-Date).AddDays(90)`, store the value in Key Vault, and pass it only through `AZURE_CLIENT_SECRET` at run time.
- For Azure DevOps or GitHub pipelines, prefer a service connection with workload identity federation, which has no secret at all.

## Create the managed identity

Prefer a managed identity whenever the script runs on Azure compute or an Arc enabled server, because there is no credential to store or rotate. Use a user assigned identity when more than one host runs the export or the host may be rebuilt. Use a system assigned identity for a single dedicated host.

**User assigned** (requires the `Az.ManagedServiceIdentity` module):

```powershell
$scope = '/subscriptions/<subscription-id>/resourceGroups/<azure-migrate-resource-group>'

$identity = New-AzUserAssignedIdentity -ResourceGroupName '<identity-resource-group>' `
    -Name 'id-wagonmaster-manifest-prd-eus-01' -Location '<region>' `
    -Tag @{ Owner = '<owner-email>'; Project = 'wagonmaster'; Environment = 'prd'
            CostCenter = '<cost-center>'; ManagedBy = 'manual' }

# Reader on the one resource group. Retry for a minute if the identity is not found yet.
New-AzRoleAssignment -ObjectId $identity.PrincipalId -RoleDefinitionName 'Reader' -Scope $scope

# Attach to the host that runs the script. Pick one.
$vm = Get-AzVM -ResourceGroupName '<vm-resource-group>' -Name '<vm-name>'
Update-AzVM -ResourceGroupName '<vm-resource-group>' -VM $vm -IdentityType UserAssigned -IdentityId $identity.Id

Set-AzAutomationAccount -ResourceGroupName '<automation-resource-group>' -Name '<automation-account>' `
    -AssignUserIdentity $identity.Id
```

If the VM already has a system assigned identity, use `-IdentityType SystemAssignedUserAssigned` so it is not removed. Run the export with the identity's client ID:

```powershell
.\Export-WagonmasterManifest.ps1 -AuthMethod ManagedIdentity -ManagedIdentityClientId <client-id> `
    -SubscriptionId <subscription-id> -ResourceGroupName <resource-group> -ProjectName <project-name>
```

**System assigned:**

```powershell
$vm = Get-AzVM -ResourceGroupName '<vm-resource-group>' -Name '<vm-name>'
Update-AzVM -ResourceGroupName '<vm-resource-group>' -VM $vm -IdentityType SystemAssigned
$principalId = (Get-AzVM -ResourceGroupName '<vm-resource-group>' -Name '<vm-name>').Identity.PrincipalId
New-AzRoleAssignment -ObjectId $principalId -RoleDefinitionName 'Reader' -Scope $scope
```

Run the export with `-AuthMethod ManagedIdentity` and no client ID. A system assigned identity is deleted with its host, which also removes the access.

The identity name and tags are examples. Use your own naming and tagging standards.

## Rights needed for setup

The person who creates the identity needs more access than the identity itself. Grant these for the setup only.

| Setup task | Minimum right |
| --- | --- |
| Assign Reader to a user, managed identity or service principal | Role Based Access Control Administrator, User Access Administrator or Owner on the project resource group |
| Create the app registration and service principal | No directory role if users may register applications. Otherwise [Application Developer](https://learn.microsoft.com/powershell/azure/create-azure-service-principal-azureps). |
| Create a user assigned managed identity | Managed Identity Contributor on the identity's resource group |
| Attach a user assigned identity to a VM | Virtual Machine Contributor on the VM and Managed Identity Operator on the identity |
| Turn on a system assigned identity | Virtual Machine Contributor on the VM, or Automation Contributor on the Automation account |
| Create the optional custom role | Owner or User Access Administrator on the resource group |

None of these tasks needs Global Administrator or a subscription level Owner.

## Secrets, credentials and lifecycle

The script is built so that no secret has to be written to disk.

- **Client secrets never go in the config file.** The script ignores a `client_secret` key and warns. Use `-ClientSecret` (a SecureString), the `AZURE_CLIENT_SECRET` environment variable, or a certificate.
- **Rotate credentials.** Certificates every 6 months, secrets every 90 days or less. Remove the old credential after the new one works.
- **Sign in scope.** Managed identity and service principal sign in is limited to the current PowerShell process and does not replace the saved Azure context of the person running it. Interactive sign in behaves like a normal `Connect-AzAccount`.
- **Modules.** Missing modules install from the PowerShell Gallery for the current user. On controlled hosts, install approved versions in advance so nothing is downloaded at run time.
- **Tenant, subscription and client IDs are identifiers, not secrets.** Still keep them out of the script and out of the repo. Use the config file, environment variables or parameters.
- **Decommission.** When the migration project closes, remove the role assignment and delete the identity:

```powershell
Remove-AzRoleAssignment -ObjectId <principal-object-id> -RoleDefinitionName 'Reader' -Scope <scope>
Remove-AzADApplication -ApplicationId <client-id>           # service principal
Remove-AzUserAssignedIdentity -ResourceGroupName <rg> -Name <identity-name>   # managed identity
```

## Trailboss needs more than Reader

Nothing on this page changes for Manifest.

[Trailboss Monitor](/trailboss/monitor) is built and not released. It reads Azure only, and needs:

| Role | On | Why |
| --- | --- | --- |
| Reader | The project's resource group, each target resource group and the copy worker's resource group | Replication, jobs, new VMs and script results |
| Storage Blob Data Reader | The Trailboss storage account's containers | Plan, approvals, journal and the controller's time stamp |
| Storage Blob Data Contributor | Its `status` container only | The status file, time stamp and daily export |
| Key Vault Secrets User | The one secret that holds the Teams webhook address | Alerts |

That these are enough is **NOT VERIFIED** on a real project. The webhook address is a secret: anyone who has it can post to the channel.

Trailboss Run is a separate, optional part that will move servers. Its engine, approval script, storage layout, VMware server module and start script are built, not released, and nothing of it has run against Azure. The file module is not built. The storage layout gives these rights on the containers of the Trailboss storage account:

| Who | Rights |
| --- | --- |
| Controller (managed identity) | Read on `plan`, `approvals` and `status`; read and add on `journal` and `evidence`; write on `control` |
| Approvers (group) | Add on `approvals`; read on `plan`, `status`, `control` and `journal` |
| Delivery approvers (group) | Read on `evidence` |
| Plan uploaders (group) | Write on `plan` |
| Operators (group) | Add on `evidence`; read on `control`, `status` and `journal` |

The roles, the calls and what only a live test can prove are on [Trailboss security](/trailboss/security). Outside storage, moving servers needs these. None has been tried, and that they are enough is **NOT VERIFIED**:

- Azure Migrate Execute Expert on the project resource group and the target resource groups of one wave at a time. That role can delete virtual machines and disks
- A custom role to join the target subnets and to check that an address is free
- `Microsoft.Compute/virtualMachines/instanceView/read` on the target resource groups, to read the power state and agent of a moved VM
- Reader on the backup vaults, to find the recovery point of a moved VM
- A custom role for managed Run Command, only where a module needs it. It lets its holder run code inside a virtual machine

Trailboss Plan needs no rights in Azure. The full list is in [Trailboss design, identities and rights](/trailboss/design#identities-and-rights).

### Recommended and not built

The [full Trailboss design](/trailboss/full-design/) would add the rights below. **None of them exists in any template, script or role today**, the owner has not accepted them, and none has been tried. Manifest and Waypoint need nothing new.

| Identity | Rights it would add |
| --- | --- |
| Controller | Add on each worker's `work` container and read on its `results` container. With managed disks as a data target: attach and detach of data disks, on the copy worker and the new VM only |
| Monitor | Read on each worker's `results` container |
| Tool worker, one identity each | Read on `plan`, `approvals` and its own `work` container. Write on its own `results` container. Read on one secret in Key Vault |
| API | It would read and write storage as the person who signed in. It runs on the monitor VM and can use that VM's identity as its proof to Entra ID, so a hole in the web code would also get the Monitor's rights: read in Azure, write of the status file, and the alert address |
| Viewers, a new group | Read on `plan`, `approvals`, `journal`, `status` and `control` |
| Approvers | Read on `approvals`, beside the add they have |

The reasons are on [Core, identities](/trailboss/full-design/core#identities). The Azure Local, database and file modules would need rights of their own in the target, listed on the page of each module. This page is updated again when any of it is built.

## Handling the exported data

The export is customer confidential. It holds server names, IP addresses, operating system versions, installed software, SQL Server instance and database names, and cost estimates.

- Write exports to an approved location with access limited to the project team. Do not leave them in a user profile or a shared temp folder.
- Never commit exports or the real config file to a repo. Add `WagonmasterManifest/` and `config/wagonmaster-manifest.yml` to `.gitignore`.
- The run log in the temp folder and `_Manifest.json` contain resource IDs and the signed in account name, but no credentials.
- CSV cells that could run as an Excel formula are neutralized. The JSON files are raw, so do not paste JSON values into spreadsheets unchecked.
- Review the `Project_Solutions` dataset once before sending an export outside the team. It lists every resource linked to the project, and its exact contents have not been checked against a live project.
- Delete local copies when the engagement ends, in line with the customer's data handling terms.

## Waypoint reports

Wagonmaster Waypoint builds an HTML dashboard from an export. It never signs in to or contacts Azure, so it needs no Azure role at all. The report embeds the export's data, so everything in this section applies to the report file too. Values from the export are shown as text and are never run as code.

## Verification and audit

Confirm least privilege before the first real run, then review it every quarter.

1. List the identity's assignments. Expect exactly one: Reader on the project resource group.

    ```powershell
    Get-AzRoleAssignment -ObjectId <principal-object-id> | Select-Object RoleDefinitionName, Scope
    ```

2. Run the export with `-DryRun`. It proves sign in and read access without pulling data.
3. Run one full export and check `_Summary.csv` for datasets with an Error status.
4. For a service principal, confirm the app registration has no API permissions and no client secrets unless one was approved.

Where runs are recorded:

- **Microsoft Entra sign in logs** record each sign in, under user, service principal or managed identity sign ins.
- **`_Manifest.json`** in every export folder records the account, time, project and API versions.
- The Azure Activity Log does not record read operations, so it will not show exports.

## Sources

- [Prepare Azure accounts for Azure Catalyst using built in roles](https://learn.microsoft.com/azure/migrate/prepare-azure-accounts?view=migrate)
- [Built in roles for migration](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/migration)
- [Create an Azure service principal with Azure PowerShell](https://learn.microsoft.com/powershell/azure/create-azure-service-principal-azureps)
- [Use Azure PowerShell to create a service principal with a certificate](https://learn.microsoft.com/entra/identity-platform/howto-authenticate-service-principal-powershell)
- [What's new in Azure Catalyst](https://learn.microsoft.com/azure/migrate/whats-new?view=migrate)
