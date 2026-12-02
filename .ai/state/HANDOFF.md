# Handoff

Last updated: 2026-12-01

## Where things stand

- **Manifest 1.3.0 is released** (tag `manifest-v1.3.0`) after live runs against a large production Azure Catalyst project. #5, #9 and #12 are closed.
- **Unreleased Manifest fix:** the project level machine assessment list (2024-03-03-preview) comes back as a bare JSON array, not `{"value":[...]}`, so 1.3.0 saved it as one record and never fetched `AssessmentV2_Machine_AssessedMachines` or `_Summaries`. #68 guessed a different shape and did not fix it (a live `-Include Assessments` run still showed 1 assessment); the follow-up handles bare arrays and was checked live: 8 assessments, assessed machines returned.
- **Waypoint 0.x read its first real export (#7, #67) and project level assessments (#35, #69).** Lessons: a full real export embedded in the HTML is 524 MB (per web app assessment datasets dominate), so embedding does not scale.
- **Direction set by the owner on 2026-12-01:** reporting comes in three tiers. Waypoint 1.0 is the inventory report (Phase I); Waypoint 1.x shows Azure Catalyst's own results (Phase II); Trailboss holds one solution per migration path (VMware to Azure, to AVS, to Azure Local, to Hyper-V). Plan: `docs/waypoint/plan.md`.
- Codex (the OpenAI review bot on PRs) has caught a real bug in most PRs. Check its review state before calling a PR done: `gh api repos/Hybrid-Solutions-Cloud/wagonmaster/issues/<n>/comments` and look for `has_unresolved_findings`.
- Real exports from the live runs are in `C:\WagonmasterExports` on the owner's machine, outside the repo. Never commit them or quote names from them.

## Open work, in order

1. **Waypoint 1.0, the inventory report** (milestone "Waypoint 1.0: inventory report"). React and TypeScript, Vite, one HTML file, opens an export folder or zip in the browser, exports to CSV, Excel, JSON, PDF and Word.
2. Release Manifest 1.3.1 with the #68 fix once the live check passes.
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
