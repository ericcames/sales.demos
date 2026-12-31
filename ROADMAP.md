# Roadmap

What is built, what is in progress, and what is deliberately not being built. Full
detail and rationale are in the [Design Plans](https://ericcames.github.io/sales.demos-docs/plan/). The demos themselves, and
which are ready to present, are in the [demo list](https://ericcames.github.io/sales.demos-docs/demos/).

Each phase ships two entry points — a Claude Code skill and an AAP job template —
both driving the same playbook. One exception: `pah-sync` (the Red Hat offline
token has no EE equivalent — see below).

**The tables no longer carry Skill and Playbook columns, deliberately**
([#652](https://github.com/ericcames/sales.demos/issues/652)). They used to, and
seven of the thirteen names were wrong — the `ocpvirt-*` → `sales-demos-*` rename
never reached here, and one name had never existed at all. An inventory of skills
belongs to [`.claude/skills/`](.claude/skills/) and the skills table in
[`README.md`](README.md), which change when the skills change; a copy here only
rots. A name still appears below where it is load-bearing to a point being made,
but nothing here tries to enumerate them.

What is left is the part with no other home: what each capability is for, what it
cost, and what is deliberately not being built.

## Cloud, network and identity demos

Built on the same provision step as use case 1.

|  | Outcome | Status |
| --- | --- | --- |
| [AWS](https://ericcames.github.io/sales.demos-docs/demos/virtualization/aws/) | `hypervisor=aws` builds Linux and Windows Server 2022. | **Done** ([#244](https://github.com/ericcames/sales.demos/issues/244), [#940](https://github.com/ericcames/sales.demos/issues/940)) |
| [Azure](https://ericcames.github.io/sales.demos-docs/demos/virtualization/azure/) | `hypervisor=azure` builds Linux and Windows Server 2022. | **Done** ([#246](https://github.com/ericcames/sales.demos/issues/246), [#972](https://github.com/ericcames/sales.demos/issues/972)) |
| Several hypervisors at once | One launch builds on one, two or all three platforms, side by side. | **Done** ([#1034](https://github.com/ericcames/sales.demos/issues/1034)) |
| [Network Lab](https://ericcames.github.io/sales.demos-docs/demos/network/netlab/) | Cisco, Arista and Juniper devices on Azure, read and backed up by one playbook, with an AAP execution node beside them. | **Done** ([#1071](https://github.com/ericcames/sales.demos/issues/1071)) |
| [F5](https://ericcames.github.io/sales.demos-docs/demos/network/load-balancers/f5/) | A BIG-IP on AWS in front of two web servers, patched while the app stays up. | **Done** ([#248](https://github.com/ericcames/sales.demos/issues/248), [#954](https://github.com/ericcames/sales.demos/issues/954)) |
| [Palo Alto](https://ericcames.github.io/sales.demos-docs/demos/network/firewalls/panos/) | A firewall on AWS in front of a private web server, with approved access requests. | **Done** ([#979](https://github.com/ericcames/sales.demos/issues/979)) |
| [IdM and Active Directory](https://ericcames.github.io/sales.demos-docs/demos/identity/idm/) | One directory for Linux servers and AAP sign-in, trusting Active Directory. | **Done** ([#985](https://github.com/ericcames/sales.demos/issues/985), [#1022](https://github.com/ericcames/sales.demos/issues/1022)) |

## Platform add-ons — MCP servers

Both tooling and a demonstrable use case. Connects Claude Code straight to the
clusters so asking an environment a question costs a tool call rather than a
hand-rolled `curl` plus a vault read — and the governed read/write boundary is
itself a demo worth showing customers. Full detail in
[`platform-addons-plan`](https://ericcames.github.io/sales.demos-docs/plan/platform-addons-plan/);
demo documentation in
[MCP Servers demo](https://ericcames.github.io/sales.demos-docs/demos/mcp-servers/).

|  | Outcome | Status |
| --- | --- | --- |
| OpenShift MCP | Three committed servers: `openshift-sandbox` (full, 25 tools), `openshift-demo` (read-only, 16) and `openshift-edge` (full, 25) for the bare-metal SNO. Runs locally, so it survives environment churn and works before a cluster exists. | **Done** ([#102](https://github.com/ericcames/sales.demos/issues/102)) |
| AAP MCP | A typed `AnsibleMCPServer` CR, deployed by `setup.yml` so a new environment arrives with it on. 140 tools including job-template launch. Write posture is per-environment and never defaulted. | **Done** ([#102](https://github.com/ericcames/sales.demos/issues/102)) |
| ServiceNow MCP | **Not built, deliberately.** The native MCP Server Console needs Zurich Patch 9+ or Australia Patch 2+; the demo instance is Yokohama, measured 2026-09-02. The write path is `servicenow.itsm`, already pinned, and needs no MCP server at all. Community servers are read-write with no way to constrain them and are not recommended. Reasoning and the build-your-own path in [ServiceNow](https://ericcames.github.io/sales.demos-docs/demos/mcp-servers/servicenow/). | **Documented, blocked on an instance upgrade** |
| Cluster probe | Read-only capacity measurement, safe mid-demo. Found `available_memory_gb` five times too small and recommends a replacement. Both add-on operators confirmed present on OperatorHub. | **Done** ([#100](https://github.com/ericcames/sales.demos/issues/100)) |
| Automation Orchestrator — install | Runs on every build, default-on and skippable with `install_ao=false`. CloudNativePG supplies the three databases Temporal actually needs — the CRD asks for two and the third, `temporal_visibility`, is undocumented. Measured 1.91 vCPU / 2.47 GiB, which moved `available_memory_gb` 67 → 63. | **Done** ([#108](https://github.com/ericcames/sales.demos/issues/108), [#141](https://github.com/ericcames/sales.demos/issues/141)) |
| Automation Orchestrator — configure | AAP OIDC SSO and the AAP integration, plus the SSRF allowlist on every component that reaches AAP — the backend *and* the worker, which is where the first rehearsal died. | **Done** ([#457](https://github.com/ericcames/sales.demos/issues/457)) |
| Automation Orchestrator — workflow as code | The demo workflow declared in `ao_workflows.yml` and resolved to each environment's IDs on import, rather than exported as an opaque blob. A rebuilt environment gets its workflow back. | **Done** ([#474](https://github.com/ericcames/sales.demos/issues/474)) |
| Automation Orchestrator — rehearsal | Preflights every fault the first rehearsal hit, breaks compliance on the guest, and reports a finished run's per-step timings and approval record. Rehearsed end to end 2026-09-15: 2 m 48 s, about 76 s of it automation. | **Done** ([#623](https://github.com/ericcames/sales.demos/issues/623)) |
| Self-service portal | Red Hat Developer Hub with the AAP plugin, so a non-admin can launch a template from a browser. The AAP plugin has no workflow provider, so workflows need a launcher job template. | **Done** ([#103](https://github.com/ericcames/sales.demos/issues/103)) |

## Compliance as Code — AAC on this platform

Policy as Code answers "may this job run?". Compliance as Code answers "how
compliant is this host?" with the **assessment** half of the same library, on
the same VMs, with the verdicts beside the OpenSCAP evidence already in
`policy-db`. Plan and decisions on
[#841](https://github.com/ericcames/sales.demos/issues/841) (2026-10-08); each
phase has its own issue. Opt-in throughout; nothing joins `setup.yml` until its
gate has passed.

| Phase | Outcome | Status |
| --- | --- | --- |
| 1 | Assessment OPA: one pod serving the pinned library as a 1.2 MB bundle behind `opa-security`, `opa-compliance`, `opa-ot`; each Service proven to answer a framework report on empty input. | **Done** ([#868](https://github.com/ericcames/sales.demos/issues/868)), live on `sandbox` |
| 2 | AAC evidence schema as a second database `aac` in `policy-db`, seeded from the AAC lab. | **Done** ([#869](https://github.com/ericcames/sales.demos/issues/869)); the seed restores as the `aac` role ([#881](https://github.com/ericcames/sales.demos/issues/881)) |
| 3 | Collect and assess the demo VMs: `Compliance as Code -` templates, the fact shaper into `host_facts`, the same six failures OpenSCAP found or each difference explained. | **In progress**: the ten templates and the Golden Image Enforcement workflow are loaded ([#878](https://github.com/ericcames/sales.demos/pull/878)); the fact shaper and host assessment are not built, and several templates cannot succeed until [#883](https://github.com/ericcames/sales.demos/issues/883) |
| 4 | Automation Orchestrator: the loader carries the AAC node types; `opa-routing` decides, the model recommends, a human approves. | **Done** ([#867](https://github.com/ericcames/sales.demos/issues/867)): the workflows load; they cannot run end to end until [#883](https://github.com/ericcames/sales.demos/issues/883) |
| 5–8 | AAC workflows, governed AI agents with a model per task, dashboards over both evidence stores, the docs and skill. | Not started |

## Grafana Cloud observability

Push cluster metrics and logs to Grafana Cloud so the AI agent can answer
infrastructure questions through the Grafana MCP server. Full detail in
[`grafana-plan`](https://ericcames.github.io/sales.demos-docs/plan/grafana-plan/).

|  | Outcome | Status |
| --- | --- | --- |
| Deploy Alloy | DaemonSet in `grafana-alloy` namespace. Prometheus federation from `prometheus-k8s`, AAP controller scrape via the gateway (`/api/controller/v2/metrics/`), and Kubernetes API log streaming for four namespaces. ~2,098 series of the 10k free-tier budget. Reversible with `-e alloy_state=absent`. | **Done on `sandbox`** ([#265](https://github.com/ericcames/sales.demos/issues/265)) |
| Dashboard as code | Cluster-health dashboard deployed from the repo rather than clicked together, so the panel set is reviewable in a PR. | **Done on `sandbox`**, shipped 2026-09-15 ([#275](https://github.com/ericcames/sales.demos/issues/275)) |
| Alert rules as code | Alert rules deployed the same way, behind `AAP Observability - 3 Deploy Alerts`. | **Done on `sandbox`**, shipped 2026-09-15 ([#629](https://github.com/ericcames/sales.demos/issues/629)) |

## AI inference

A model that narrates drift, makes agentic remediation decisions, and powers AAP
Lightspeed. It is served by LiteMaaS, RHDP's model-as-a-service.

|  | Outcome | Status |
| --- | --- | --- |
| Model endpoint | `publish_inference.yml` publishes LiteMaaS to AAP, Automation Orchestrator and Lightspeed as setup stage 11. Each SE brings their own never-expiring key. | **Done** ([#825](https://github.com/ericcames/sales.demos/issues/825)) |
| Drift narration | The model explains WHY each drift item matters and what to do next. Severity is Ansible's job, never the model's — both models tested in [#657](https://github.com/ericcames/sales.demos/issues/657) failed to follow labelling rules. Every failure is non-fatal: no endpoint, no credential, timeout — the job stays green and the drift table is the authoritative output. | **Done** ([#682](https://github.com/ericcames/sales.demos/issues/682)) |
| Agentic drift remediation | `decide_remediation.yml` asks the model to pick a fix from the allow-list (`demo_facts_remediation_map`), with a deterministic rule-table fallback on any model failure. EDA rulebook catches investigate-severity drift, AO orchestrates gather → condition → human approval → remediate. Three products in one workflow: EDA catches, AO orchestrates, AAP executes. | **Done** ([#665](https://github.com/ericcames/sales.demos/issues/665), [#680](https://github.com/ericcames/sales.demos/issues/680), [#684](https://github.com/ericcames/sales.demos/issues/684)) |
| AAP Lightspeed | The AAP intelligent assistant, on by default. | **Done** ([#829](https://github.com/ericcames/sales.demos/issues/829)) |

**A self-hosted Granite model on a separate GPU cluster came first, and is
retired** ([#962](https://github.com/ericcames/sales.demos/issues/962)). The
research and benchmarks are in
[#661](https://github.com/ericcames/sales.demos/issues/661), and the code is at
the [`gpu-path-final`](https://github.com/ericcames/sales.demos/tree/gpu-path-final)
tag.

## Use case 3 — Network MCP servers

AI-assisted development of Cisco, Palo Alto and Aruba use cases. Nothing is built
yet: three decisions are held open for network SME review, and the implementation
issues are deliberately unopened until they land — Decisions A and B change what
the Palo Alto and Aruba issues *are*. See
[`network-mcp-plan`](https://ericcames.github.io/sales.demos-docs/plan/network-mcp-plan/).

|  | Outcome | Status |
| --- | --- | --- |
| Research and decide | The vendor MCP landscape, the Red Hat hosting layer, and Decisions A (what PAN-OS and Aruba build), B (where the devices come from) and C (hosting mechanism). Vendor-supplied servers exist for Cisco only. | **In progress** ([#94](https://github.com/ericcames/sales.demos/issues/94)) |
| Foundation | Every server found is stdio-only with no container image, so the pattern is containerize → stdio to streamable HTTP → Route → auth → credentials from the vault. Depends on [#92](https://github.com/ericcames/sales.demos/issues/92). | Not started — blocked on Decision C |
| Cisco | **The only unblocked vendor.** DevNet Content Search (no target needed), then Catalyst Center — the one pairing of an official MCP server with an always-on sandbox, confirmed live 2026-09-02 — then Meraki, whose sandbox is reservable. Seven always-on sandboxes exist in total, including IOS XE, IOS XR and NSO. | Not started — ready to start |
| Palo Alto | No official PAN-OS server exists — the official Cortex MCP serves SecOps data. Shape depends on Decision A. | Not started — blocked on Decision A |
| Aruba | Nothing official exists; the portal-documented server is disclaimed by HPE. Shape depends on Decision A. | Not started — blocked on Decision A |

## Use case 2 — Private Automation Hub as code

|  | Outcome | Status |
| --- | --- | --- |
| Populate PAH | Certified (214) and validated (47) windowed to 3 versions each, plus 15 curated community collections at their current version. Configured on every build by `config.yml`. | **Draft** ([#68](https://github.com/ericcames/sales.demos/issues/68)) |
| Curate a repository | A fourth repository, `approved`, with no remote. Contents declared in `hub/approved-collections.yml` and reconciled — it adds **and removes**, which a sync cannot. The one to point consumers at. | **Done** ([#70](https://github.com/ericcames/sales.demos/issues/70)) |
| Point AAP at PAH | An organization Galaxy credential aimed at `approved`, so project syncs resolve from the hub with no internet egress. The token is minted at run time from credentials the environment already holds, never stored. Reversible in one flag. | **Done on `sandbox`** ([#69](https://github.com/ericcames/sales.demos/issues/69)) |

**`pah-sync` has no job template, on purpose.** The Red Hat offline token lives
in `~/.ansible.cfg` and an execution environment has no such file. A vaulted
fallback was built, verified, and removed — it bought one job template at the
cost of a second copy of a rotating credential.

## Use case 1 — OpenShift Virtualization

| Phase | Outcome | Status |
| --- | --- | --- |
| 0 | Bare RHDP env → CNV installed, AAP configured, and a real VM built and timed to prove it. One command. | **Done** ([#1](https://github.com/ericcames/sales.demos/issues/1)) |
| 0.5 | Prove an environment is demo-ready — boot source, clone strategy, ingress — in about a minute. | **Done** ([#30](https://github.com/ericcames/sales.demos/issues/30)) |
| 1 | Terraform module: Windows + Linux VMs, t-shirt sized, state on the kubernetes backend. | **Done** ([#2](https://github.com/ericcames/sales.demos/issues/2)) |
| 2 | Point CNV at a published Windows containerdisk via a `DataImportCron`, so `os_type=windows` boots. Split producer/consumer: building the CIS-hardened image is [image.builder.pipeline#24](https://github.com/ericcames/image.builder.pipeline/issues/24). | **Done** ([#3](https://github.com/ericcames/sales.demos/issues/3)) |
| 2R | The same for RHEL 9: the `rhel9-cis-l1` DataSource alongside stock `rhel9`, so Terraform clones the hardened image by default. No pull secret — that quay repo is public. | **Done** ([#202](https://github.com/ericcames/sales.demos/issues/202)) |
| 3 | Terraform run from AAP; new VMs registered as managed hosts. | **Done** ([#4](https://github.com/ericcames/sales.demos/issues/4)) |
| 4 | Re-run the daily-demo content on Linux VMs that already exist. | **Done** ([#5](https://github.com/ericcames/sales.demos/issues/5)) |
| 4W | The same for Windows: patch, IIS and the demo page, CIS L1 verification. Completes the eight-object `Windows Day 1` family — workflow, five numbered steps, Repair, Teardown. | **Done** ([#340](https://github.com/ericcames/sales.demos/issues/340)) |
| 5 | Day 2 begins. Fact gathering folded into step 5 of both Day 1 chains and offered off-chain as `Linux Day 2 - Gather Facts` / `Windows Day 2 - Gather Facts`. The full set is in AAP's database (`use_fact_cache` has been on since [#47](https://github.com/ericcames/sales.demos/issues/47) and nothing said so), a curated summary prints in the job log, and the same summary is published at `<web_url>/facts.html`. | **Done**, merged 2026-09-16 ([#647](https://github.com/ericcames/sales.demos/issues/647)) |
| 5b | Drift: the gather reads the host's *previously* cached facts back out of AAP and reports what changed. AAP writes the cache after a job finishes, so a job reading it mid-run gets the previous run's set — that is what makes the diff real. Adds the `Sales Demos - Controller` credential. `uptime.last_boot` is rounded to the minute and `network.domain` is excluded, both because they moved on an idle guest. | **Done**, merged 2026-09-16 ([#648](https://github.com/ericcames/sales.demos/issues/648)) |
| — | `terraform destroy`; CNV, the boot-source DataSources and the state namespace survive. Scheduled nightly. | **Done** ([#6](https://github.com/ericcames/sales.demos/issues/6)) |

Supporting work, not a phase:

| | Detail | Status |
|---|---|---|
| Execution environment with terraform | `execution-environment.yml`, `/sales-demos-ee-build` | **Done** ([#31](https://github.com/ericcames/sales.demos/issues/31)) |
| EE pulled from Private Automation Hub | `hub_ee_*.yml` | **Done** ([#35](https://github.com/ericcames/sales.demos/issues/35)) |

**Environments come and go.** `sandbox` and `demo` are separate RHDP clusters that
expire and get replaced, so either may be absent on a given day. `edge` is a
bare-metal SNO on a NUC, and its hardware is offline; the configuration stays for
anyone who brings their own. `--limit` selects between them.

## Sizing tiers

Mapped to cluster instance types rather than hand-rolled CPU/memory — but to
**repo-owned `sd1.*` types**, not Red Hat's shipped `u1.*` series (#2). Sizes are
declared once in `terraform/ocpvirt/tiers.yaml`, read by both Terraform and
`playbooks/tasks/ensure_shared_objects.yml`, which creates the objects — Ansible
rather than Terraform since #348, so they outlive a per-OS teardown. Updated for
doubled RHDP hardware (#239).

| Tier | Instance type | vCPU / RAM | Root disk | Azure equivalent |
|---|---|---|---|---|
| `small` | `sd1.small` | 2 / 4 GiB | 30 GB | Standard_B2s |
| `medium` | `sd1.medium` | 2 / 8 GiB | 30 GB | Standard_B2ms |
| `large` | `sd1.large` | 4 / 16 GiB | 50 GB | Standard_B4ms |

Legacy names (`small-1cpu-2gb`, `medium-1cpu-4gb`, `large-2cpu-6gb`) are
accepted as aliases and resolve to the current specs.

The real ceiling is enforced in code, not by this table:
`terraform/ocpvirt/locals.tf` fails `plan` when a run exceeds
what is free, so an over-budget request is caught before it schedules and sits
Pending. The figure is measured on the cluster at every build (#1033).
