# Research: the API calls (#121)

Written 2027-01-01. Done when, from the issue: "The API gives the same answers as the files on recorded test data". Needs #119 and #120.

## Shape

| Option | Gives | Costs |
| --- | --- | --- |
| **A. Resource style HTTP with JSON, path version `/api/v1`. Recommended** | Any script or ticket tool can call it. Easy to test | Several calls to draw one screen |
| B. One call that returns everything | Simplest to build | Grows with the wave. No way to page a journal |
| C. GraphQL | Caller picks fields | A library and a query limit to secure, for one console |

The path version is the version of the calls. `schema` inside a body is the version of the file it came from ([File versions](/trailboss/research/file-versions)). They move on their own.

## Calls

All need `Trailboss.Read`, except the writes.

| Call | Answer from |
| --- | --- |
| `GET /api/v1/waves` | `plan` listing and `status.json` |
| `GET /api/v1/waves/{wave}` | Counts for each step, window, stopped, appliances, from `status.json` |
| `GET /api/v1/waves/{wave}/servers` | One row for each server: server move and data copy side by side |
| `GET /api/v1/waves/{wave}/servers/{server}` | The same row, its steps (from the plan and the step table) and what is waited for |
| `GET /api/v1/waves/{wave}/servers/{server}/journal?after={seq}&limit={n}` | Journal lines |
| `GET /api/v1/alerts` | Alerts in `status.json` |
| `GET /api/v1/switch` | Run or stopped, worked out from `approvals/_switch/` by the same rules as `Get-HCSStopSwitch`, with the file that decided it. The newest file does not always decide: a `resume` that is not valid is passed over |
| `GET /api/v1/waves/{wave}/approvals` | Approval files, each with why it is ignored, if it is. Includes "written in my name" |
| `POST /api/v1/waves/{wave}/approvals` | Writes one approval file (#123) |
| `POST /api/v1/switch` | Writes `stop` or `resume` (#123) |

There is no call to change a plan, a journal, a status or an evidence blob, and none that calls Azure.

## Rules

| Topic | Rule |
| --- | --- |
| Same answers as the files | State comes from `status.json` and journal lines come from the journal. The API does not work out state again. Today two functions fold a journal (`Read-HCSJournal` in the monitor, `Get-HCSServerState` in the controller); a third would drift |
| Age | An answer taken from `status.json` holds `asOf`, the time that file was written. The monitor writes it every five minutes, and it is older if the monitor has failed, or absent if it never ran. An answer read straight from a plan, journal or approval says when it was read. The console shows the age |
| Errors | `application/problem+json` [A1] |
| Polling | `ETag` on each read, and `304` when nothing changed. The console asks every 30 seconds. A push service (SignalR) is not worth another resource for data that changes every five minutes |
| Names in paths | Accept only waves and servers that are in the plan listing. Never build a blob path from unchecked text |
| Data copy | `status.json` has the last copy pass, not live progress or errors. The design asks for state, progress, errors and what is waited for for any copy tool. That needs the file module to report them into `status.json`. Until it is built, the API says "not reported" and does not invent it |
| Secrets | Nothing the redaction in the specification removes is added back. No addresses or IDs that `status.json` leaves out are added |

## How "same answers" is tested

Record a set of made up blobs (plan, journal, approvals, status). The router is a function that takes a store and a request, as the engine takes a store today, so tests run with the in memory store and no Azure. For each call, the test compares the answer with the files. Add the recorded set to `samples/trailboss/`.

## Build tasks

1. OpenAPI 3 file for the calls above. It is the API reference for #117.
2. Router and read handlers in `src/trailboss/api/`, with Pester tests on the recorded set.
3. Token and role check in front of every handler (from #120).
4. Problem answers, `ETag` and paging.
5. Lab test of the whole path from the private network to the monitor VM.

## Open

Whether the API needs its own record of who read what: not recommended in the first build. Owner may ask for it.

## Sources

| ID | Page | Read |
| --- | --- | --- |
| A1 | [RFC 9457, problem details](https://www.rfc-editor.org/rfc/rfc9457.html) | 2027-01-01 |
