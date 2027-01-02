# Handoff

Last updated: 2026-12-02

## Where things stand

- **2027-01-01, full Trailboss design, recommended, nothing built:** `docs/trailboss/full-design/` (start at `index.md`; `lab.md` lists what only a lab settles, `build-plan.md` the order, `coverage.md` every open Trailboss issue). Nothing in it is accepted: the owner's open decisions are in `index.md`. The accepted design, specification and decision record were not changed. No issue was opened or closed. The docs site draws `mermaid` blocks with its own small component, `docs/.vitepress/theme/Mermaid.vue`; check a diagram with `npx @mermaid-js/mermaid-cli` before committing it. No lab exists.
- **2027-01-01, research only, merged:** `docs/trailboss/research/` covers the later stage (#101, #117, #119 to #123, #129 to #131, #134), the later targets and modules (#37 to #39, #81 to #83, #118, #124 to #128, #135), and `docs/project/backlog-plans.md` the open Manifest, Waypoint and docs issues. Nothing built or tested in a lab; nothing in it is accepted. Each page ends with questions for the owner. Many sources were read as search passages only; each source table says which. The Waypoint 0.x template still holds the Azure Local tab and sizing calculator although #40 is closed.
- **2027-01-01, design only:** every open Manifest and Waypoint item has a full design in `docs/manifest/design.md` and `docs/waypoint/design.md`; the status of each issue and the owner decisions are in `docs/project/coverage.md`; the Microsoft facts are in `docs/project/azure-catalyst-facts.md`. Nothing in it is built or accepted. Diagrams are Mermaid blocks; the site needs the Mermaid plugin to draw them. The Azure Local sample was corrected (#8).
- **Released:** Waypoint 1.0.0 (tag `waypoint-v1.0.0`), Manifest 1.3.1 and Manifest 1.4.0 (tag `manifest-v1.4.0`, script and example config attached). Nothing is open as a pull request.
- **Manifest 1.4.0 (this session, 2026-12-02):** the optional dependency export, `-IncludeDependencies` (area `Dependencies`, off by default). For each dependency map: GET the map and its discovery sources, one POST to `exportDependencies` (preview `2025-07-01-preview`, the only non GET call, approved by the owner), poll the operation, download the file from the SAS link and save it unchanged under `dependencies/`. **It has not been run against a real project.** The first live run (needs the owner's PIM and a go ahead) must confirm: that the appliance names sent (the discovery site names) are the ones the API expects, that the status document or the `Location` result carries `properties.exportedDataSasUri`, the permission name `Microsoft.DependencyMap/maps/exportDependencies/action`, and the default time range. #15 stays open until then.
- The POST is kept narrow: `Invoke-HCSArmPost` builds the path and body from a map ID (segment checked), operation addresses are followed only on Azure management hosts, the file link is used only on Azure blob storage with no redirects and is never logged, and a static test requires every other call to be a GET. Two rounds of review by other models through the HCS Foundry gateway (second-opinion, adversary, iac roles) found the token leak, redirect, partial file, Location fallback and dot segment problems before release. Use that gateway again to check code before merging: `foundry_compare_models` times out when grok is in the set, so use second-opinion and iac, or one model at a time, at low effort.
- Gallery metadata (`PSScriptInfo`) is in the script, checked by `Test-ScriptFileInfo` in the tests (#14). Publishing is an owner approved release action and has not been done. Decision on 2026-12-02: only Manifest goes to the PowerShell Gallery, as a single script (`Install-Script Export-WagonmasterManifest`), never as modules; Waypoint and Trailboss ship through GitHub Releases and the website.
- Waypoint 1.0 (`src/waypoint/app`) building blocks: `model/fields.ts` (MAP, the only place field paths live), `model/build.ts` (entities and two-way links), `components/DataTable.tsx`, `export/writers.ts` (CSV, xlsx and zip with no library), `report/build.ts` and `report/docx.ts`.
- **Direction set by the owner on 2026-12-01:** reporting comes in three tiers. Waypoint 1.0 is the inventory report; Waypoint 1.x shows Azure Catalyst's own results; Trailboss holds one solution per migration path. Plan: `docs/waypoint/plan.md`.
- Local checks that need no Azure: `.claude/launch.json` serves the app build with `vite preview`; Word and Excel COM open generated files; headless Edge prints the report layout. Word downloads on the site are rebuilt without pandoc by a node script (markdown-it and docx) because pandoc is not installed here; `tools/Build-WordDocs.sh` is the documented route.
- Codex (the OpenAI review bot on PRs) has caught a real bug in most PRs. Check its review state before calling a PR done: `gh api repos/Hybrid-Solutions-Cloud/wagonmaster/issues/<n>/comments` and look for `has_unresolved_findings`.
- Real exports from the live runs are in `C:\WagonmasterExports` on the owner's machine, outside the repo. Never commit them or quote names from them.

## Open work, in order

1. Done: Manifest 1.4.0 merged (#100) and released.
2. Publish `Export-WagonmasterManifest` 1.4.0 to the PowerShell Gallery (#14). **Blocked on the key.** The owner said the key is reachable through the HCS MCP server (`get_kv_secret`, vault `kv-hcs-vault-01`, tenant `hcs`), but there is no list tool and these names were not found: `hcs-platform-powershell-gallery-api-key`, `hcs-platform-psgallery-api-key`, `hcs-platform-powershellgallery-api-key`, `hcs-wagonmaster-powershell-gallery-api-key`. Ask the owner for the exact secret name. Do not search the machine for stored credentials (the harness blocks it). Never print the key. After publishing, add the `Install-Script` steps to the docs and close #14.
3. #15: first live check of the dependency export. #6: validate the optional custom role (needs an identity that holds only that role).
4. Waypoint 1.x (Azure Catalyst results: #30, #31, #16, #17, #20, #7, #8), then Trailboss.

GitHub issues are the source of truth. This list mirrors them. Keep CHANGELOG.md, `docs/project/changelog.md`, `docs/project/roadmap.md` and the website current with every change (owner, 2026-12-01).

## Running a live check

Confirm with the owner first; AGENTS.md requires it for anything that calls Azure. The owner's identity gets Reader through PIM, so ask them to activate it for longer than the run. If calls return 403 right after activation, the cached token predates it: the owner signs in again with `Connect-AzAccount`. Quick checks that write no export data: `-ListProjects`, and `-DryRun` with only `-ProjectName`. A short real export: `-Include Discovery, Waves`. Never put tenant, subscription, project or account names in issues, commits or memory.

## Decisions already made

- Order: Manifest (done), Waypoint 1.0 inventory, Waypoint 1.x Azure Catalyst results, Trailboss. Decided by the owner on 2026-12-01.
- Name: Wagonmaster. Tools: Manifest gets the data out, Waypoint shows it, Trailboss plans the move (named Muster until 2026-11-30). Azure Local cluster sizing belongs to Azure Local Surveyor (AzureLocal/azurelocal-surveyor); Trailboss writes its import files.
- Migration paths are separate solutions in Trailboss, never tabs in the Waypoint report. Waypoint 1.0 drops the 0.x Azure Local readiness check and sizing estimate.
- Waypoint 1.0 is built with React and TypeScript into a single HTML file that runs offline. It loads an export at runtime instead of embedding it, with embedding kept for small reports. All field access goes through one mapping table, and export values are only ever written as text.
- Microsoft renamed Azure Migrate to Azure Catalyst in November 2026. Prose says Azure Catalyst; API identifiers, the `migrateresources` table and built in role names keep "Migrate".
- Public repo under Hybrid-Solutions-Cloud, docs on labs.hybridsolutions.cloud via GitHub Pages, VitePress to match hybrid-health-monitoring.
- Not specific to Azure Local or to any employer. Keep examples generic.
- PRs: squash merge after CI when the owner says so; never force-push. Fix Codex findings before merge when they arrive in time, in a follow-up PR when they arrive after.
