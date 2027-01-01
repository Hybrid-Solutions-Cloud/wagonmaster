# Wagonmaster Trailboss Run

The part of Trailboss that will carry migrations out. It is the only folder in this repository whose code may change anything in Azure.

**Built, not released, and it cannot run a migration yet.** No complete module acts on a server yet, and no script starts the controller. The copy check and the path script have their adapters, and the file module that calls them is not built. Nothing here has run against Azure.

| Here | What it is |
| --- | --- |
| `functions/Invoke-HCSRun.ps1` | The engine: one run moves each server by at most one step, with a lease, a journal, the stop switch and dry run. It is given a store and modules |
| `functions/Get-HCSStepTable.ps1` | The steps of a server (specification section 7) |
| `functions/Get-HCSJournalState.ps1` | Where a server is, read from its journal |
| `functions/Test-HCSApproval.ps1` | Which approval files count (section 5) |
| `functions/ConvertTo-HCSRecord.ps1` | Records and times; removes secrets before anything is written |
| `functions/New-HCSBlobStore.ps1` | The store over the Blob service, with Microsoft Entra tokens only |
| `functions/New-HCSCopyCheckAdapter.ps1`, `functions/New-HCSPathScriptAdapter.ps1` | The adapters of the copy check (A8) and the path script (A10) |
| `functions/New-HCSRunCommandClient.ps1` | Their calls to managed Run Command |
| `worker/` | The copy check and the two scripts that reach it, on the copy worker |
| `vm/Set-WagonmasterVolumePath.ps1` | The path script, inside a migrated file server |
| `New-WagonmasterApproval.ps1` | Run by a person, signed in as themselves, to write an approval, confirmation or stop |
| `storage/rights.json`, `storage/storage.bicep` | The storage account, its six containers and who may do what on each |

Design: [docs/trailboss/design.md](../../../docs/trailboss/design.md). Specification: [specification.md](../../../docs/trailboss/specification.md). Rights and what is not proven: [security.md](../../../docs/trailboss/security.md) and [file-servers.md](../../../docs/trailboss/file-servers.md).
