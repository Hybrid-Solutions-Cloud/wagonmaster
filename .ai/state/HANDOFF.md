# Handoff

Last updated: 2026-12-02

## Where things stand

- **Waypoint 1.0 (`src/waypoint/app`) has every Phase I feature built** (#71 to #79): app shell, opening an export folder or zip in the browser, the data layer (field map, linked inventory model), tables, search and detail pages, all eleven inventory sections including export health, CSV, Excel and JSON downloads, and the PDF and Word report builder. Each was checked on the samples and on a real export (local only). Left before release: #80 (richer samples, docs page, live demo), then a 1.0 release.
- Building blocks worth knowing: `model/fields.ts` (MAP, the only place field paths live), `model/build.ts` (entities and two-way links, `NameIndex` for host name matching), `components/DataTable.tsx` (virtual table, state in the address), `export/writers.ts` (CSV, xlsx and zip with no library), `report/build.ts` and `report/docx.ts` (one report document, print layout and Word).
- **Manifest 1.3.1** is prepared (release prep PR): it adds the fix for project level server assessments (#86) to 1.3.0 (tag `manifest-v1.3.0`, released after live runs against a large production project). Tag `manifest-v1.3.1` once merged.
- The 1.3.1 fix: the project level machine assessment list (2024-03-03-preview) comes back as a bare JSON array, not `{"value":[...]}`, so 1.3.0 saved it as one record and never fetched `AssessmentV2_Machine_AssessedMachines` or `_Summaries`. #68 guessed a different shape; #86 handles bare arrays and was checked live: 8 assessments, assessed machines returned.
- Local checks that need no Azure: `.claude/launch.json` serves the app build with `vite preview`; Word and Excel COM open generated files; headless Edge (`msedge --headless=new --print-to-pdf`) prints the report layout; `Render-Pdf.ps1`-style Windows.Data.Pdf rendering works one page per call.
- **Waypoint 0.x read its first real export (#7, #67) and project level assessments (#35, #69).** Lessons: a full real export embedded in the HTML is 524 MB (per web app assessment datasets dominate), so embedding does not scale.
- **Direction set by the owner on 2026-12-01:** reporting comes in three tiers. Waypoint 1.0 is the inventory report (Phase I); Waypoint 1.x shows Azure Catalyst's own results (Phase II); Trailboss holds one solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V). Plan: `docs/waypoint/plan.md`.
- Codex (the OpenAI review bot on PRs) has caught a real bug in most PRs. Check its review state before calling a PR done: `gh api repos/Hybrid-Solutions-Cloud/wagonmaster/issues/<n>/comments` and look for `has_unresolved_findings`.
- Real exports from the live runs are in `C:\WagonmasterExports` on the owner's machine, outside the repo. Never commit them or quote names from them.

## Open work, in order

1. **Waypoint 1.0.0** release: version, changelogs and docs are prepared; the owner creates the GitHub release (tag `waypoint-v1.0.0`, built app attached). Then close #70 and decide when 0.x and its demos are retired.
2. Create the Manifest 1.3.1 GitHub release (`manifest-v1.3.1`) once its prep PR is merged.
3. #6: validate the optional custom role. Needs an identity that holds only that role.
4. Waypoint 1.x (Azure Catalyst results), then Trailboss.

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
