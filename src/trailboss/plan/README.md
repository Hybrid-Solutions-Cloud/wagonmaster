# Wagonmaster Trailboss Plan

Writes one plan file for each wave from a Manifest export and a decision file, and checks plan files. Files only: nothing here signs in to or calls Azure.

- `New-WagonmasterTrailbossPlan.ps1`: build the plans (`-DryRun` to see first)
- `Test-WagonmasterTrailbossPlan.ps1`: check a plan, get its hash, show changes

How to use: [docs/trailboss/plan.md](../../../docs/trailboss/plan.md).
