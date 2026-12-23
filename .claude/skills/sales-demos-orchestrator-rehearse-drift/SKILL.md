---
name: sales-demos-orchestrator-rehearse-drift
description: "Rehearse the five-product Linux drift demo — preflight the auditd → EDA → AO → AI (agentic node) → AAP chain without changing anything, optionally inject the drift once and follow the run EDA starts to its approval gate, and report a finished run's per-step timings. Runs playbooks/ao_rehearse_drift.yml. TRIGGER when: the user is about to present or rehearse the Linux drift demo, asks whether the five-product demo will work, wants SELinux set to permissive for the demo, or asks about issue #722. SKIP: if the AO workflow has not been loaded — that is sales-demos-orchestrator-workflow — or there is no Linux demo VM, which is sales-demos-provision; or if the user wants the Windows compliance flow, which is sales-demos-orchestrator-rehearse."
---

# sales-demos-orchestrator-rehearse-drift

Proves every link of the five-product Linux drift demo before an audience
sees it: auditd → EDA → AO → AI (agentic node) → a person approves → AAP.

This skill contains **no logic**. All the work is in
[`playbooks/ao_rehearse_drift.yml`](../../../playbooks/ao_rehearse_drift.yml).
See `CLAUDE.md` → *Skills and playbooks*.

## Three modes

| Mode | Input | Does |
|---|---|---|
| Preflight (default) | — | Checks every link. **Changes nothing** |
| Run to the gate | `-e ao_rehearse_drift_run=true` | Also runs `setenforce 0` on the guest **once**, waits for the run EDA starts, and **stops at its approval** |
| Report | `-e ao_rehearse_drift_report_execution=<id>` | Per-step timings, the AI's decision, and the approval |

**The break starts the demo.** auditd reports it and EDA launches the workflow
seconds later, so there is no "break it now, present later" mode. Start the
workflow by hand as well and you get two runs (#804).

**It never approves.** A person approving in AO is the part being rehearsed.
Until someone does, the guest stays permissive.

## What the preflight asks

| Check | Asked of |
|---|---|
| AAP is in the SSRF allowlist | the `ao-worker` pod (#621) |
| The workflow is loaded, and its AAP credential works | AO (#622) |
| The LLM integration is available, only `litemaas_model` is enabled, and the workflow's agentic step uses it | AO |
| There is one server to rehearse on: the only host in `linuxweb`, or the one you name | AAP |
| The rulebook activation that server reports to is running | EDA |
| The guest answers, is enforcing, and its drift reporter is running under auditd | the guest, over SSH from AAP |
| Earlier runs still waiting for approval | AO; a warning, not a failure |

## A server on AWS

An OpenShift VM and an AWS VM can run side by side: a run gathers, fixes and
verifies only the server that reported the drift (#932). A server outside the
cluster reports to an AAP event stream, which needs
`env_secrets.<env>.eda_event_stream_token` in the vault, then
`/sales-demos-config`, **before** the VM is configured. Without it the VM gets
no reporter, and the preflight says so.

## Preflight Check

```bash
ENV=${ENV:-sandbox}

test -s "$HOME/secrets/.vault_pass_sales_demos" \
  && echo "✅ vault password file" \
  || echo "❌ ~/secrets/.vault_pass_sales_demos missing — see /sales-demos-first-time"

head -c 15 playbooks/group_vars/all/secrets.yml 2>/dev/null | grep -q '^\$ANSIBLE_VAULT' \
  && echo "✅ secrets.yml is vault-encrypted" \
  || echo "❌ secrets.yml missing or NOT encrypted — see /sales-demos-first-time"

for c in kubernetes.core ansible.controller; do
  ansible-galaxy collection list "$c" 2>/dev/null | grep -q "$c" \
    && echo "✅ $c" \
    || echo "❌ $c — ansible-galaxy collection install -r collections/requirements.yml"
done

test -f ansible.cfg \
  && echo "❌ project-local ansible.cfg present — it shadows ~/.ansible.cfg" \
  || echo "✅ no project-local ansible.cfg"
```

The rest of the preflight is the playbook's job — it asks the cluster, AO,
AAP and EDA directly and fails with the fix.

## Collect inputs

| Variable | Default | Meaning |
|---|---|---|
| `ENV` (inventory limit) | `sandbox` | `sandbox`, `demo`, or `edge` |
| `ao_rehearse_drift_host` | — | Which server, by its AAP host name. Needed when several Linux VMs are running |
| `ao_rehearse_drift_run` | `false` | Inject the drift and stop at the approval |
| `ao_rehearse_drift_report_execution` | — | An execution ID to report on instead |
| `ao_rehearse_drift_gate_timeout_seconds` | `300` | How long to wait for the approval |

**On `demo`, launching needs Eric.** The `aap-demo` side is read-only for this
agent — hand him the command.

## Run

```bash
# preflight only; changes nothing
./utilities/run-playbook.sh playbooks/ao_rehearse_drift.yml --limit sandbox -e target_env=sandbox

# inject the drift once, stop at the approval
./utilities/run-playbook.sh playbooks/ao_rehearse_drift.yml --limit sandbox -e target_env=sandbox \
  -e ao_rehearse_drift_run=true

# after approving in AO: the report
./utilities/run-playbook.sh playbooks/ao_rehearse_drift.yml --limit sandbox -e target_env=sandbox \
  -e ao_rehearse_drift_report_execution=<id>
```

The wrapper logs to `~/ansible-logs/` and prints the path. Never pipe through
`tee` — the exit status would be `tee`'s.

## Verify

**Ask the targets, not the recap:**

1. `aap-<env>` `jobs_list` — one `Linux Day 2 - Trigger AO Remediation`. EDA
   launches show as `manual` by `admin`; that is EDA, not a person.
2. `ao-<env>` `approvals_list` — one `pending` approval for the new execution,
   with the AI's reason in its prompt.
3. After approving — the `remediate` and `verify` steps complete, and
   `getenforce` on the guest says `Enforcing`.

## If it fails

The playbook's failure messages name the fix. The usual ones:

| Failure | Fix |
|---|---|
| ao-worker does not allow AAP | `/sales-demos-orchestrator-config` (#621) |
| No single workflow named … | `/sales-demos-orchestrator-workflow` |
| AO refused the AAP credential | It belongs to another AO user (#622) |
| LLM integration missing, or the wrong model enabled | `playbooks/publish_inference.yml`, then `/sales-demos-orchestrator-workflow` |
| The agentic step is on an old model | `/sales-demos-orchestrator-workflow` |
| `linuxweb` has no hosts | Build one with `Linux Day 1 - 0 Workflow` |
| Several Linux VMs are running | Add `-e ao_rehearse_drift_host=<name>`; the message lists them |
| EDA activation not found or not running | `/sales-demos-config` |
| SELinux is already permissive | Launch `Linux Day 2 - Fix SELinux`, then retry |
| The drift reporter is not running | Launch `Linux Day 1 - Repair` |
| No run started | auditd → EDA broke: check AAP for `Linux Day 2 - Trigger AO Remediation` |
