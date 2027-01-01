# Trailboss Plan

::: info Built, not released
The plan builder and the plan check run on files and are tested on the fictional samples. Nothing here signs in to or calls Azure. No plan made by them has been used for a migration, and whether Azure Catalyst accepts the IDs in an export as they stand is **NOT VERIFIED** ([test L14](/trailboss/design#lab-tests)).
:::

Trailboss Plan writes one [plan file](/trailboss/specification#_4-the-plan-file) for each wave from two inputs:

- a **Manifest export**: which machines, disks and network cards exist
- a **decision file**: what people decided about them

You need PowerShell 7. No Azure rights are needed.

## Build the plans

From `src/trailboss/plan/`, with the samples:

```powershell
./New-WagonmasterTrailbossPlan.ps1 -ExportPath ../../../samples/manifest-export `
    -DecisionPath ../../../samples/trailboss/decisions.json `
    -OutputPath ./out -ExportedBy engineer.one@iic.example -DryRun
```

Without `-DryRun` it writes `./out/<wave>/plan.json`. A plan holds server names, addresses and IDs, so keep it out of source control.

- Every built plan is checked. If one wave fails, nothing is written.
- When a plan already exists, the result lists what changed. If only `exportedAt` would change, the file is left as it is, so its hash and approvals stay good.

## Check a plan

```powershell
./Test-WagonmasterTrailbossPlan.ps1 -Path ./out/wave-01/plan.json
./Test-WagonmasterTrailbossPlan.ps1 -Path ./new/plan.json -PreviousPath ./old/plan.json
```

The result holds `Valid`, the SHA-256 `Hash`, `Errors` and `Changes`. The exit code is 0 when the file is accepted and 1 when it is refused. Samples of both are in `samples/trailboss/plans/`.

## The decision file

A JSON file with `schema` 1. See `samples/trailboss/decisions.json` for a full one. A name that is not listed here is refused, so a typing mistake does not pass unnoticed.

| Field | Holds |
| --- | --- |
| `settings` | `maxReplicatingPerAppliance`, `maxMigratingAtOnce`, `maxSyncAgeHours`, `intentGraceMinutes`, `temporaryErrorCodes` |
| `approvers` | Copied into every plan: `name`, `side`, `gates` |
| `waves` | A list in the order the waves run, each with `wave` (a name) and `servers` |

Each server:

| Field | Holds | Needed for |
| --- | --- | --- |
| `name` | The display name in the export | All |
| `machineId` | The machine's ID in the export, when two machines have the same name | When needed |
| `type` | `ordinary`, `fileServer`, `agMember` or `watchOnly` | All |
| `order`, `dependsOn` | Order in the wave, and servers that go first | `order` for all |
| `target` | `resourceGroupId`, `networkId`, `subnet`, `size`, `licenseType`, and if wanted `vmName` (default: the name), `zone`, `sqlLicenseType`, `osUpgradeVersion`, `vmTags` | All that move |
| `osDisk` | Label or uuid of the operating system disk. The export does not say which it is | All that move |
| `diskType`, `encryptionSetId` | Used for every disk that is replicated | `diskType` for all that move |
| `leftOut` | Disks that are copied instead of replicated: `disk` and `copiedTo` | File servers: every data disk |
| `nics` | One entry for each card: `selection`, `ip`, and if wanted `subnet` (default: the target subnet). `nicId` when there is more than one card | All that move |
| `backup` | `vault`, `vaultResourceGroup` | All that move |
| `ag`, `copy`, `pathScript` | As in the plan file | Their server types |

The export gives the machine ID, appliance, disks and network cards, and the project, resource group and subscription. A dataset that Manifest did not finish is refused.

**Dependencies across waves.** A plan file knows only its own wave. A dependency on a server in an earlier wave is left out of the plan, because that wave is over first: run the waves in the order of the file. A dependency on a later wave is refused.

## What the check refuses

The rules of [specification section 4](/trailboss/specification#_4-2-fields-that-need-explaining), and these, which the check adds:

- a field name that schema 1 does not have, or the same name twice in one object
- a file server with a data disk that is replicated
- a moving server without exactly one `Primary` network card
- no delivery approver with `planReview` other than `exportedBy`
- a wave or server name that cannot be used in a file name
- a `copy.mode` other than `operator`, which is the only form designed so far

Optional fields: `target.zone`, `sqlLicenseType`, `osUpgradeVersion`, `vmTags` and a disk's `encryptionSetId`. A `watchOnly` server needs only `name`, `type`, `order`, `dependsOn`, `machineId` and `appliance`.

Machines are read from the VMware discovery dataset only, because VMware is the first server module.
