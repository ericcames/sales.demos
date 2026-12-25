---
name: sales-demos-f5
description: "Build the F5 demo on AWS: two web servers behind an F5 BIG-IP, with the certificate, profiles, pool and virtual server created by Ansible. Launches F5 Day 1 - 0 Workflow in AAP, checks the app answers from both servers, patches the servers with the app staying up, stops and starts them, and tears it down. TRIGGER when: the user wants the F5 demo, a BIG-IP, a load balancer, a VIP or a pool built, asks for rolling patching behind a load balancer, asks why the F5 workflow failed, or wants it stopped, started or removed. SKIP: if the user wants web servers with no load balancer — that is sales-demos-provision."
---

# sales-demos-f5

Runs `F5 Day 1 - 0 Workflow`. The F5 steps are ported from Mark Lowcher's
[F5_examples](https://gitlab.com/mlowcher/F5_examples).

**This costs money every hour**: the BIG-IP licence, its instance, and two web
servers. Confirm with the user before launching, and tear it down afterwards.

## Preflight Check

```bash
# 1. The environment has AWS keys and a BIG-IP password (prints names, not values)
ansible-vault view playbooks/group_vars/all/secrets.yml \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  | python3 -c "import sys,yaml; e=yaml.safe_load(sys.stdin)['env_secrets']['sandbox']; [print('✅' if 'CHANGEME' not in str(e.get(k) or 'CHANGEME') else '❌', k) for k in ('aws_access_key_id','aws_secret_access_key','bigip_admin_password')]"
```

If `bigip_admin_password` is missing, add it to the vault under the environment:
14 characters or more, with upper, lower, a digit and one of `_ . + -`. Then run
`config.yml`, which also fills in your laptop's address as the one allowed to
open the BIG-IP admin page.

The AWS account must have accepted the F5 terms. The workflow checks first, and
prints the link if it has not.

## Run

Launch `F5 Day 1 - 0 Workflow` in AAP. It runs from AAP only, because the admin
page opens to AAP's address.

| Variable | Values | Default |
|---|---|---|
| `app_name` | letters, digits, underscores | `cool_app` |
| `bigip_admin_from` | one IPv4 address, or empty | the laptop that last ran `config.yml` |

Two more workflows act on a BIG-IP that is already running, so the app can be
deployed and removed live without rebuilding anything:

- `F5 Day 2 - Deploy Web App` — the certificate, profiles, pool and virtual server.
  The Day 1 workflow ends by running this one.
- `F5 Day 2 - Remove Web App` — takes them off again. The servers stay up.

To show Ansible reading the BIG-IP before it changes anything, launch
`F5 Day 2 - Gather Facts`. It prints the version, virtual servers, pools, and
which servers are up.

## Verify

The last step, `F5 Day 1 - 9 Check`, prints the address and how many of 20 visits
each server answered. Ask the app yourself too. The certificate is self-signed,
so a browser warns first:

```bash
for i in $(seq 6); do curl -sk https://<vip_host>/ | grep -o '<title>[^<]*'; done
```

Both servers should appear.

## Patch the servers with the app staying up

A new build is ready to patch: each server has one update waiting, `openssl`. **Before
showing it again, launch `F5 Day 2 - Prepare for Patching`**, or there is nothing
to install. It updates both servers fully and puts `openssl` back a version. Do it
before the meeting, because it can reboot both servers at once.

Launch `F5 Day 2 - 0 Rolling Patching`, then approve it in AAP. One server at a
time leaves the pool, gets every update, reboots if RHEL asks for it, and returns
once it is healthy. Set `patch_reboot` to `always` to show a reboot regardless.

The patch job opens the app two or three times a second and prints how many
requests it sent and how many failed. One failure fails the job.

If a server is unhealthy afterwards, it stays out of the pool and the run stops.
Fix the server, then launch **`F5 Day 2 - 1 Rolling Patch`** on its own. The
workflow will not start, because its first check needs every server answering.

## Keep it overnight

The nightly teardown leaves the BIG-IP and its web servers alone. They are
stopped instead, at 6:10 PM Phoenix time and on sandbox again at 10:10 PM, so
do not start a demo just before that.

- **`F5 Day 1 - Start`** before a demo. **Nothing starts them automatically.** It
  finishes when every server is healthy and the app answers. The addresses do
  not change.
- **`F5 Day 1 - Stop`** when you are done. It saves the BIG-IP's configuration
  first, so changes you made by hand survive.

While stopped, the servers' disks and four fixed addresses are still billed, and
the web servers are disabled in AAP so other Linux jobs skip them.

## Remove

Launch `F5 Day 1 - Teardown`. **Do this before the OpenShift cluster expires**: the
Terraform state is in the cluster, and without it the servers stay on AWS, billed.
