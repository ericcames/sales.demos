---
name: sales-demos-idm
description: "Build and check the Red Hat IdM demo: the IdM server, users, groups, HBAC and sudo as code, Linux servers joined to it, AAP sign-in through IdM or Active Directory, IdM-issued certificates, and an Active Directory domain controller that IdM trusts. Launches IdM Day 1 - 0 Workflow and AD Day 1 - 0 Workflow in AAP, then asks IdM, AD and a joined server directly. TRIGGER when: the user wants the IdM, identity, FreeIPA, Kerberos, HBAC, central sudo, AD trust or Active Directory demo, asks why an IdM or AD job failed, wants people added to IdM, or asks to sign in to AAP with an IdM or AD account. SKIP: if the user wants a plain Linux or Windows demo server — that is sales-demos-provision — or AAP's own teams and roles without IdM."
---

# sales-demos-idm

Everything runs from AAP except one step, marked below. Builds on OpenShift
Virtualization only.

**These servers are infrastructure.** No nightly teardown removes them. Together
they hold 16 GiB of the cluster's memory for as long as they exist.

## Preflight Check

```bash
# 1. The vault has the passwords (prints names, not values)
ansible-vault view playbooks/group_vars/all/secrets.yml \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  | python3 -c "import sys,yaml; e=yaml.safe_load(sys.stdin)['env_secrets']['sandbox']; [print('✅' if 'CHANGEME' not in str(e.get(k) or 'CHANGEME') else '❌', k) for k in ('idm_admin_password','idm_dm_password','idm_user_password','windows_admin_password')]"
```

