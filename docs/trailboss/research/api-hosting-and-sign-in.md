# Research: where the API runs and how people sign in (#120)

Written 2027-01-01. Done when, from the issue: "The choice and its sources are in the decision record". This page is the research and a proposed record. The owner accepts it before it goes into the [decision record](/trailboss/decisions). Needs #119.

## Requirements taken from the design

Private to the customer's network. Apart from the controller and monitor VMs, because code on a VM can use every identity on it ([design](/trailboss/design#console-and-api-later-stage)). Sign in with Entra ID. Roles to read, approve and stop. PowerShell 7. Reuse of the checks that already exist (`Test-HCSApprovalContent`, the readers). Nothing needs it for a migration to run (R18).

## Hosting options

| Option | For | Against |
| --- | --- | --- |
| **A. Azure Functions, PowerShell, Flex Consumption. Recommended** | PowerShell is a supported language, so the existing code runs as it is [H1][H2]. Inbound private endpoint and outbound virtual network integration [H3][H4]. Built in sign in [H6]. No server to patch | Modules must be shipped with the app, managed dependencies are not supported [H2]. Needs its own host storage account [H5]. Not in every region (check before choosing). Delay on first call after idle: NOT VERIFIED, not measured |
| B. Azure Functions, Premium plan | Same code, warm instances, also has private endpoints [H3] | A plan that is paid for when idle. Take it if A is not in the region or the first call delay is not acceptable |
| C. App Service web app | Private endpoint and virtual network integration, Basic plan and up [H7][H8] | We have found no built in PowerShell stack, so it would mean our own container image to build and patch. NOT VERIFIED that none exists |
| D. Container Apps | Private endpoints, managed identity, built in sign in [H9][H10] | Our own image with our own PowerShell web server. An image to patch and a registry to run |
| E. A third small VM | Same tools as the controller | An operating system and a web server to look after. TLS certificate by hand |
| F. On the monitor or controller VM | Nothing new | **Rejected.** A fault in the web code would have that VM's identity |
| G. No server: the console is static files and the browser reads and writes Blob storage with the person's token | Nothing to host but files, no API identity at all. Storage has CORS rules for browsers [H11] | Breaks "one API for both" (R20): scripts and ticket tools get no API. Every rule is written again in TypeScript. This is the honest alternative if R20 is dropped |

**Proposed shape for A.** One function app in its own resource group. Private endpoint in, public access off. Virtual network integration out, to the storage private endpoint. It serves both the API and the console's built files, so there is one address and no CORS. Host storage is a separate account, reached with a managed identity, shared key off [H5]. PowerShell 7.6: 7.4 reached end of support on 10 November 2026 [H12] and Functions lists 7.6 [H1]. The integration subnet is delegated to `Microsoft.App/environments`, and Microsoft strongly recommends /27 or larger [H4].

The controller's identity gets no role on this resource group, for the same reason it has none on the storage account's group: whoever can change the API's code can act as its users.

## Sign in

| Topic | Recommendation | Source |
| --- | --- | --- |
| Registration | Two app registrations: the API (defines roles and a scope) and the console (single page app, authorization code with PKCE) | [S1][S2] |
| Roles | App roles `Trailboss.Read`, `Trailboss.Approve`, `Trailboss.Stop`, assigned to users or groups. Assigning to a group needs Entra ID P1 or P2. Without it, assign users one by one | [S3][S4] |
| Who is let in | Built in sign in allows any user of the tenant by default, so the code checks the role on every call. Also turn on "assignment required" for the app | [S5] |
| Token checks | Audience, issuer, tenant, expiry, scope and role. Only tokens in the `Authorization` header are accepted, never a session cookie, so another web page cannot make the browser send a write | [S6] |
| Who the person is | `tid` and `oid`. Microsoft says not to use `email`, `preferred_username`, `unique_name` or `upn` for authorization | [S6] |
| Extra sign in check for approve and stop | Optional: Conditional Access authentication context. Needs Entra ID P1 | [S7] |

**A role does not replace the plan.** The role lets a person call the write. The plan file's `approvers` still says which gates and which side, and the controller still checks it.

## How the API writes

| Option | What an attacker who owns the API gets | Verdict |
| --- | --- | --- |
| **The API swaps the person's token for a storage token (on behalf of flow) and writes as that person** | Only what the people whose tokens reach it could do, for as long as those tokens and any refresh tokens stay valid. Storage checks the person's own role | **Recommended** |
| The API writes with its own identity that may add to `approvals` | Any approval, in any name, at any time | Rejected |

