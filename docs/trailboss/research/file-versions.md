# Research: versions for Trailboss files (#119)

Written 2027-01-01 from the code on `main` at `0edddbe`. Done when, from the issue: "A reader refuses a version it does not know". Needs #106.

## What is there today

| File | `schema` field | What a reader does now |
| --- | --- | --- |
| Plan `plan.json` | Yes, 1 | `Test-HCSPlan` checks a strict field table. An unknown field is a fault |
| Decision file | Yes, 1 | Checked by the Plan tool |
| Approval files | Yes, 1 | Controller: `unknown schema`, file ignored. Monitor: "it cannot be read as a schema 1 file" |
| Journal `<wave>/<server>.jsonl` | No | Unknown events and fields are ignored. The monitor counts lines it cannot parse |
| Run log `_runs/<date>.jsonl` | No | |
| `status/status.json` | No | |
| `control/heartbeat.json`, `status/heartbeat.json` | No | Age is read |
| Evidence blobs | No | |
| Copy check result | No | Read by the controller |

The Manifest export that the monitor stores in `status` is not a Trailboss format and was not looked at here.

## Options for the number

| Option | Gives | Costs |
| --- | --- | --- |
| **A. A whole number `schema` in each file and each line. Recommended** | Same as the plan and approval files already do. One comparison | Any breaking change moves the number |
| B. Text version such as `1.2` | Says whether a change is breaking | Every reader needs comparison rules, and every writer must get them right |
| C. One version for the whole storage account, in one blob | One place to look | An append only journal can then hold lines of two shapes with nothing to tell them apart. A controller upgrade changes history |

**When the number moves.** When an old reader would do something wrong with a new file: a field removed or renamed, a meaning changed, or a new value that must not be skipped (a new journal event or approval kind). A new field that an old reader can safely ignore does not move it.

## What "refuses" must mean

Refusing is not the same as skipping. Skipping a journal line could make the controller believe a call was never made and send it again.

| Reader meets an unknown version in | It does | Why |
| --- | --- | --- |
| Plan file | Nothing in the wave acts (as now) | |
| Approval file that opens something | Ignores it and says so (as now) | Nothing opens |
| File in `_switch/` | Any file that is not a `resume` stops, whatever its version. A `resume` it does not know is ignored, so the file before it still decides | A doubt never starts anything that was stopped. `Get-HCSStopSwitch` already does this |
| Hold (see [Control](/trailboss/research/control-requests)) | Treats the servers as held | As above |
| Journal line | **Stops that server** with reason `unknownVersion`. No action, no guess | The line may record a call to Azure |
| Run log line | Ignores the line | Nothing is decided from it |
| `status.json`, heartbeat | Console and API answer "this file is newer than I understand". A heartbeat that cannot be read counts as stale | The A3 check on the monitor heartbeat then fails closed |
| Evidence | Shows it as text, draws no conclusion | |
| Copy check result | Treats the check as not done | G4 cannot be given on it |

## Missing numbers

Trailboss is unreleased, so the simplest rule is: every writer adds `schema: 1`, and a missing number is refused like an unknown one. If there is lab data that must stay readable, treat "no number" as 1 for the journal only, and remove that rule before the first release. Owner decision 9 in the [overview](/trailboss/research/later-stage-overview).

## What it needs

No new rights, no Azure resource. A few bytes per journal line.

## Build tasks

1. Add `schema` to `ConvertTo-HCSRecord` output for journal and run log lines, to `status.json`, both heartbeats, evidence blobs and the copy check result.
2. One function, `Test-HCSSchema`, used by controller and monitor, holding the known numbers for each format.
3. Change `Read-HCSServerJournal` and `Read-HCSJournal` to apply the table above. Add the `unknownVersion` stop reason.
4. Change the monitor's heartbeat and approval readers.
5. Tests: one for each row of the table, with a file written as version 2.
6. Specification: a "Versions" section with the table, and `schema` in the examples.
7. Upgrade order in the guide, for each format: every reader before the writer. Journal, run log and controller heartbeat: monitor and API before the controller. `status.json` and the monitor heartbeat: controller, API and console before the monitor. Approvals: controller and monitor before the API.

## Sources

The code named above, `src/trailboss/`, and the [specification](/trailboss/specification), sections 5, 10 and 11. No outside source is needed.
