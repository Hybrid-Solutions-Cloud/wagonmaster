# Full design: build plan

::: info Recommended, not started
Part of the [full design](/trailboss/full-design/). Task IDs are those of each page. No dates and no estimates. Last updated 2027-01-01.
:::

## Order

```mermaid
flowchart TB
  s1["1 Foundations: K1 to K5, K8"] --> s2["2 File data, lab scripts: D1 to D4, M1"]
  s1 --> s4["4 Reports and planning: X1, X2, G1 to G7"]
  s2 --> lab1["Labs A to D"]
  s1 --> lab1
  lab1 --> s3["3 Copy tool chosen, guide: D5, K9, M2 to M5"]
  s3 --> use["Usable: a server with its data"]
  s1 --> s5["5 API and console: A1 to A8"]
  s1 --> s6["6 Tool worker: K6, K7"]
  s6 --> s7["7 Hyper-V: Y1 to Y6"]
  s6 --> s8["8 Azure VMware Solution: V1 to V5"]
  s1 --> s9["9 Azure Local: B1 to B5"]
  s2 --> s10["10 Databases: Q1 to Q7"]
  s2 --> s11["11 More file modules: D6 to D8"]
  s5 --> s12["12 Checks, events, MCP: X3 to X7"]
```

Stages 1 to 3 come first. After them, each stage stands alone and is taken when a user needs it.

| Stage | Tasks | Needs a lab | Issues |
| --- | --- | --- | --- |
| 1 Foundations | K1 to K5, K8 | No | #119, #110, #134 |
| 2 File data, lab scripts | D1 to D4, M1 | To prove it | #114, #113, #115, #116, #135 |
| 3 Copy tool, guide | D5, K9, M2 to M5 | Yes | #112, #117, #118 |
| 4 Report and planning | X1, X2, G1 to G7 | No, real exports | #130, #39, #81, #37, #38, #82, #83 |
| 5 API and console | A1 to A8 | Lab B | #120 to #123, #134 |
| 6 Tool worker | K6, K7 | Labs B and F | New, under #124 and #126 |
| 7 Hyper-V | Y1 to Y6 | Lab F | #126 |
| 8 Azure VMware Solution | V1 to V5 | Lab H | #124 |
| 9 Azure Local | B1 to B5 | Lab G | #125 |
| 10 Databases | Q1 to Q7 | Lab E | #127 |
| 11 More file modules | D6 to D8 | Lab D | #118, #128, #135 |
| 12 Checks, events, MCP | X3 to X7 | Labs A and B | #129, #131, #101 |

**Server and file data, one control.** The tasks P1 to P14 are on [their page](/trailboss/full-design/coupled-copy#build-order). P1 to P7 belong to stages 2 and 3, because they are the robocopy adapter and the binding of the two sides. P8 to P11, rehearsal and going back, follow stage 3 and need labs B and D. P12 and P13 are work in Manifest and Waypoint and need no lab. No issue exists for them yet.

## Tasks with no page of their own

| # | Task | Done when |
| --- | --- | --- |
| M1 | Lab templates, fill, run and remove scripts | Each lab runs from one command, [lab page](/trailboss/full-design/lab#one-command-for-each-lab) |
| M2 | Operating guide, from what the lab showed | An engineer who did not build it does a dry run from it |
| M3 | Security page: new identities, containers, calls, worker and API | Every call and right in code is on the page |
| M4 | Specification brought up to date: schema 2, `data` side, hold, requests, drive setup | It agrees with the code |
| M5 | Lab results written back to the design pages | No NOT VERIFIED is left for the released modules |

## Before any module is released

1. Its contract tests and lab tests have passed, with versions and dates.
2. The security page lists its rights and calls.
3. The guide has its hand steps, and a way to do every step without Trailboss.
4. It is marked preview until a first real wave has closed.

## What the accepted documents need when the owner agrees

| Document | Change |
| --- | --- |
| [Design](/trailboss/design) | Console and API table, modules, file module name, build order |
| [Specification](/trailboss/specification) | Task M4 |
| [Decision record](/trailboss/decisions) | New records: hosting and sign in, web service, tool worker, copy contract, drive setup, each target |
| [Migration modules](/trailboss/modules) | Module manifest, kinds of data target |
| `AGENTS.md` | The language exception for the API, if agreed |

They are not changed now, because nothing on these pages has been accepted.
