# Research: sign off report for a wave (#130)

Written 2027-01-01. The issue: a report per wave built from the journal, showing what moved, what was approved, by whom and when.

## Options

| Option | Gives | Costs |
| --- | --- | --- |
| **A. A script that reads plan, journal (with the run log), approvals, status and evidence and writes one JSON record and one offline HTML page. Recommended** | Works without the console. The page can be printed to PDF and handed over | One more script |
| B. Built in the browser by the console | Reuses Waypoint's print and Word writers | Only exists once the console does |
| C. Waypoint opens a report file | One viewer | Waypoint reports on exports; a second file type widens it for one report |

A first; the console later shows the same record and can reuse the Word writer.

## Content

| Part | From |
| --- | --- |
| Wave, plan hash, every plan version used, plan review | `plan`, journal, approvals |
| Each server: moved, when started and ended, old and new VM names | Journal `done` for A3 and A4, plan |
| Each gate: who, side, when, window, note | Journal `intent` lines hold approval IDs; the approval files hold `by` and `at` |
| **Everything that was not normal:** stopped and cleared (with reason), done by hand, withdrawn approvals, ignored files, stop switch use | Journal, approvals, run log |
| **Not moved**, and the recorded reason | Plan minus journal. The reason comes from stops, holds and the run log; where none is recorded the report says so |
| File servers: copy passes and copy check result | Confirmations, evidence summary |
| Application checks, when #129 exists | Check results |
| What this report cannot prove | `by` is typed text ([specification 5.4](/trailboss/specification#_5-4-the-limit-of-this-method)), unless object IDs or storage logs are used |
| Customer and delivery signature lines | Blank |

## Rules

- A report on an unfinished wave says "interim" on every page.
- A line it cannot read, or an unknown version, is listed as a gap. It is never left out silently.
- The record lists each input file with its SHA-256, so a later change to a file shows. This is not a signature.
- Values are written into the page as text. The page loads nothing from the network.
- Evidence is linked by name only. It is not copied in, because it holds file names.
- The person running it needs read on `plan`, `journal`, `approvals`, `status` and `evidence`. No person's role gives that today: approvers can only add to `approvals`, and only delivery approvers read `evidence` ([rights table](/trailboss/specification)). The build adds a read right for whoever writes the report.

## Build tasks

1. Record format with `schema`, and a sample wave.
2. `New-WagonmasterTrailbossReport.ps1` with Pester tests on the sample, including a stopped, a by hand and an unfinished server.
3. HTML page with print styles.
4. Guide: when to run it and where to keep it. Retention of the source containers is the customer's.
5. Later: `GET /api/v1/waves/{wave}/report` and a console page.

## Decisions for the owner

Whether "signed off" needs a new approval kind (`waveSignOff`) so the sign off itself is on record. Recommended: yes, later, after the report exists. Until then the printed page is signed by hand.
