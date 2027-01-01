# Research: operating guide, security page and API reference (#117)

Written 2027-01-01. Done when, from the issue: "An engineer who did not build it does a dry run from the guide". Needs #112. This page is the outline and plan. The pages themselves are written after the lab work, because a guide written before the lab would describe behaviour nobody has seen.

## Form

| Option | Verdict |
| --- | --- |
| **Pages on this site, in `docs/trailboss/`. Recommended** | Versioned with the code, searchable |
| A document file for download | Drifts from the code |
| Readme files only | Too little for someone who did not build it |

For the API reference: **an OpenAPI 3 file kept in `src/trailboss/api/` as the source**, with a test that every route is in it, and a page that lists the calls. Writing the reference by hand is the alternative; it goes stale.

## Operating guide outline

1. What it does and does not do. The three parts and the modes.
2. Before you start: people, sides, roles, network paths, versions.
3. Install: plan tool, storage, identities, rights, monitor, controller. Each step with its check.
4. Make and review a plan.
5. **Dry run.** Monitor only, then `-DryRun`.
6. Run a wave: each gate, who gives it, what to look at first.
7. Cutover night: windows, the stop switch, what jobs in Azure do after a stop.
8. When a server stops: each reason, what to read, how to clear.
9. By hand: any step from the portal, then `doneByHand`.
10. File servers and the copy check.
11. After the wave: complete, report, remove roles.
12. Upgrade order: readers before the writer. Remove.

## Security page

The [security page](/trailboss/security) already has the rights matrix. Add:

| Section | Content |
| --- | --- |
| Identities | API identity, app registrations and roles, what each can and cannot write |
| Network | Every call, from where to where, including browser to API and API to storage. "Nothing connects in" gains its one exception |
| What each attacker gets | Controller VM, monitor VM, API, an approver's sign in, the Teams webhook, write access to the code or image |
| Data | What is stored, where names and file names appear, retention |
| Limits | `by` is text unless storage logs or object IDs are used |
| Review | Date, who reviewed, findings, against OWASP API Top 10 for the API |

## Dry run test for the guide

An engineer who did not build it, a clean lab, the guide only. Every time they ask a question or guess, it is written down as a fault in the guide. Pass: they install, plan, dry run one wave, press stop, and clear one stopped server without help.

## Build tasks

1. Guide pages in the outline's order, from what the lab tests (#112) actually showed.
2. Security page additions. The API sections only when the API exists.
3. OpenAPI file and reference page (with #121).
4. Run the dry run test, fix what it finds, record it on the issue.

## Open

Who does the dry run (owner). Whether the guide ships without the API part first: recommended, so #117 is not held by the later stage.
