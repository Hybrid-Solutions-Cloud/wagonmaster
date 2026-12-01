# Handoff

Last updated: 2026-11-30

## Where things stand

- Wagonmaster Manifest 1.2.1 was written and reviewed in a chat session. It parses and passes static and mocked unit tests in CI. It has never been run against Azure.
- Wagonmaster Waypoint 0.2.0 (`src/waypoint/`) builds a one file HTML dashboard from a Manifest export. It was built and tested against the two fictional sample exports in `samples/`, with jsdom tests for the template and Pester tests for the script. It has never read a real export.
- Waypoint covers migrations to Azure and to Azure Local. For Azure Local it computes readiness and a cluster sizing estimate itself, because Azure Catalyst has no Azure Local assessment, and it tracks `Microsoft.DataReplication` protected items. The Azure Local replication record shape in the sample is from memory of the API and is unverified. The sizing defaults (4 virtual CPUs per core, 20% growth, 32 core 512 GB nodes, three way mirror, one spare node) are placeholders until the owner supplies preferred values.
- The docs site is live at labs.hybridsolutions.cloud/wagonmaster/ through GitHub Pages, with two Waypoint demos built from the samples on every deploy.
- The labs landing page (Hybrid-Solutions-Cloud.github.io) has a Wagonmaster card. Its text describes only Manifest and could be widened to mention Waypoint.
- CI: `validate` runs Pester and PSScriptAnalyzer on Windows and the Waypoint template tests on Ubuntu. `deploy-docs` builds both demos with the real PowerShell script, then the site. Both were green at the last push.
- 2026-11-30: static validation review done. `Get-Help -Full` renders for both scripts (a blank line was missing after `#Requires`). Only `PSAvoidUsingWriteHost` is still excluded in `PSScriptAnalyzerSettings.psd1`; the rest were fixed or scoped in the script. Waypoint `ConvertTo-HCSEmbeddedJson` was a no-op for U+2028 and U+2029 and is fixed. Changes are under Unreleased in `CHANGELOG.md`; versions not bumped yet.
- 2026-11-30: all open work is tracked as GitHub issues with types, labels and milestones. Epic #9 (Live validation) groups the testing work; #12 and #13 track the next releases; roadmap features are #14 to #20.
- 2026-11-30: Manifest unit tests (#2) in `tests/manifest/Helpers.Tests.ps1`, 59 tests with every Az cmdlet mocked. The script returns before its main block when dot-sourced, which is how the tests load it. Locally: 76 Pester tests, 9 template tests and the analyzer all pass.
- 2026-11-30: API paths verified (#3). Every path exists on Microsoft Learn at the version in use; no script path changed. #4 closed: Data Replication `jobs` is correct. Newer stable versions are recorded in `docs/manifest/api-reference.md` and tracked in #24 (after the live run). Undocumented datasets the script could add: #25. No dependency export API exists yet (#15). Word downloads were NOT regenerated: this machine has no pandoc or python3, so `docs/public/downloads/*.docx` lag the Markdown until someone runs `bash tools/Build-WordDocs.sh`.
- 2026-11-30: Microsoft renamed Azure Migrate to Azure Catalyst (Nov 2026). Docs, READMEs, help text and report text now say Azure Catalyst, with "formerly Azure Migrate" at the first mention per page. Keep `Microsoft.Migrate` and other API identifiers, the `migrateresources` table and the built in role names (still "Azure Migrate Owner" and so on) unchanged: Microsoft did not rename them.
- 2026-11-30: feature spike (#33) filed as #27 to #32. Biggest risk: #27, new portal assessments are project level and the group based calls Manifest makes may return nothing for new projects.
- 2026-11-30: project level assessments exported (#27) as `AssessmentV2_*` datasets, from the `ListByParent` operations in Microsoft's REST API specs (2024-03-03-preview; Container Apps 2025-09-09-preview). Waypoint does not read them yet: #35. Locally: 79 Pester tests pass.

## Open work, in order

**Manifest first.** The owner decided on 2026-11-30 to finish Manifest completely before more Waypoint work. Manifest issues are in the "Manifest complete" milestone (epic #9); Waypoint issues are parked in "Waypoint (after Manifest)". Started Waypoint work for #35 sits on the local branch `feat/waypoint-assessment-v2` (not pushed).

Manifest, without Azure access:
0. #41: website and intent match the three products (this PR).
1. #25: business case summaries and `webAppServicePlans` for group based web app assessments.
2. #28: waves, tasks and migration entities (needs a second `migrateProjects` api-version key).
3. #32: list the newer built in roles in `docs/manifest/security.md`.

Manifest, needs the owner and Azure access:
4. #5: live test, only after the owner names a subscription, resource group and project: `-DryRun`, then a full run. Review `_Summary.csv` and `_CallLog.csv`.
5. #29: during #5, confirm the `microsoft.applicationmigration` types land as `ResourceGraph_*` datasets.
6. #6: test the optional custom role in `docs/manifest/security.md` against a real run.
7. #24: move to stable API versions, comparing against the live run baseline.
8. #12: release Manifest. Regenerate Word downloads first: `bash tools/Build-WordDocs.sh` (needs pandoc and python3 with python-docx; python3 is in WSL here, pandoc is not). Overdue for the api-reference and usage pages.

GitHub issues are the source of truth. This list mirrors them.

## Decisions already made

- Manifest first: finish Manifest (coverage, live run, docs, release) before resuming Waypoint. Decided by the owner on 2026-11-30.
- Name: Wagonmaster. Tools: Manifest gets the data out (early release), Waypoint shows it (report, preview), Trailboss plans the move (planned; named Muster until 2026-11-30). Azure Local cluster sizing belongs to Azure Local Surveyor (AzureLocal/azurelocal-surveyor); Trailboss writes its import files. Waypoint keeps no planning logic: its readiness rules move to Trailboss (#37) and its sizing calculator is removed (#40).
- Waypoint is a single HTML file generated by PowerShell, with no build step and no external dependencies. A browser app is a possible later step.
- Waypoint must surface as much of the export as possible: curated views plus a data explorer for every dataset and field.
- Public repo under Hybrid-Solutions-Cloud, docs on labs.hybridsolutions.cloud via GitHub Pages, VitePress to match hybrid-health-monitoring.
- Not specific to Azure Local or to any employer. Keep examples generic.
