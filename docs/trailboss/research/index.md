# Research: later targets and modules

::: info Research
Part of the [Trailboss design](/trailboss/design). Nothing on these pages is built or tested, and nothing was run against Azure or VMware. Last updated 2027-01-01.
:::

The [full design](/trailboss/full-design/) turns this research into one design. Where the two differ, the full design is the newer recommendation.

Each page says how the work would be done, the options with a recommendation, what it needs, what only a lab test can prove, and the build tasks. Every recommendation is a proposal until the owner accepts it. Many Microsoft and vendor facts were read as search passages rather than full pages: each page's source table says which. Check those again before building on them.

| Page | Issues | Proposal in one line | Lab tests |
| --- | --- | --- | --- |
| [VMware to Azure and target choice](./vmware-to-azure-and-target-choice) | #81, #39 | One offline target choice part that uses Microsoft's assessment results and never picks silently | TC |
| [Azure VMware Solution](./azure-vmware-solution) | #124, #82 | VMware HCX driven by Trailboss, operator mode as fallback; planning report from the AVS assessments | AV |
| [Azure Local](./azure-local) | #125, #37, #38 | Readiness and the Surveyor files first; the Run module later on the `Az.Migrate` local commands | AL |
| [Hyper-V](./hyper-v) | #126, #83 | Planning from discovery data; Run with Veeam and VMM adapters | HV |
| [Databases](./databases) | #127 | SQL Server first through Database Migration Service, after a lab test | DB |
| [What can control Azure Catalyst](./azure-catalyst-control) | None yet | Drive the replication items directly, read the wave runs, poll, and treat going back as starting the old server again | CC |
| [More file modules](./file-modules) | #118, #135, #128 | Azure Files and managed disk as sources of the Windows module; SMB to Azure Files next | FM |

## Suggested order

Work that only reads an export needs no Azure rights and no lab: target choice (#39, #81), Azure Local readiness and Surveyor files (#37, #38), then the AVS and Hyper-V reports (#82, #83). The Run modules and the database module wait for a lab.

Each page ends with, or lists, its open questions for the owner.