- The on behalf of flow works for users, not for apps, and uses delegated permissions only [S8].
- The API needs no secret: a user assigned managed identity can be the app registration's federated credential [S9].
- The person needs the storage role as well as the app role. The design's approvers group already has add rights on `approvals`.
- With `StorageBlobLogs` turned on, storage records the object ID of whoever wrote each blob [S10]. That is a record of who wrote each approval, which [specification 5.4](/trailboss/specification#_5-4-the-limit-of-this-method) says is missing. It is not a signature, and logging is best effort [S11], so an entry can be missing. It also needs a Log Analytics workspace, which the design does not otherwise need, so it stays optional.
- Reading uses the API's own identity with read on `plan`, `status`, `journal`, `approvals` and `control`. Not on `evidence`, which holds file names.

## Matching a person to an approver

The plan holds approver names, and `New-WagonmasterApproval.ps1` writes the sign in name into `by`. The API must not authorize on a name [S6].

**Recommended:** plan schema 2 adds `objectId` to each approver. The API matches `tid` and `oid` to it, and writes that approver's `name` into `by` and the object ID into `byId`. The controller's name check keeps working, and approvals written by script keep working. Without the change, the API would have to match on name. Do not ship approvals that way.

## Proposed decision record text

> **Where does the API run and how do people sign in?** Azure Functions (PowerShell 7.6) with a private endpoint, serving the API and the console. Entra ID sign in, app roles Read, Approve and Stop. Writes are made on behalf of the signed in person, so the API's identity cannot add an approval. What would change the answer: the region has no Flex Consumption (use Premium), or the customer forbids PaaS (use a third VM).

## What it needs from a customer

A subnet for the private endpoint and one for integration, private DNS, two app registrations with admin consent, a function app, a host storage account, and someone to assign roles. Nothing in this list is needed to run a migration.

## Build tasks

1. Owner accepts the record text.
2. `src/trailboss/api/`: function app skeleton, token and role check in one place, with tests on made up claims.
3. Bicep for app, host storage, private endpoints, identity. Rights added to `rights.json`.
4. Script that creates the two app registrations and roles, run by the customer. It signs in to Entra, so it is confirmed with the owner before it is run.
5. Lab test: on behalf of write with a person who has, and one who lacks, each role.
6. Security page entries (see [Guide and security page](/trailboss/research/guide-and-security-page)).

## Sources

Read 2027-01-01. "Passage" means the passage returned by Microsoft Learn search was read, not the whole page.

| ID | Page | How read |
| --- | --- | --- |
| H1 | [Functions PowerShell developer guide](https://learn.microsoft.com/azure/azure-functions/functions-reference-powershell) | Passage |
| H2 | [Flex Consumption plan](https://learn.microsoft.com/azure/azure-functions/flex-consumption-plan) | Passage |
| H3 | [Functions networking options](https://learn.microsoft.com/azure/azure-functions/functions-networking-options) | Passage |
| H4 | [Flex Consumption how to](https://learn.microsoft.com/azure/azure-functions/flex-consumption-how-to) | Passage |
| H5 | [Functions storage considerations](https://learn.microsoft.com/azure/azure-functions/storage-considerations), [infrastructure as code](https://learn.microsoft.com/azure/azure-functions/functions-infrastructure-as-code#create-storage-account) | Passage |
| H6 | [Authentication in App Service and Functions](https://learn.microsoft.com/azure/app-service/overview-authentication-authorization) | Passage |
| H7 | [App Service private endpoints](https://learn.microsoft.com/azure/app-service/overview-private-endpoint) | Passage |
| H8 | [App Service virtual network integration](https://learn.microsoft.com/azure/app-service/configure-vnet-integration-enable) | Passage |
| H9 | [Container Apps, Well-Architected guide](https://learn.microsoft.com/azure/well-architected/service-guides/azure-container-apps) | Passage |
| H10 | [Container Apps authentication](https://learn.microsoft.com/azure/container-apps/authentication) | Passage |
| H11 | [CORS for Azure Storage](https://learn.microsoft.com/rest/api/storageservices/cross-origin-resource-sharing--cors--support-for-the-azure-storage-services) | Passage |
| H12 | [PowerShell support lifecycle](https://learn.microsoft.com/powershell/scripting/install/powershell-support-lifecycle) | Passage |
| S1 | [Authorization code flow, single page apps](https://learn.microsoft.com/entra/identity-platform/v2-oauth2-auth-code-flow#redirect-uris-for-single-page-apps-spas) | Passage |
| S2 | [Third party cookies and single page apps](https://learn.microsoft.com/entra/identity-platform/reference-third-party-cookies-spas) | Passage |
| S3 | [Add app roles](https://learn.microsoft.com/entra/identity-platform/howto-add-app-roles-in-apps) | Passage |
| S4 | [Assign users and groups to an app](https://learn.microsoft.com/entra/identity/enterprise-apps/assign-user-or-group-access-portal) | Passage |
| S5 | [App Service with Entra, authorize requests](https://learn.microsoft.com/azure/app-service/configure-authentication-provider-aad) | Passage |
| S6 | [Validate claims](https://learn.microsoft.com/entra/identity-platform/claims-validation), [user identities in App Service](https://learn.microsoft.com/azure/app-service/configure-authentication-user-identities) | Passage |
| S7 | [Conditional Access authentication context](https://learn.microsoft.com/entra/identity-platform/developer-guide-conditional-access-authentication-context) | Passage |
| S8 | [On behalf of flow](https://learn.microsoft.com/entra/identity-platform/v2-oauth2-on-behalf-of-flow) | Whole page |
| S9 | [Managed identity as federated credential](https://learn.microsoft.com/entra/workload-id/workload-identity-federation-config-app-trust-managed-identity) | Passage |
| S10 | [Storage monitoring scenarios](https://learn.microsoft.com/azure/storage/blobs/blob-storage-monitoring-scenarios), [StorageBlobLogs](https://learn.microsoft.com/azure/azure-monitor/reference/tables/storagebloblogs) | Passage |
| S11 | [Monitor Blob storage](https://learn.microsoft.com/azure/storage/blobs/monitor-blob-storage) | Passage |
