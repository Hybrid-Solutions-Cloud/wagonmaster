# Research: ticket and change tools (#131)

Written 2027-01-01. The issue: open, update and close tickets and change records from a wave.

## Options

| Option | Gives | Costs |
| --- | --- | --- |
| 0. A `changeReference` for each wave, typed by a person, shown in alerts and the report | Links the two records today | Nothing is opened or closed automatically |
| 1. The monitor posts versioned events (wave started, server moved, server stopped, wave finished) to one address. The customer's workflow tool turns them into tickets | Works with any tool. Trailboss holds no ticket tool logic. Same pattern as the Teams webhook | The customer builds the mapping |
| 2. A direct adapter in Trailboss for one named tool | Works out of the box for that tool | One adapter to build and keep for each tool, with its credentials |
| 3. The ticket tool reads the Trailboss API | Nothing new goes out | Needs the API, and a network path into it |

**Recommendation:** 0, then 1, then 2 only for a tool the owner names. 3 comes free with the API.

## Rules for any of them

- A ticket tool **never opens a gate**. An approved change record is not an approval file. Changing that would make the ticket tool an approver, and it is an owner decision.
- A ticket tool that is down never delays or blocks a migration. Events are kept and sent again.
- Each event has an ID, so a repeat updates the same ticket and does not open another. A server event is made from wave, server, kind and journal `seq`. A wave event has no server or `seq`, so it is made from wave, plan hash and kind.
- No address, Azure or machine ID or file name is sent. Server names, states, the event ID and the change reference are. The guide says what leaves.
- The address and any credential are kept in Key Vault, as the Teams webhook is.

## Notes on three tools

| Tool | Found | Not verified |
| --- | --- | --- |
| Azure DevOps work items | REST API, and a managed identity or service principal can call it, so no stored secret [T1] | Which work item type a team uses for changes |
| ServiceNow | Change Management API creates change requests with `POST /sn_chg_rest/change`; write calls list the roles `change_manager`, `itil` or `admin` [T2] | How its sign in would work for an unattended service in a given release, and update and close calls: the page was read only in part |
| Jira and Jira Service Management | Nothing was confirmed | NOT VERIFIED: the REST calls, sign in and scopes. The Atlassian reference pages could not be read in this research |

## Build tasks

1. `changeReference` in the wave's data, shown in alerts, status and report.
2. Event format with `schema`, an outbox so nothing is lost, and the send from the monitor.
3. An example workflow that turns events into tickets, in the docs.
4. Adapter for the named tool, after a short research of its current API and sign in, with its own tests against recorded answers.

## Decisions for the owner

Which tool first. Whether an event should be allowed to carry server names outside the tenant. The owner has answered that a ticket tool never opens a gate.

## Sources

Read 2027-01-01.

| ID | Page |
| --- | --- |
| T1 | [Service principals and managed identities in Azure DevOps](https://learn.microsoft.com/azure/devops/integrate/get-started/authentication/service-principal-managed-identity) (passage) |
| T2 | [ServiceNow Change Management API](https://www.servicenow.com/docs/r/api-reference/rest-apis/change-management-api.html) (first part of the page) |
