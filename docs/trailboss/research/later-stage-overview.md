# Later stage research: overview

Research and plan for issues #117, #119, #120, #121, #122, #123, #129, #130, #131, #134 and #101. Written 2027-01-01. No product code was written, nothing was deployed and no call was made to Azure.

Everything here is a recommendation. Nothing is decided until the owner says so. The [decision record](/trailboss/decisions) is not changed by these pages.

## Pages

| Page | Issues | Recommendation in one line |
| --- | --- | --- |
| [File versions](/trailboss/research/file-versions) | #119 | A whole number `schema` in every file and line. Each reader says what refusing means, and it fails closed |
| [API hosting and sign in](/trailboss/research/api-hosting-and-sign-in) | #120 | On the monitor VM, for the length of the migration. No hosted service. Entra ID app roles. Writes go to storage as the signed in person |
| [API calls](/trailboss/research/api-calls) | #121 | A small HTTP API over the files, reusing the readers the monitor has |
| [Console, approvals and stop switch](/trailboss/research/console-and-approvals) | #122, #123 | A second React app that imports Waypoint components. Approvals are the same files as today |
| [Start, pause and retry](/trailboss/research/control-requests) | #134 | Requests are files the controller can read and cannot write. "Hold" and "pause replication" are two different things |
| [Guide and security page](/trailboss/research/guide-and-security-page) | #117 | Outlines for the operating guide, security page and API reference, and the dry run |
| [Application checks](/trailboss/research/application-checks) | #129 | Declared checks run by the monitor, before and after the move. They advise, a person approves |
| [Sign off report](/trailboss/research/signoff-report) | #130 | A script that joins journal, approvals and plan into one record and one offline page |
| [Ticket and change tools](/trailboss/research/ticketing) | #131 | A change reference first, then one outgoing event feed, then one direct adapter |
| [Own model and MCP](/trailboss/research/own-model-and-mcp) | #101 | First a read only MCP server over an export, on the user's own computer |

## Order and what blocks what

| Step | Work | Needs first |
| --- | --- | --- |
| 1 | #119 versions | #106 |
| 2 | #120 choice accepted by the owner | #119 |
| 3 | #121 read calls | #119, #120 |
| 4 | #122 console, read only | #121 |
| 5 | #123 approvals and stop switch | #111, #121, #122 |
| 6 | #134 hold, pause, start, retry | #111, #121, #123 |
| Any time after the journal is versioned | #130 report | #119 |
| Any time after the monitor is tested in the lab | #129 checks, #131 change reference | #112 |
| Last | #117 guide | #112, and the API if it is to be documented |
| Separate | #101 | Nothing in Trailboss. It starts on Waypoint |

## Things found that need attention

| Found | Why it matters | Page |
| --- | --- | --- |
| A reader that only ignores a file it does not understand is safe for an approval and unsafe for a hold | An older controller would carry on through a hold | [Control](/trailboss/research/control-requests) |
| The [specification](/trailboss/specification#_3-storage) lists "holds" in `approvals`, and no file kind or code for a hold exists | Pause has no mechanism today | [Control](/trailboss/research/control-requests) |
| `by` in an approval and approvers in a plan are sign in names. Microsoft says not to authorize with those claims | The API must match people by object ID | [Hosting and sign in](/trailboss/research/api-hosting-and-sign-in) |
| The journal is folded into a state in two places (`Read-HCSJournal` and `Get-HCSServerState`) | A third copy in the API would drift | [API calls](/trailboss/research/api-calls) |
| PowerShell 7.4 reached end of support on 10 November 2026 | The API should target 7.6, and the scripts' stated minimum should be checked | [Hosting](/trailboss/research/api-hosting-and-sign-in) |

## Owner's answers, 2027-01-01

| Question | Answer |
| --- | --- |
| May approvals be given through the API? | **Yes**, now that there is an API. As the signed in person, and after the security review in #123 |
| May a ticket tool open a gate? | **No** |
| Should the first version for Azure VMware Solution and Hyper-V targets only track steps a person does? | **No. Include as much automation as possible now.** A person's step, checked by Trailboss, stays only where no tool can be driven |

## Decisions only the owner can make

Each page explains its own. The recommendation is in brackets.

1. Accept the hosting and sign in choice, or drop the "one API for both" requirement and let the console read storage directly. (Accept.)
2. Add approver object IDs to the plan file, as plan schema 2. (Yes.)
3. May the API offer approvals? **Answered: yes**, as the signed in person, after the security review in #123.
4. Offer real replication pause as well as hold. (Yes, after a lab test.)
5. Where application checks are written: in the plan file or in their own file. (Own file.)
6. Which ticket tool gets the first direct adapter. (The owner names it. None before that.)
7. May a ticket tool ever open a gate? **Answered: no.**
8. Which of the three parts of #101 is built first. (The MCP server.)
9. Is there any recorded Trailboss data that must stay readable when versions are added? (No, nothing is released.)
