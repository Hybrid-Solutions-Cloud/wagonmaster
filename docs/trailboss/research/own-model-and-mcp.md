# Research: your own model and MCP servers (#101)

Written 2027-01-01. The issue has three parts and asks which comes first. It is done when a design is agreed in [the Waypoint plan](/waypoint/plan) and the first piece is built. This page is the proposed design. Nothing is built, and the plan is not changed until the owner agrees.

## Which part first

| Part | Gives | Risk | Order |
| --- | --- | --- | --- |
| **Waypoint data as a read only MCP server** | Any MCP client the user already has can ask about an export. Waypoint holds no key and makes no model call | The client may send what it reads to its model | **First** |
| Connect a model inside Waypoint (OpenAI compatible, Azure OpenAI, Ollama) | Questions and summaries inside the report | Breaks "one offline file, no network". Keys in a browser. Cross origin rules | Second, if still wanted |
| Bring your own MCP servers into Trailboss | Other tools beside the controller | A model choosing tools beside a thing that moves servers | Not planned. Never in the controller |

## How the MCP server runs

| Option | Verdict |
| --- | --- |
| **Local process over stdio, started by the user's client, reading one export file. Recommended** | No port, no sign in to build |
| Local Streamable HTTP | The specification requires checking the `Origin` header and says to bind to localhost and authenticate [M2]. More to get wrong for no gain |
| Hosted, over HTTP with OAuth | A service with customer data in it. Not for the first build |

The current specification is revision 2026-07-28 [M1]. The stdio trust model means the client and server share one trust domain; the protocol is not a sandbox [M3].

**Language.** TypeScript, in `src/waypoint/mcp/`, reusing Waypoint's reading of an export so the numbers match the report. A PowerShell server would write that logic a second time. The TypeScript packages are `@modelcontextprotocol/server` (2.6.0 on npm on 2027-01-01) and the older `@modelcontextprotocol/sdk` (1.32.3). Which to use is settled at build time; NOT VERIFIED which clients accept the 2026-07-28 revision.

## What it exposes

| Tool | Returns |
| --- | --- |
| `list_sections` | Sections in the export and row counts |
| `get_summary` | The same totals the report shows |
| `get_rows` | Rows of one section, with a filter and a row limit |

Read only. No tool writes a file, opens a network connection or takes a path from the model: the export is given on the command line. Trailboss data is not exposed in the first build. Later, if wanted, through the API's read calls with the user's own sign in.

## Rules for privacy and safety

- Off unless the user adds it to their client. Nothing in Waypoint turns it on.
- The page says plainly: **whatever the server returns may be sent to the model your client uses.** Exports hold server names, addresses and subscription IDs.
- An option to mask addresses and IDs before they are returned, on by default.
- Names, tags and notes in an export are written by other people and can hold text meant to steer a model. Results mark them as data, and the server has no tool that could do harm with that.
- No key is stored or asked for in the first part.
- Model answers are not Azure Migrate results and do not replace them. The page says so.
- The user pins the version and can run it with no network access [M3].

## If the second part is built

| Point | Finding |
| --- | --- |
| Ollama | Offers an OpenAI compatible `/v1/chat/completions` with tool calls [O1]. It allows browser calls from `127.0.0.1` and `0.0.0.0` by default, other origins need `OLLAMA_ORIGINS` [O2]. NOT VERIFIED what a page opened from a file needs |
| Azure OpenAI | A v1 endpoint that takes the OpenAI shape, with Entra ID or a key [O3] |
| Keys | Held in memory for the session only. Never saved into the file or the report |
| Before each send | Show what will be sent and to where, and wait for a yes |
| Output | Shown as text, labelled as model output, never mixed into report tables or exports |
| Offline file | The connected feature should be a separate build, so the plain report keeps its promise of no network |

## Build tasks for the first part

1. Agree this page; move it into the Waypoint plan.
2. Server with the three tools, masking on by default, tests on the sample export.
3. Docs page: how to add it, what it returns, what leaves your computer.
4. Security review, including a hostile export (very large values, instructions in tags).
5. Package and version. Publishing to a registry is a release, so the owner decides.

## Decisions for the owner

Order of the parts. Masking default. Whether to publish a package or only ship the source. Whether the offline promise may be split into two builds later.

## Sources

Read 2027-01-01.

| ID | Page |
| --- | --- |
| M1 | [Model Context Protocol specification](https://modelcontextprotocol.io/specification/latest) |
| M2 | [Streamable HTTP transport, 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http) |
| M3 | [Local server security](https://modelcontextprotocol.io/docs/2026-07-28/tutorials/security/local-server-security) |
| O1 | [Ollama OpenAI compatibility](https://docs.ollama.com/api/openai-compatibility) |
| O2 | [Ollama FAQ](https://docs.ollama.com/faq) |
| O3 | [Azure OpenAI v1 API](https://learn.microsoft.com/azure/foundry/openai/api-version-lifecycle#code-changes) (passage) |
