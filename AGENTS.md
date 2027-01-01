# Wagonmaster: agent instructions

Free, open source tools for migrations to Azure, Azure Local and Hyper-V. See `repo-intent.md` for scope and `README.md` for layout.

Three tools, built in this order. Keep each inside its line:

- **Manifest** gets the data out: exports an Azure Catalyst project to CSV and JSON. No analysis.
- **Waypoint** shows the data. 1.0 is the inventory report (React, one HTML file, exports to CSV, Excel, JSON, PDF and Word); 1.x adds Azure Catalyst's own results. No readiness or sizing calculations of its own, and no target specific views. Plan: `docs/waypoint/plan.md`.
- **Trailboss** (planned) plans, runs and monitors the move: one separate solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V), plus groups, waves and target choice. Azure Local cluster sizing belongs to Surveyor, not this repo.

Trailboss Plan (`src/trailboss/plan/`, tests in `tests/trailboss/`) builds and checks plan files; it works on files only. Trailboss Run (`src/trailboss/run/`) has the engine, the approval script, the store, the storage layout, the VMware server module and the start script, tested on stand-ins and never run against Azure; it has no file module yet.

Manifest is complete (1.4.0) and Waypoint 1.0.0 is released. Now: Waypoint 1.x, then Trailboss. Keep the changelogs, roadmap (`docs/project/roadmap.md`) and website current with every change.

## Session start

If the HCS Governance MCP server is available (`.mcp.json`), call `bootstrap` for this repo once, then `get_standard` for any standard you need in full.

## Hard rules

- Tools that report must stay read only: GET requests only. Trailboss Monitor sends GET requests only to Azure management. It may write its own status files and post alerts. Only `src/trailboss/run/` may change anything in Azure. One owner approved exception: Manifest's opt in dependency export (`-IncludeDependencies`) sends one POST per dependency map to start Microsoft's export action. It lives in `Invoke-HCSArmPost`, a test enforces that it is the only non GET call, and `docs/manifest/security.md` documents it. Do not add any other.
- Never add access requirements without updating `docs/manifest/security.md`.
- Never commit exports, real config files, secrets, subscription IDs or tenant IDs.
- PowerShell 7 only (one exception, approved by the owner on 2027-01-01: the scripts that run on a file server or the copy worker, `src/trailboss/run/vm/Set-WagonmasterVolumePath.ps1`, `src/trailboss/run/worker/Read-WagonmasterCopyCheck.ps1` and `Start-WagonmasterCopyCheck.ps1`, are written for Windows PowerShell 5.1, because those servers do not have PowerShell 7), `Verb-Noun.ps1` names, approved verbs, `-DryRun` instead of ShouldProcess.
- Keep `docs/manifest/api-reference.md` in step with every API call in the code.
- Docs prose: no dashes as sentence punctuation.
- The repo is designed to grow: a new tool gets `src/<tool>/`, `tests/<tool>/` and `docs/<tool>/`. Do not add tool code at the repo root.

## Current state

Manifest (`src/manifest/Export-WagonmasterManifest.ps1`) passes static tests and mocked unit tests in CI, and has been run against a real Azure Catalyst project: every dataset came back without an error (#5). Tests dot-source the script, which loads its functions and returns before the main block. The open work list is in `.ai/state/HANDOFF.md`.

Waypoint 1.0.0 (`src/waypoint/app`) is released: React and TypeScript in one HTML file, opening an export in the browser. All of its field access goes through `MAP` in `src/model/fields.ts`; export values are only ever rendered as text (React). Its tests live in `tests/waypoint/app`, and every change was checked against a real export kept outside the repo.

Waypoint 0.x (`src/waypoint/template`, last release 0.3.0) is the older preview; fix it only for real bugs. All field access in the report goes through the `MAP` table in `template/waypoint.html`: fix paths there, never in a view. Values from the export must only ever be written with text nodes, never as HTML.

## Commands

- Docs: `cd docs && npm ci && npm run docs:build`
- Lint: `Invoke-ScriptAnalyzer -Path src -Recurse -Settings ./PSScriptAnalyzerSettings.psd1`
- Tests: `Invoke-Pester -Path tests`
- Waypoint 0.x template tests: `cd tests/waypoint && npm ci && npm test`
- Waypoint 1.0 app: `cd src/waypoint/app && npm ci && npm run typecheck && npm test && npm run build && npm run check:singlefile` (tests live in `tests/waypoint/app`)
- Sample data: `python3 tools/New-SampleExport.py samples/manifest-export azure` and `python3 tools/New-SampleExport.py samples/manifest-export-azure-local azure-local`
- Word downloads: `bash tools/Build-WordDocs.sh`

## Confirm with the owner before

- Anything that signs in to or calls Azure
- Changing repo visibility, Pages settings or releases
