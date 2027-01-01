# Trailboss security: storage and approvals

::: warning Not proven on Azure
The storage layout and the approval script are built and not released. They are tested on stand-ins only. Nothing on this page has been tried against Azure. The Monitor's rights outside storage are on [its page](/trailboss/monitor#rights). The rights of the server module are [below](#rights-of-the-server-module). The rights and risks of Run Command for the copy check and the path script are on [their page](/trailboss/file-servers#rights). The rights of the other parts of the file module will be added when they are built.
:::

## What is protected

The controller acts only on approval files. So the one rule that matters here is that **the controller cannot write an approval**. It rests on four things:

1. The storage account has shared key access off [S4]. A key would give every right, whatever the roles say.
2. Every role is assigned on one container, never on the account or higher.
3. On `approvals` the controller has read and nothing else.
4. The controller has no role that can manage the storage account or assign roles. The account sits in a resource group where it has no Azure Migrate role, because that role can change storage accounts and read their keys (specification section 3).

## Rights

The matrix is [`storage/rights.json`](https://github.com/Hybrid-Solutions-Cloud/wagonmaster/blob/main/src/trailboss/run/storage/rights.json), and `storage.bicep` assigns exactly it.

| Identity | `plan` | `approvals` | `journal` | `evidence` | `control` | `status` |
| --- | --- | --- | --- | --- | --- | --- |
| Controller (managed identity) | Read | **Read** | Read and add | Read and add | Write | Read |
| Monitor (managed identity) | Read | Read | Read | Read | Read | Write |
| Approvers (group) | Read | Add | Read | None | Read | Read |
| Delivery approvers (group) | | | | Read | | |
| Plan uploaders (group) | Write | None | None | None | None | None |
| Operators (group) | None | None | Read | Add | Read | Read |

| Word | Role | Data actions on the container [S1] [S2] |
| --- | --- | --- |
| Read | Storage Blob Data Reader | `blobs/read` |
| Write | Storage Blob Data Contributor | `blobs/read`, `write`, `delete`, `move/action`, `add/action` |
| Add | Custom role | `blobs/add/action` |
| Read and add | Custom role | `blobs/read`, `blobs/add/action` |

Delivery approvers are also members of the Approvers group. The controller needs write on `control` because a lease needs `blobs/write` [S1].

## Rights of the server module

The controller's identity needs these for `vmware-agentless`, as the [specification](/trailboss/specification#_6-identities) lists them. None has been tried; that each is enough is **NOT VERIFIED** (tests L2 and L15).

| Right | Where | For |
| --- | --- | --- |
| Azure Migrate Execute Expert | The project's resource group and the target resource groups of the wave | Start replication, change settings, migrate, complete, read jobs |
| Custom role: subnet join and the free address check | The target subnets and virtual networks | A1, A2, O6 |
| `Microsoft.Compute/virtualMachines/instanceView/read` | The target resource groups | O9 |
| Reader | The backup vaults | O12 |

The module also reads the VM and its network interfaces, and selects the target subscription for the process. Give the roles for a wave and remove them after it.

## Storage calls

| Call | Data action [S1] | Used by |
| --- | --- | --- |
| Get Blob, Get Blob Properties, List Blobs | `blobs/read` | All |
| Put Blob, new block blob or append blob [S3] | `blobs/add/action` or `blobs/write` | Approval script (`approvals`), controller (`evidence`, `journal`, lock blobs) |
| Put Blob, over a blob that is there [S3] | `blobs/write` | Controller (`control`), monitor (`status`) |
| Append Block | `blobs/add/action` or `blobs/write` | Controller (`journal`) |
| Lease Blob | `blobs/write` | Controller (`control`) |

Nothing is deleted. Every call uses a Microsoft Entra token for `https://storage.azure.com/`, which is never written to a log.

## Writing approvals

`New-WagonmasterApproval.ps1` is run by a person who has signed in with `Connect-AzAccount`. It does not sign in, refuses an identity or service principal, takes the name from the sign-in, and checks the file against the plan before writing it. The account has no public network access, so the person's computer has to reach it through the private network.

That check is a help, not a control. The `by` field is text: anyone in the Approvers group can write a file by other means with another person's name in it (specification section 5.4). Keep the group small, and keep its members off the administrators of the controller's VM.

## Retention

`approvals`, `journal` and `evidence` get a time based retention policy. Only `journal` allows appends to protected blobs. The template leaves the policies **unlocked**, and "Unlocked policies don't provide delete protection" [S5]. Locking cannot be undone. A person locks them after the length is agreed.

## What only a live test can prove

| Check | Why a stand-in cannot show it | Passes when |
| --- | --- | --- |
| The controller cannot write an approval | Role assignments add up [S6]. A role given higher up, on the subscription or resource group, reaches the container and the template cannot take it away | Signed in as the controller: creating, overwriting, appending to, leasing and deleting a blob in `approvals` all fail with 403, and it cannot turn shared key access on, read a key or assign a role |
| Nobody else has more than the table | The same | The role assignments on the account, inherited ones included, are read and each is explained |
| Add is enough for the journal | Microsoft documents the actions, not this sequence under a retention policy | The controller creates a journal, appends twice, and cannot overwrite it |
| A name that is taken | The status Azure gives an add-only caller is not documented; the store accepts 403 or 409 | A second write of the same evidence blob changes nothing and the run records no error |
| Retention | Locked and unlocked policies behave differently [S5] | After locking, nobody can delete or overwrite an approval |
| Approvers can write and no more | The same as the first row | An approver adds a file and cannot list, read or change one |
| The template deploys | It has only been built, never deployed | It deploys, and a second deployment changes nothing |
| Private access | No network here | The controller, the monitor and an approver reach the account, and a computer outside does not |

## Sources

Microsoft Learn, read on 2027-01-01.

| ID | Page | Used for |
| --- | --- | --- |
| S1 | [Authorize with Microsoft Entra ID](https://learn.microsoft.com/rest/api/storageservices/authorize-with-azure-active-directory) | The action each call needs |
| S2 | [Built-in roles for storage](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles#storage) | Role IDs and actions |
| S3 | [Put Blob](https://learn.microsoft.com/rest/api/storageservices/put-blob) | New blob against overwrite |
| S4 | [Prevent shared key authorization](https://learn.microsoft.com/azure/storage/common/shared-key-authorization-prevent) | `AllowSharedKeyAccess` |
| S5 | [Container level retention policies](https://learn.microsoft.com/azure/storage/blobs/immutable-container-level-worm-policies) | Locked and unlocked, appends |
| S6 | [Deny assignments](https://learn.microsoft.com/azure/role-based-access-control/deny-assignments) | Role assignments are additive |
