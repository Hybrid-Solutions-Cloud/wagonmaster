# Research: console, approvals and stop switch (#122, #123)

Written 2027-01-01. #122 is done when "It works on the sample data". #123 is done when "The controller accepts an approval given in the console, and a person without the role is refused". #123 needs #111, #121 and #122, and a security review before it ships.

## Reusing Waypoint (#122)

| Option | Gives | Costs |
| --- | --- | --- |
| **A. A second Vite app in `src/trailboss/console/` that imports `DataTable`, theme and router from the Waypoint app. Recommended** | One table and one look. Nothing moves today | A change to Waypoint can break the console, so the tests of both run in one job |
| B. Move shared parts into their own package first | Clean boundary | Churn in Waypoint for a console that does not exist yet. Do it if A gets tangled |
| C. Copy the components | Independent | Two copies that drift |
| D. Add live pages to Waypoint | One app | Rejected by [decision 6](/trailboss/decisions#decision-6-front-end-and-api): Waypoint needs no server and no rights |

`DataTable.tsx` also imports Waypoint's router and export writers, so the console takes those with it. Waypoint's output must stay one offline file: the console is built separately and adds nothing to it.

## Screens

| Screen | Shows |
| --- | --- |
| Wave board | Servers by step, counts, window, stopped, stop switch, age of the data |
| Server | Server move and data copy side by side, steps, what is waited for and from whom, journal |
| Approvals | What is waiting for me, and **everything written in my name**, with the reason any file is ignored |
| Alerts | From `status.json` |
| Sign off | The [report](/trailboss/research/signoff-report) for a wave |

Rules: every value and every note is shown as text, never as HTML. A screen older than 15 minutes says so in words, because the controller will not start a move then either.

**Sample mode.** The console can run against a file of recorded API answers, with no sign in and no server. That is how #122 is tested and shown, and it stays read only.

## Sign in library

`@azure/msal-react` 5.9.2 accepts React `^19.2.1` (and 16.8 to 18) as a peer, and needs `@azure/msal-browser` 5.32.1 or later 5.x (npm registry, read 2027-01-01). Waypoint is on React 19.3.1. Authorization code flow with PKCE [C1]. Refresh tokens for a single page app last 24 hours [C2], so an approver may be asked to sign in again in a long cutover. The guide must say so.

## Approvals and stop switch (#123)

The console writes the same files as `New-WagonmasterApproval.ps1`. The controller does not change to accept them, except for `byId` if plan schema 2 is agreed ([sign in](/trailboss/research/api-hosting-and-sign-in#matching-a-person-to-an-approver)).

The API, not the browser, sets `by`, `byId`, `at`, `wave` and `planHash`, takes `id` from the request key below after checking its form, and checks the content with the same `Test-HCSApprovalContent` the controller uses. One piece of code, two callers.

| Step | Rule |
| --- | --- |
| Before the write | The page shows wave, servers by name, gate, side, window and plan hash. The person types or ticks a confirmation |
| Plan changed since the page was drawn | The request holds the hash the person saw. If it differs from the current one, refuse |
| Person lacks the role | `403`, and nothing is written |
| Person has the role and is not in the plan's approvers for that gate | `403` with the reason. The controller would ignore the file anyway |
| G3 and G4 | Need a look at the journal or a copy check ID, as the script does today |
| Double click or retry | The request holds a key made by the browser; the API uses it as the file `id`, and `PutNew` refuses a second write |
| Stop | One press and a reason. Any approver. Resume needs a delivery approver, as now |
| Telling people | The monitor posts each new approval to Teams with who, gate and servers, so a forged or mistaken one is seen. This is a new alert row |

The stop switch must not depend on the console. The script stays, and the guide says to use it when the console is down.

## Security review for #123

Check against the OWASP API Security Top 10, 2023 [C3]. The ones that bite here: API1 object level authorization (a wave or server the person has no gate for), API2 authentication, API5 function level authorization (read role calling a write), API6 sensitive business flows (automated approving), API8 misconfiguration (public access left on). Who reviews is an owner decision; it should not be the person who wrote it.

## Build tasks

#122
1. App skeleton with the shared imports and one CI job that builds and tests both apps.
2. Recorded sample answers, from the same set as the API tests.
3. Wave board, server page, alerts. Tests with vitest on the sample set.

#123

4. Plan schema 2 with approver object IDs, if agreed, in Plan tool and tests.
5. `POST` handlers, reusing the controller's check, with the rules above and a test for each.
6. Approval and stop pages, and "written in my name".
7. New monitor alert for a new approval.
8. Security review, findings fixed, security page updated.
9. Lab: the controller accepts a console approval; a person without the role is refused.

## Sources

Read 2027-01-01.

| ID | Page |
| --- | --- |
| C1 | [Authentication flows, authorization code](https://learn.microsoft.com/entra/identity-platform/msal-authentication-flows#authorization-code) (passage) |
| C2 | [Third party cookies and single page apps](https://learn.microsoft.com/entra/identity-platform/reference-third-party-cookies-spas) (passage) |
| C3 | [OWASP API Security Top 10, 2023](https://api-security.owasp.org/editions/2023/en/0x11-t10/) |