If one is missing, add it to the vault, then run
[`/sales-demos-config`](https://github.com/ericcames/sales.demos/blob/main/.claude/skills/sales-demos-config/SKILL.md).

Then ask the environment, over MCP:

| Question | Call | Want |
|---|---|---|
| Is there an IdM server already? | `openshift-<env>` `resources_list`, `VirtualMachineInstance` in `sales-demos-identity-<env>` | `idm-lnx-1`, and `ad-win-1` once AD is built |
| Can Windows be built? (AD only) | `openshift-<env>` `resources_get`, `DataSource` `win2k22` in `openshift-virtualization-os-images` | `Ready` is `True`. If not, [`/sales-demos-windows-image`](https://github.com/ericcames/sales.demos/blob/main/.claude/skills/sales-demos-windows-image/SKILL.md) |

## Build

Launch these in AAP, in order. Each is safe to run again.

| Step | Launch | What it does |
|---|---|---|
| 1 | `IdM Day 1 - 0 Workflow`, about 20 minutes | The IdM server, then the users, groups and rules in git |
| 2 | `Linux Day 1 - 0 Workflow`, **Join IdM** = `yes` | A web server that takes its users, sudo and certificate from IdM |
| 3 | `AD Day 1 - 0 Workflow`, about 20 minutes | A Windows domain controller for `ad.lab`, IdM's trust in it, and AAP sign-in for AD users. The sign-in works once step 4 is done |
| 4 | `playbooks/idm_aap_trust.yml`, once per environment, **from the laptop** | AAP trusts IdM's CA. **It restarts AAP, so ask first** |
| 5 | `IdM Day 2 - Link AAP Login` | IdM users sign in to AAP |
| 6 | `Windows Day 1 - 0 Workflow`, **Join AD** = `yes`, after step 3 | A Windows server in the `ad.lab` domain; AD users sign in to it |

Steps 3 to 6 are optional. **Join IdM and Join AD are decided when the server is
built**: one built without it has to be rebuilt.

If a server joins after the trust was made, run `AD Day 1 - 3 Trust` again to
check AD users on it. They work without that.

`setup.yml` does steps 1, 3, 4 and 5 on every new environment (#1035), so use these
to repair one, or for an environment set up before that.

## Who is who

Every account below has the environment's `idm_user_password`. They are defined in
`playbooks/group_vars/idmservers/idm_objects.yml` and
`playbooks/group_vars/adservers/main.yml`.

| User | On a joined web server | In AAP |
|---|---|---|
| The permanent team (`idm_superusers`) | Sign in, full sudo | Superuser |
| `webops` | Sign in, httpd commands only | Can sign in, no role |
| `jr-dev` | Refused | Member of the Developers team |
| `dev-lead` | Refused | Admin of the Developers team |
| `auditor` | Refused | Read-only |
| `ad-admin@ad.lab` | Sign in, full sudo | Superuser |
| `ad-webops@ad.lab` | Sign in, httpd commands only | Can sign in, no role |
| `ad-auditor@ad.lab` | Refused | Read-only |
| `ad-dev-lead@ad.lab` | Refused | Admin of the Developers team |
| `ad-jr-dev@ad.lab` | Refused | Member of the Developers team |
| `ad-user@ad.lab` | Refused | Can sign in, no role |

In AAP, AD users type the short name, such as `ad-admin`. AAP asks AD directly;
IdM and the trust are not involved.

## Change something

- **Someone joins or leaves:** launch `IdM - Manage User`. It cannot make anyone
  an administrator, and it leaves the users defined in git alone.
- **A rule changes:** edit `idm_objects.yml`, merge, then launch
  `IdM Day 2 - Apply Identity as Code`.
- **AD people:** edit `adservers/main.yml`, merge, then launch
  `AD Day 1 - 2 Configure`, `AD Day 1 - 3 Trust` and `AD Day 1 - 4 Link AAP Login`.
- **Certificates:** launch `IdM Day 2 - Certificate Report`. It also publishes
  `certificates.html` on each joined web server.

## Verify

The jobs ask the servers themselves and fail if the answer is wrong. To see it
yourself, on a joined web server:

```bash
virtctl ssh -n sales-demos-<env> cloud-user@vm/web-lnx-1

id ad-admin@ad.lab                                          # AD user, IdM groups
sudo sssctl user-checks -a acct -s sshd ad-user@ad.lab      # Permission denied
sudo -l -U webops                                           # httpd commands only
```

To check AAP sign-in with AD accounts, from the laptop:

```bash
./utilities/run-playbook.sh playbooks/check_ad_login.yml --limit <env> -e target_env=<env>
```

The IdM web UI is
`https://idm-sales-demos-identity-<env>.<apps domain>/ipa/ui/`, user `admin`. It
is in `env-urls.yml` as `idm_ui`.

## When it fails

| Symptom | Cause |
|---|---|
| The IdM web UI answers 503 | IdM's CA is not published yet. Run `IdM Day 1 - 2 Configure` |
| `cannot join IdM`, no address on the identity network | The server was built without Join IdM. Rebuild it |
| `cannot join Active Directory`, no address on the identity network | The server was built without Join AD. Rebuild it |
| A joined Windows server fails after AD was rebuilt | It belongs to the old domain. Rebuild the server |
| AD users unknown on one server | Run `AD Day 1 - 3 Trust`. It refreshes that server's cache and checks it |
| Trust fails after AD was rebuilt | Run `AD Day 1 - 3 Trust`. It replaces the trust with the old forest |
| AAP refuses an IdM password it took before | Run `IdM Day 2 - Link AAP Login`. It sets a new bind password on both sides |
| AAP refuses an AD password | Run `AD Day 1 - 4 Link AAP Login`. It renews the certificate if needed and sets a new bind password. If IdM was rebuilt, do step 4 first |

## Present it

The run sheet and talk track are in
[sales.demos-docs](https://ericcames.github.io/sales.demos-docs/demos/identity/idm/).

## Remove

`AD Day 1 - Teardown` and `IdM Day 1 - Teardown`, each with its question answered
`yes`. **Never put either on a schedule.** Removing IdM also breaks sign-in on
every joined server and every IdM login to AAP, so confirm with the user first.
