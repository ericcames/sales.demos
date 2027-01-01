---
name: sales-demos-config
description: "Apply AAP config-as-code to an environment — credential types, credentials, job templates, schedules, execution environments, gateway settings, and hub remotes. Syncs the SCM project first so newly added playbooks are visible to template creation. Runs playbooks/config.yml. TRIGGER when: the user asks to push, apply, or refresh AAP configuration, says a job template is missing or wrong, wants to update gateway settings or branding, asks about config-as-code, asks why a newly added playbook is 'not found for project', or has merged a change and needs AAP to pick it up (Step 2 of /sales-demos-dev-workflow). SKIP: if the user wants to validate without changing anything — run validate.yml --check first (this skill covers that) — or wants to set up OpenShift Virtualization, which is sales-demos-setup."
---

# sales-demos-config

Apply AAP configuration as code to an RHDP environment. Takes about
**2 minutes** on a warm environment.

This skill contains **no logic**. All the work is in
[`playbooks/config.yml`](../../../playbooks/config.yml). See `CLAUDE.md` →
*Skills and playbooks*.

## What it does

1. Asserts the environment is unambiguous (`--limit` must match `target_env`).
2. Asserts `aap_hostname`, `aap_username`, `aap_password` are set.
3. **Syncs the SCM project** to the latest `main` (#148) — so newly added
   playbooks are visible to template creation.
4. Applies all objects via `infra.aap_configuration.dispatch`: credential types,
   credentials, projects, inventories, job templates, workflow job templates,
   schedules, execution environments, gateway settings (branding, banner),
   hub remotes and repositories.
5. Reports AAP's own subscription: when it ends and how many nodes are used.
   Replaces it if it has ended, or will within 7 days, **and** the SE chose a
   source in `local.yml` (see below).
6. Reports what was applied.

**Expect `changed` on every run.** AAP returns `SUBSCRIPTIONS_CLIENT_SECRET` as
`$encrypted$` and never in the clear, so the controller_settings role rewrites
it each time. That is the platform refusing to hand back a secret, not drift.

## How vars arrive

There is no `vars_files` or `include_vars`. `--limit sandbox` loads
`group_vars/aap/*` (shared) merged with `group_vars/sandbox/*` (per-env deltas),
combined by `dispatch_include_wildcard_vars` in `group_vars/aap/aap_settings.yml`.

## AAP's own subscription

RHDP supplies it, and it can end before the environment does. AAP then shows a
red banner, but keeps running jobs. To replace it with your own, add to `local.yml`:

```yaml
aap_subscription_sku: "ES0113909"   # one of your Red Hat subscriptions that includes AAP
aap_subscription_quantity: 30       # nodes to allow
```

`config.yml` then makes a manifest named `sales-demos-<env>-aap` in your Red Hat
account, with the Automation Hub token you already have, and reuses it after that.
From the EE this needs `--with-hub-token`, as `config.yml` always does. To use a
manifest you downloaded, set `aap_subscription_manifest_file` instead.

## Preflight Check

```bash
./utilities/preflight.sh "${ENV:-sandbox}"
```

If any check fails, stop and tell the user exactly which one and the fix shown
beside it. Do not attempt the run with a failing prerequisite.

## Validate first — always

**`validate.yml --check` is the cheapest way to find a bad variable or a
malformed object.** It is the same play in check mode, and `--check` is
required — without it the collection's check-mode branches all take their
non-check path (#173).

```bash
mkdir -p ~/ansible-logs
LOGFILE=~/ansible-logs/validate-${ENV:-sandbox}-$(date +%F-%H%M).log

utilities/run-in-ee.sh --with-hub-token playbooks/validate.yml --check \
  -i inventory --limit ${ENV:-sandbox} -e target_env=${ENV:-sandbox} \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  > "$LOGFILE" 2>&1; echo "rc=$? Validate log: $LOGFILE"
```

From the EE, the same as the run below (#853). The laptop equivalent swaps
`utilities/run-in-ee.sh --with-hub-token` for
`ANSIBLE_LOG_PATH="$LOGFILE" ./utilities/run-ansible.sh`. The EE is also where
#173's check-mode behaviour actually applies, because it runs AAP's ansible-core.

**Skip the validate step only when you already know what failed** — a credential
type that AAP refuses to modify (see below), or a re-run after fixing a single
variable. Otherwise run it.

## Collect inputs

| Variable | Default | Meaning |
|---|---|---|
| `ENV` (inventory limit) | `sandbox` | Which environment to target — `sandbox` or `demo` |

## Run — from the EE (default)

Run it in the execution environment AAP uses. That gets the same ansible-core,
Python and collections as production, and it doesn't depend on the laptop's
Python or local callback plugins (#853):

```bash
mkdir -p ~/ansible-logs
LOGFILE=~/ansible-logs/config-${ENV:-sandbox}-ee-$(date +%F-%H%M).log

utilities/run-in-ee.sh --with-hub-token playbooks/config.yml \
  -i inventory --limit ${ENV:-sandbox} -e target_env=${ENV:-sandbox} \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  > "$LOGFILE" 2>&1; echo "rc=$? Log: $LOGFILE"
```

**`--with-hub-token` is required.** `config.yml` evaluates
`automation_hub_token` through the hub remote templates. Without it,
`run-in-ee.sh` fails with `Invalid filename: 'None'`.

**Run it from the main checkout.** `playbooks/group_vars/all/secrets.yml` and
`local.yml` are gitignored, so a worktree does not have them.

Logs live outside the repo, in `~/ansible-logs/`. Tell the user the path.
**Never pipe the run through `tee`.** In a pipeline the exit status comes from
`tee`, not the playbook, so a failed run reports success. Redirect instead, as
above. It takes about 2 minutes.

### Alternative: straight from the laptop

Same arguments, laptop dependency set. Use it only when the EE is unavailable,
and don't treat it as verification. It resolves `~/.ansible/collections` and the
system Python, not what AAP runs (#120):

```bash
ANSIBLE_LOG_PATH="$LOGFILE" ./utilities/run-ansible.sh playbooks/config.yml \
  -i inventory --limit ${ENV:-sandbox} \
  -e target_env=${ENV:-sandbox} \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos
```

Before merging a change, the EE run above is the pre-merge check. See
`/sales-demos-verify-ee` for why.

## Verify against AAP, not the recap

**A green playbook run is not proof.** Check that the objects actually landed
using the `aap-<env>` MCP tools:

```
mcp__aap-<env>__job_templates_list
mcp__aap-<env>__workflow_job_templates_list
mcp__aap-<env>__credentials_list
mcp__aap-<env>__credential_types_list
mcp__aap-<env>__execution_environments_list
mcp__aap-<env>__organizations_list
mcp__aap-<env>__projects_list
```

Spot-check the key items:

1. **Job templates** — every playbook in the repo should have a template.
   Confirm with `job_templates_list` and look for the playbook names.
2. **Credentials** — the "Sales Demos - Env Secrets" custom credential type
   should exist with its injectors, and credentials using it should be attached.
3. **Execution environments** — `sales_demos_ee` should show the current tag.
4. **Gateway settings** — log out of the AAP UI and confirm the environment
   logo and pre-login banner appear.

## When it finishes

Report the playbook summary **and** the MCP verification, then tell the user
config is applied.

## If it fails

| Symptom | Cause | Fix |
|---|---|---|
| `censored: 'the output has been hidden...'` | `no_log` hiding the real error | Re-run with `-e aap_configuration_secure_logging=false` to see the message |
| `{'playbook': ['Playbook not found for project.']}` | The SCM project is stale | The playbook syncs it (#148), but if the sync itself failed, check the project in the AAP UI |
| `Modifications to inputs are not allowed for credential types that are in use` | AAP refuses to modify a credential type's `inputs` when credentials exist | Delete the credential, then the credential type, via the API or AAP UI, then re-run — dispatch recreates both |
| A partial failure left some objects applied and others not | `infra.aap_configuration` applies objects in order; a failure mid-run is a partial apply | Re-run — dispatch is idempotent. The already-applied objects report `ok` |
| `check mode and async cannot be used on same task` | Running `validate.yml` without `--check` on ansible-core 2.16, or a gateway role that sets `async` unconditionally | Add `--check`; it's required (#173). If it still fails on a `gateway_*` role, add that role's wildcard var to the core < 2.17 skips in `validate.yml` (#854) |
| `Default choice must be answered from the choices listed` | AAP server-side survey validation rejected a default value | The `no_log` censoring hides this — re-run with `-e aap_configuration_secure_logging=false`, then fix the survey_spec |
| `Attempting to decrypt but no vault secrets found` | `--vault-id` missing from the command | Add `--vault-id sales.demos@~/secrets/.vault_pass_sales_demos` |
| `KeyError: 'id'` in `ah_ee_repository.py` | validate.yml on a never-configured environment — the registry hasn't been created yet (#106) | Run `config.yml` first, then `validate.yml --check` passes cleanly |
| `TypeError: function() argument 'code' must be code, not str` from a `callback/*.py`, before any task runs | The laptop's Python or ansible-core can't load a callback plugin (seen with Python 3.14 and a local stdout callback that subclasses `community.general.yaml`, #853) | Run from the EE as shown above; nothing in the repo is wrong |
| A warning that AAP has automated more nodes than it allows | AAP counts every server it has ever automated, including ones since removed | Raise `aap_subscription_quantity`, or remove old servers from the count in AAP. `config.yml` does not replace a subscription for this |
| `401` / `Unauthorized` on the first task | RHDP bearer token expired, or wrong password in the vault | Refresh `openshift_api_token` / `aap_password` in the vault |

### Deleting a credential type that AAP refuses to modify

AAP will not let you change a credential type's `inputs` (field definitions,
required fields) while any credential uses that type. `injectors` (extra_vars
mapping) can be changed freely.

```bash
HOST=$(grep -oP '(?<=^aap_hostname: ")[^"]+' inventory/group_vars/${ENV:-sandbox}/connection.yml)
PW=$(ansible-vault view playbooks/group_vars/all/secrets.yml \
       --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
     | python3 -c 'import sys,yaml; print(yaml.safe_load(sys.stdin)["env_secrets"]["'${ENV:-sandbox}'"]["aap_password"])')

CRED_TYPE="Sales Demos - Env Secrets"

CRED_IDS=$(curl -sk -u "admin:$PW" \
  "https://$HOST/api/controller/v2/credentials/?credential_type__name=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$CRED_TYPE'))")" \
  | python3 -c 'import sys,json; [print(c["id"]) for c in json.load(sys.stdin)["results"]]')

for id in $CRED_IDS; do
  curl -sk -u "admin:$PW" -X DELETE "https://$HOST/api/controller/v2/credentials/$id/"
  echo "Deleted credential $id"
done

TYPE_ID=$(curl -sk -u "admin:$PW" \
  "https://$HOST/api/controller/v2/credential_types/?name=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$CRED_TYPE'))")" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["results"][0]["id"])')

curl -sk -u "admin:$PW" -X DELETE "https://$HOST/api/controller/v2/credential_types/$TYPE_ID/"
echo "Deleted credential type $TYPE_ID"
```

Then re-run `config.yml` — dispatch recreates both from the YAML definitions.

Never paste a live cluster hostname, password, or token into a commit message,
issue, or PR. This repo is public — see `CLAUDE.md`.
