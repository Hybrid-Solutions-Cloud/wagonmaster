# Research: application checks after cutover (#129)

Written 2027-01-01. The issue asks for a design with sources before code. Today gate G5 is a person saying the server works. Nothing tests it.

## Options

| Option | Gives | Costs and limits |
| --- | --- | --- |
| **A. Declared checks (name resolves, TCP port opens, web address answers with an expected status or text) run by the monitor. Recommended** | No agent, no new Azure rights. Repeats by itself. Same check before and after | Tests only from where the monitor sits, so the customer opens those paths. Proves reachability, not that the application works |
| B. A customer script run inside the VM with Run Command | Sees services and local ports | Runs as System [K1], needs a write right on the VM, output is limited to the last 4 KB unless sent to a blob [K2]. A script in a file is code to review and pin by hash. The monitor only reads, so the controller would run it |
| C. Network Watcher connection monitor | TCP, ICMP and HTTP tests between sources and destinations, with history [K3] | An extension on each source, and Azure Monitor data and alerts to set up |
| D. Application Insights standard tests | Web checks with certificate checks | Needs the address reachable by the test; for non public ones Microsoft says to monitor a signal from inside [K4] |
| E. The application owner checks and says so | Knows what "works" means | Already there (G5). Not repeatable |

**Recommendation:** A now, E stays as the gate. B later, only for a customer who asks. C and D are the customer's monitoring tools, not part of Trailboss.

## Design of A

- Checks are written by the application owner: server, name, type, target, expected result, time limit.
- Run the checks **before** cutover too. A check that fails before the move is shown as "failed before the move" and does not count against it.
- Results go to `status.json` and alerts, and are shown beside G5. **They never open G5 and never stop or reverse anything.**
- Targets come only from the reviewed file. The monitor does not follow redirects to another host, sends no credentials and stores no response body, only pass, fail, status code and time.
- A check that signs in to an application is out of scope: it would put application passwords in Trailboss.

**Where the checks are written.** In the plan file, any edit changes the plan hash and voids approvals, and needs a plan schema change. **Recommended:** a separate `plan/<wave>/checks.json` with its own `schema`, whose hash is recorded with each result. The price: checks are not covered by the plan review, so the guide asks a second person to read them. Owner decision.

## What it needs

Network paths from the monitor VM to each target, opened by the customer. Nothing is opened by Trailboss.

## Build tasks

1. Format and validation of `checks.json`, with an example.
2. Check runner in the monitor, with time limits and a cap on how many run at once.
3. Results in `status.json`, alerts, and the [report](/trailboss/research/signoff-report).
4. Tests with a local listener; lab test before and after a move.
5. Security page: the monitor now connects to application addresses.

## Sources

Read 2027-01-01, passages from Microsoft Learn search.

| ID | Page |
| --- | --- |
| K1 | [Action Run Command, restrictions](https://learn.microsoft.com/azure/virtual-machines/windows/run-command#restrictions) |
| K2 | [Managed Run Command](https://learn.microsoft.com/azure/virtual-machines/windows/run-command-managed) |
| K3 | [Connection monitor overview](https://learn.microsoft.com/azure/network-watcher/connection-monitor-overview) |
| K4 | [Availability tests, disconnected or no ingress](https://learn.microsoft.com/azure/azure-monitor/app/availability#testing-behind-a-firewall) |
