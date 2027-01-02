# Full design: planning solutions

::: info Recommended, not built
Part of the [full design](/trailboss/full-design/). The [plan builder and check](/trailboss/plan) exist. Target choice, readiness and the reports on this page do not. All of it works on files and needs no right in Azure. Last updated 2027-01-01.
:::

## One pipeline, one report for each path

```mermaid
flowchart TB
  exp["Manifest export folder"] --> join["Join discovery and assessments by resource ID"]
  settings["Settings: paths allowed, which assessment counts"] --> rules
  overrides["Overrides, with who and why"] --> rules
  hosts["Hyper-V host list, from the owner"] --> hv
  join --> rules["Target choice: rules as data"]
  rules --> az["VMware to Azure"]
  rules --> avs["VMware to Azure VMware Solution"]
  rules --> azl["Azure Local readiness rules"]
  rules --> hv["Hyper-V readiness rules"]
  azl --> surveyor["Surveyor files"]
  az --> targets["targets.json and csv"]
  avs --> targets
  azl --> targets
  hv --> targets
  targets --> rep["One offline report for each path"]
  targets --> draft["Draft decision file"]
  draft --> person["A person completes it"]
  person --> plan["Plan builder, plan check, plan file"]
```

| Choice | Why this is our choice | How it gets done | Alternatives, and why not | What would change it |
| --- | --- | --- | --- | --- |
| **One reader and one rule engine for all paths** | The joins and the "not assessed" rules are the same | `src/trailboss/target/`: `Read`, `Choose`, `Report`. Each path adds a rule file and a report section | One tool for each path: four readers that drift | Nothing found |
| **Rules are data with a source and a date** | A rule can be checked and changed with no code. The report shows the link | JSON, one file for each path. A test fails if a rule has no Learn address | In code: policy is hidden | Nothing found |
| **Nothing is calculated that Microsoft or Surveyor calculates** | Two numbers for one thing end in an argument | Size, cost and suitability are copied with their settings and dates | Own sizing | Nothing: it is a rule of the repository |
| **Missing data gives "unknown", never "good"** | A missing column is not a pass | Every rule names its fields | Skip the rule in silence | Nothing |
| **The result is a draft. A person completes the decision file** | The target is a business choice | The draft refuses to build a plan until the open fields are filled | Straight to a plan | Nothing |

## Target choice (#39)

The order of rules, the first match wins: override, intent tag, fixed path, preferred target, SQL to a platform service, SQL on a VM, web app to App Service, Azure VM, conflict, none. The full table is in the [research](/trailboss/research/vmware-to-azure-and-target-choice#task-c-choice-rules-as-data-39). Each result names the rule, the assessment, the record and the values it read.

Which Run module a target leads to:

| Target | Run module |
| --- | --- |
| Azure VM | `vmware-agentless` |
| Azure VM, with data on a share or copied disk | `vmware-agentless` with a [file module](/trailboss/full-design/data-modules) |
| Azure SQL | [Database module](/trailboss/full-design/databases) |
| App Service | None. Listed as work for its owner |
| Azure VMware Solution | [`vmware-avs-hcx`](/trailboss/full-design/azure-vmware-solution) |
| Azure Local | [`vmware-azurelocal`](/trailboss/full-design/azure-local) |
| Hyper-V | [`vmware-hyperv-vmm` or `vmware-hyperv-veeam`](/trailboss/full-design/hyper-v) |
| Retain, retire, undecided | `watchOnly`, or left out and listed |

## The four paths

| Path | Issue | Report adds | Rules from |
| --- | --- | --- | --- |
| VMware to Azure | #81 | Target by workload, size, cost with its settings, conflicts between assessments | [Research](/trailboss/research/vmware-to-azure-and-target-choice) |
| VMware to Azure VMware Solution | #82 | Microsoft's node count and cost unchanged, move method, segments, dated warnings | [Research](/trailboss/research/azure-vmware-solution#planning-vmware-to-avs-82) |
| VMware to Azure Local | #37, #38 | Readiness AZL-R01 to R18, checks by hand, Surveyor files | [Research](/trailboss/research/azure-local#_2-readiness-37) |
| VMware to Hyper-V | #83 | Readiness HVR-01 to HVR-21, proposed generation, totals beside the host list | [Research](/trailboss/research/hyper-v#planning-solution-83) |

**Surveyor files.** `surveyor-vinfo.csv` and `surveyor-performance.csv`. Disk in use has no source in the export, so used storage counts as provisioned and the page says so. The performance columns stay empty unless the user confirms that the assessment used the 95th percentile.

**Waypoint** shows the readiness level and its reasons when the file is beside the export. It computes nothing. The old Azure Local tab of the 0.x template goes when this exists. Both need the owner's yes.

## Files

| File | Holds |
| --- | --- |
| `targets.json`, `targets.csv` | One row for each workload: target, rule, readiness, size, cost, other answers, flags |
| `<path>-report.html` | Self contained, every value as text |
| `decisions.draft.json` | Decision file, schema 2, with open fields marked |
| `AzureLocalReadiness.csv` and `.json`, `hyperv-readiness.csv` | One row for each server |

## Failure handling

| Failure | What happens |
| --- | --- |
| No assessment | "Not assessed". No size is made up |
| Two assessments disagree and none was named | "Assumed assessment", with the other answers listed |
| A record joins to nothing | Listed as unmatched |
| An override names an unknown ID, or has no reason | The run stops |
| The rule file is older than 180 days | A warning on the first page |

## Build tasks

| # | Task | Done when |
| --- | --- | --- |
| G1 | Reader and joins, both assessment shapes | Sample totals equal the files |
| G2 | Rule engine, overrides, settings | Every rule has a good and a bad test |
| G3 | VMware to Azure report and draft decisions | TC tests of the research on the sample |
| G4 | Azure Local rules, readiness files, Surveyor files | AL-9, AL-11 to AL-13 |
| G5 | Azure VMware Solution report | AV-11, AV-12 |
| G6 | Hyper-V rules, host list, report | HV-7 |
| G7 | Waypoint shows readiness | After the owner's yes |

None of these needs a lab. They need **real exports**, kept outside the repository, to prove the column names.

## Sources

No new outside source. Every rule and fact is sourced on the research pages linked above.
