# sales.demos

Sales demo automation, built as code: Linux and Windows servers on OpenShift
Virtualization, AWS and Azure, plus the network, identity, governance and
automation demos around them. Every demo runs two ways from the same
playbooks — as a Claude Code skill on your laptop, or as a job template inside
Ansible Automation Platform — so what you rehearse is literally what you
present. The environments are disposable and the configuration is not: when a
Red Hat Demo Platform cluster expires, you repoint three variables at a new one
and the demo comes back exactly as it was.

> [!TIP]
> **New here?** Jump to [🚀 Getting started](#-getting-started). Everything
> else — talk tracks, run sheets, reference — is on the
> **[docs site](https://ericcames.github.io/sales.demos-docs/)**.

| | |
|---|---|
| **For** | Red Hat pre-sales engineers running customer demos |
| **Docs** | **[Talk tracks, run sheets and reference](https://ericcames.github.io/sales.demos-docs/)** — the words for every demo below |
| **Produces** | Repeatable demos on your own Red Hat Demo Platform environment |

## 🚀 Getting started

🎤 **Presenting a demo?** You do not need this repo. Pick your demo on the
[docs site](https://ericcames.github.io/sales.demos-docs/demos/) and hold its
**run sheet** while you present. Nothing to clone, nothing to install.

🛠️ **Running or changing the automation?**

```bash
git clone https://github.com/ericcames/sales.demos.git
git clone https://github.com/ericcames/sales.demos-docs.git          # the words
git clone https://github.com/ericcames/image.builder.pipeline.git    # optional: the image factory — edge or golden-image work only
cd sales.demos
claude .
# then:  /sales-demos-first-time
```

1. **Set up your laptop** —
   [`/sales-demos-first-time`](.claude/skills/sales-demos-first-time/SKILL.md),
   or read [First-time setup](https://ericcames.github.io/sales.demos-docs/reference/first-time-setup/).
2. **Point it at your RHDP cluster** — three inputs from the RHDP page (AAP
   URL, AAP admin password, kubeadmin password) and one copy-paste prompt for
   [`/sales-demos-bootstrap`](.claude/skills/sales-demos-bootstrap/SKILL.md):
   see the [New environment quick start](https://ericcames.github.io/sales.demos-docs/reference/new-environment/#quick-start).
   Your cluster lives in a gitignored `local.yml`, so you never conflict on a
   pull — see [Reusing this repo](https://ericcames.github.io/sales.demos-docs/reference/reusing-this-repo/).
3. **Opening a pull request?** Read [`CONTRIBUTING.md`](CONTRIBUTING.md) first.

## 🎬 Use cases

| Topic | Demos |
|---|---|
| 🖥️ **[Virtualization and Cloud](https://ericcames.github.io/sales.demos-docs/demos/virtualization/)** | Linux and Windows servers on [OpenShift Virtualization](https://ericcames.github.io/sales.demos-docs/demos/virtualization/openshift-virtualization/), [AWS](https://ericcames.github.io/sales.demos-docs/demos/virtualization/aws/) and [Azure](https://ericcames.github.io/sales.demos-docs/demos/virtualization/azure/); [Terraform and Ansible, together](https://ericcames.github.io/sales.demos-docs/demos/virtualization/terraform/); [Edge / Single Node OpenShift](https://ericcames.github.io/sales.demos-docs/demos/edge-sno/) |
| 🌐 **[Network](https://ericcames.github.io/sales.demos-docs/demos/network/)** | [Network Lab](https://ericcames.github.io/sales.demos-docs/demos/network/netlab/), [F5 load balancer](https://ericcames.github.io/sales.demos-docs/demos/network/load-balancers/f5/), [Palo Alto firewall](https://ericcames.github.io/sales.demos-docs/demos/network/firewalls/panos/) |
| 🔐 **Security, identity and governance** | [IdM and Active Directory](https://ericcames.github.io/sales.demos-docs/demos/identity/idm/), [Policy as Code](https://ericcames.github.io/sales.demos-docs/demos/policy-as-code/), [Drift Remediation](https://ericcames.github.io/sales.demos-docs/demos/drift-remediation/) |
| 🧩 **Automation platform** | [Automation Orchestrator](https://ericcames.github.io/sales.demos-docs/demos/automation-orchestrator/), [Private Automation Hub](https://ericcames.github.io/sales.demos-docs/demos/private-automation-hub/), [MCP Servers](https://ericcames.github.io/sales.demos-docs/demos/mcp-servers/), [Observability with Grafana Cloud](https://ericcames.github.io/sales.demos-docs/demos/observability/grafana/) |

Not sure which one fits? See
[Who is in the room?](https://ericcames.github.io/sales.demos-docs/#who-is-in-the-room) Audience, length and status (Ready or
Draft) are in the [demo list](https://ericcames.github.io/sales.demos-docs/demos/), the one place that tracks them.

## 🧰 Skills

Every phase runs as a Claude Code skill **and** as an AAP job template, driving
the same `playbooks/<phase>.yml` — the variable names are the contract.
**A green CI run does not mean a playbook works**: the lint gate executes
nothing, and nothing deploys from CI.

<details>
<summary><b>All skills</b> — click to expand</summary>

🏗️ **Environment** — take a cluster to demo-ready and keep AAP in step

| Skill | Playbook | Does |
|---|---|---|
| [`/sales-demos-setup`](.claude/skills/sales-demos-setup/SKILL.md) | `setup.yml` | Bare RHDP environment to demo-ready in one command |
| [`/sales-demos-verify-env`](.claude/skills/sales-demos-verify-env/SKILL.md) | `prepare_env.yml` | Verify a fresh environment is warm, and time a real VM build |
| [`/sales-demos-probe-env`](.claude/skills/sales-demos-probe-env/SKILL.md) | `probe_env.yml` | Measure the cluster and show how many more VMs fit |
| [`/sales-demos-config`](.claude/skills/sales-demos-config/SKILL.md) | `config.yml` | Apply AAP config-as-code — templates, credentials, gateway branding |
| [`/sales-demos-env-urls`](.claude/skills/sales-demos-env-urls/SKILL.md) | `generate_env_urls.yml` | Regenerate the environment URL reference file |

🖥️ **VMs & golden images** — build, repair and destroy the demo guests

| Skill | Playbook | Does |
|---|---|---|
| [`/sales-demos-provision`](.claude/skills/sales-demos-provision/SKILL.md) | `provision_vm.yml` | Run Terraform, register the new VMs in AAP |
| [`/sales-demos-windows-image`](.claude/skills/sales-demos-windows-image/SKILL.md) | `link_windows_image.yml` | Point CNV at the published Windows golden image |
| [`/sales-demos-rhel9-image`](.claude/skills/sales-demos-rhel9-image/SKILL.md) | `link_rhel9_image.yml` | Point CNV at the published RHEL 9 CIS L1 golden image |
| [`/sales-demos-ocpvirt-demo`](.claude/skills/sales-demos-ocpvirt-demo/SKILL.md) | `repair_linux_vm.yml` | Repair an existing Linux VM: register, configure, rescan |
| [`/sales-demos-facts`](.claude/skills/sales-demos-facts/SKILL.md) | `check_linux_vm.yml`, `check_windows_vm.yml` | Gather, cache and publish a guest's facts: AAP's Facts tab plus `<web_url>/facts.html` |
| [`/sales-demos-f5`](.claude/skills/sales-demos-f5/SKILL.md) | `provision_vm.yml`, `f5_*.yml` | Build two web servers behind an F5 BIG-IP on AWS; deploy and remove the app; patch the servers with it staying up |
| [`/sales-demos-panos`](.claude/skills/sales-demos-panos/SKILL.md) | `provision_vm.yml`, `panos_*.yml` | Build a web server behind a Palo Alto firewall on AWS, and open the app with one rule |
| [`/sales-demos-netlab`](.claude/skills/sales-demos-netlab/SKILL.md) | `netlab_*.yml`, `configure_netlab.yml`, `check_netlab.yml` | Build four Cisco, Arista and Juniper routers on Azure, with an AAP execution node beside them |
| [`/sales-demos-idm`](.claude/skills/sales-demos-idm/SKILL.md) | `provision_idm.yml`, `idm_*.yml`, `provision_ad.yml` | Build Red Hat IdM and an AD domain controller it trusts; sign in to Linux servers and AAP from one directory |
| [`/sales-demos-teardown`](.claude/skills/sales-demos-teardown/SKILL.md) | `teardown.yml` | Destroy VMs; keep CNV and the golden images |

📦 **Private Automation Hub**

| Skill | Playbook | Does |
|---|---|---|
| [`/pah-sync`](.claude/skills/pah-sync/SKILL.md) | `sync_hub.yml`, `curate_hub.yml` | Populate Private Automation Hub; reconcile the `approved` repo |
| [`/pah-link-aap`](.claude/skills/pah-link-aap/SKILL.md) | `link_hub.yml` | Point AAP project syncs at `approved`, reversibly |

🧩 **Platform add-ons** — portal, orchestrator, observability

| Skill | Playbook | Does |
|---|---|---|
| [`/sales-demos-portal`](.claude/skills/sales-demos-portal/SKILL.md) | `portal.yml` | Deploy the AAP self-service portal (RHDH + AAP plugin) |
| [`/sales-demos-policy`](.claude/skills/sales-demos-policy/SKILL.md) | `install_opa.yml`, `install_policy_db.yml`, `install_policy_dashboard.yml` | AAP Policy as Code: OPA with the pinned `rego_policy_libraries`, attached to a demo template; optional PostgreSQL evidence store and a shareable compliance dashboard |
| [`/sales-demos-compliance`](.claude/skills/sales-demos-compliance/SKILL.md) | `install_aac_opa.yml`, `install_opa_routing.yml`, `install_aac_db.yml` | Compliance as Code: the AAC assessment OPA — the same pinned `rego_policy_libraries` release, asked how compliant a host is, behind the three Service names AAC's playbooks resolve; optional AO routing OPA and the `aac` evidence database in `policy-db` |
| [`/sales-demos-orchestrator`](.claude/skills/sales-demos-orchestrator/SKILL.md) | `install_ao.yml` | Install Automation Orchestrator and its CloudNativePG database |
| [`/sales-demos-orchestrator-config`](.claude/skills/sales-demos-orchestrator-config/SKILL.md) | `configure_ao.yml` | Connect AO to AAP — OIDC SSO and AAP integration |
| [`/sales-demos-orchestrator-workflow`](.claude/skills/sales-demos-orchestrator-workflow/SKILL.md) | `ao_workflows.yml` | Load the AO demo workflows from config-as-code, resolving names to this environment's IDs |
| [`/sales-demos-orchestrator-rehearse`](.claude/skills/sales-demos-orchestrator-rehearse/SKILL.md) | `ao_rehearse.yml` | Preflight the AO demo's known failure points, break compliance, run to the approval gate, report timings |
| [`/sales-demos-orchestrator-rehearse-drift`](.claude/skills/sales-demos-orchestrator-rehearse-drift/SKILL.md) | `ao_rehearse_drift.yml` | Rehearse the five-product Linux drift demo: check every link, inject the drift once, and time the run |
| [`/sales-demos-alloy`](.claude/skills/sales-demos-alloy/SKILL.md) | `deploy_alloy.yml` | Deploy Grafana Alloy for metrics and logs to Grafana Cloud |
| [`/sales-demos-dashboard`](.claude/skills/sales-demos-dashboard/SKILL.md) | `deploy_dashboard.yml` | Push Grafana Cloud dashboards (dashboard-as-code) |

🔧 **Repo maintenance** skills have no playbook, deliberately — they touch your
laptop or a registry, never a demo environment, so they must never run from AAP:

| Skill | Does |
|---|---|
| [`/sales-demos-first-time`](.claude/skills/sales-demos-first-time/SKILL.md) | One-time setup on a new machine — start here |
| [`/sales-demos-bootstrap`](.claude/skills/sales-demos-bootstrap/SKILL.md) | Full environment bootstrap from a single AAP URL — setup, MCP, probe, verify |
| [`/sales-demos-collections-sync`](.claude/skills/sales-demos-collections-sync/SKILL.md) | Pin, install, and verify `collections/requirements.yml` |
| [`/sales-demos-ee-build`](.claude/skills/sales-demos-ee-build/SKILL.md) | Build, verify, and publish the execution environment |
| [`/sales-demos-mcp`](.claude/skills/sales-demos-mcp/SKILL.md) | Connect Claude Code over MCP — up to ten servers across clusters, AAP, portal, AO, Grafana |
| [`/sales-demos-verify-ee`](.claude/skills/sales-demos-verify-ee/SKILL.md) | Run a playbook *inside* the EE AAP uses, and diff it against a laptop run |
| [`/sales-demos-talk-track`](.claude/skills/sales-demos-talk-track/SKILL.md) | Scaffold or verify a use-case directory in the docs repo |
| [`/sales-demos-dev-workflow`](.claude/skills/sales-demos-dev-workflow/SKILL.md) | The end-to-end dev/test cycle — branch, PR, merge, `config.yml`, workflow |

CI enforces that every skill in `.claude/skills/` appears above.

</details>

## 📚 Where everything else lives

| You want | Go to |
|---|---|
| Your first day, if you will be working on this | [Start here](https://ericcames.github.io/sales.demos-docs/reference/start-here/) |
| Talk tracks, run sheets, objections | [Demos](https://ericcames.github.io/sales.demos-docs/demos/) |
| Which cluster is which — `sandbox`, `demo`, `edge` | [Environments](https://ericcames.github.io/sales.demos-docs/reference/environments/) |
| Running a phase from a laptop, verifying in the EE | [Running playbooks](https://ericcames.github.io/sales.demos-docs/reference/running-playbooks/) |
| The workflows and job templates AAP has | [Running from AAP](https://ericcames.github.io/sales.demos-docs/reference/running-from-aap/) |
| Where a file lives, and why `secrets.yml` is not where you would guess | [Repo layout](https://ericcames.github.io/sales.demos-docs/reference/repo-layout/) |
| The execution environment | [Execution environment](https://ericcames.github.io/sales.demos-docs/reference/execution-environment/) |
| Design plans — *why* it is built this way | [Design Plans](https://ericcames.github.io/sales.demos-docs/plan/) |
| The Terraform module — sizing, SSH, HTTP, Cockpit | [`terraform/ocpvirt/README.md`](terraform/ocpvirt/README.md) |
| Conventions — AAP 2.7, `ansible.platform`, token cleanup | [`CLAUDE.md`](CLAUDE.md) |
| What is planned | [`ROADMAP.md`](ROADMAP.md) |
| What changed and when | `git log`, [closed issues](https://github.com/ericcames/sales.demos/issues?q=is%3Aissue+is%3Aclosed), and the [history archive](https://ericcames.github.io/sales.demos-docs/reference/history/) |

## 🔗 Related repositories

| Repo | What it is | Which way the dependency runs |
|---|---|---|
| [sales.demos-docs](https://github.com/ericcames/sales.demos-docs) | Talk tracks, run sheets, plans, reference | **Documents** this repo |
| [image.builder.pipeline](https://github.com/ericcames/image.builder.pipeline) | The **image factory** — CIS-hardened RHEL and Windows Server 2022 golden images | **Produces** what this repo consumes |
| [rego_policy_libraries](https://github.com/ynotbhatc/rego_policy_libraries) | OPA policy library | **Consumed** by Policy and Compliance as Code — loaded into OPA at `policy_library_version`; it also consumes the factory's compliance data |
| [aac-pack](https://github.com/ynotbhatc/aac-pack) | The AAC pack — Compliance as Code playbooks, OPA routing policies, AO workflows, evidence schema | **Consumed** at the tag `aac_pack_version` pins |

## ⚖️ License

[MIT](LICENSE)
