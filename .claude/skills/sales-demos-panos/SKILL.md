---
name: sales-demos-panos
description: "Build the Palo Alto demo on AWS: a web server with no public address behind a VM-Series firewall, with the zones, address translation and security rules created by Ansible. Launches Palo Alto Day 1 - 0 Workflow in AAP, checks the app answers through the firewall and an unruled port does not, and tears it down. TRIGGER when: the user wants the Palo Alto, PAN-OS, Panos or firewall demo, asks for a firewall in front of a web app, asks why the Palo Alto workflow failed, or wants it removed. SKIP: if the user wants a load balancer — that is sales-demos-f5 — or web servers with no firewall — that is sales-demos-provision."
---

# sales-demos-panos

Runs `Palo Alto Day 1 - 0 Workflow`. The firewall steps build on Mark Lowcher's
[panos](https://gitlab.com/mlowcher/panos) playbooks.

**This costs money every hour**: the firewall licence, its instance, and a web
server. Confirm with the user before launching, and stop it or tear it down
afterwards.

## Preflight Check

```bash
# 1. The environment has AWS keys and a firewall password (prints names, not values)
ansible-vault view playbooks/group_vars/all/secrets.yml \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  | python3 -c "import sys,yaml; e=yaml.safe_load(sys.stdin)['env_secrets']['sandbox']; [print('✅' if 'CHANGEME' not in str(e.get(k) or 'CHANGEME') else '❌', k) for k in ('aws_access_key_id','aws_secret_access_key','panos_admin_password')]"
```

If `panos_admin_password` is missing, add it to the vault under the environment:
14 characters or more, with upper, lower, a digit and one of `_ . + -`. Then run
`config.yml`, which also fills in your laptop's address as the one allowed to
open the firewall admin page.

The AWS account must have accepted the Palo Alto terms. The workflow checks
first, and prints the link if it has not. On that page, accept only: do not
launch anything from it.

## Run

Launch `Palo Alto Day 1 - 0 Workflow` in AAP. It runs from AAP only, because the
admin page opens to AAP's address.

| Variable | Values | Default |
|---|---|---|
| `firewall_admin_from` | one IPv4 address, or empty | the laptop that last ran `config.yml` |

It takes about 25 minutes. The steps run in a line, and it is quiet for about ten
of them while the firewall boots. The web server has no public address, so nothing can configure
it until the firewall passes its SSH.

**Do not run other Linux jobs during the first 15 minutes.** The new server is
already in AAP's `linuxweb` group, so they would try it and fail until
`3 Connect Networks` is done.

`Palo Alto Day 1 - 5 App Rule` also works on its own. It adds the one rule that
opens the app. Launch it with `state: absent` to close the app again.

To show Ansible reading the firewall before it changes anything, launch
`Palo Alto Day 2 - Gather Facts`. It prints the version, sessions, zones, and
every rule with how often it was used.

## Handle a firewall change request

Launch `Palo Alto Day 2 - 0 Firewall Change Request`, then approve it in AAP.

| Variable | Values | Default |
|---|---|---|
| `access_from` | one IPv4 address, or `any` | `any` |
| `access_port` | `8080`, `443`, `80` | `8080` |
| `access_reason` | text, kept on the rule | the monitoring team's request |

Before asking for approval it checks whether a rule already allows the access.
If one does, the first step names it and the workflow stops there, in red. Port
`80` shows this. The defaults open the server's status page on 8080.

To show it again, launch `Palo Alto Day 2 - Remove Access` with the same answers.

## Block an attacker

1. Launch `Palo Alto Day 2 - Raise an Attack Alert`. The survey asks for an
   address. The default belongs to nobody; for a live effect, use a phone on
   mobile data that has the app open, and its address from
   <https://checkip.amazonaws.com>.
2. Event-Driven Ansible launches `Palo Alto Day 2 - Block an Attacker`. The job
   says which rule the firewall now applies to that address.
3. `Palo Alto Day 2 - Unblock an Address` lets it in again.

Blocking takes seconds because it only tags the address. A standing rule drops
everything with the tag, so nothing is committed, and the backup story does not
report it as a manual change.

It refuses private addresses, ranges, AAP's address and the presenter's. The
presenter's is the `firewall_admin_from` given at build time.

This needs `env_secrets.<env>.eda_event_stream_token` in the vault, the same one
the AWS drift demo uses.

## Undo a manual change

Every change AAP commits is saved to the private repository
`sales.demos-network-backups`, as a commit that says why. So anything that
differs from the last backup was done by hand.

1. In the admin page, change something, such as a security rule's action, and
   **commit it**. Until it is committed it is not running and does not show, and
   AAP's next commit would include it as if it were AAP's own.
2. Launch `Palo Alto Day 2 - 0 Undo a Manual Change`. The first step lists what
   changed. Password hashes and keys are never shown.
3. Approve it in AAP. The backup goes back and the last step proves they match.

If nothing changed, the first step says so and the workflow stops, in red.

To keep a manual change instead, launch `Palo Alto Day 2 - Backup`. It becomes
the new starting point.

If AAP changes the firewall while a manual change is still there, it does not
save a new backup, and its log says why. Undo or accept the manual change, then
carry on. Undoing it then also undoes AAP's change, and the list shows both.

This needs `network_backups_deploy_key` in the vault. Without it the firewall
jobs work and skip the backup.

## Verify

The last step, `Palo Alto Day 1 - 6 Check`, opens the app through the firewall
and proves port 8080, which has no rule, does not answer. Check it yourself too:

```bash
curl -s -m 10 http://<outside_host>/ | grep -o '<title>[^<]*'
curl -s -m 10 http://<outside_host>:8080/ || echo blocked
```

`outside_host` and `admin_url` are variables on the firewall's host in AAP. Sign
in to the admin page as `admin`. Its certificate is self-signed, so a browser
warns first.

## Stop overnight, start again

`Palo Alto Day 1 - Stop` runs every evening (6 PM and 10 PM Phoenix time on
sandbox, 6 PM on demo). Working late? Turn off the 6 PM schedule in AAP. Stopped,
only the disks and the two fixed addresses are billed.

Nothing starts it for you. Before a demo, launch `Palo Alto Day 1 - Start`. It
finishes when the app answers, about three minutes later, and every address is the
same as before. Rules survive a stop. Addresses blocked by the attacker story do
not, so each demo starts with none blocked.

## Remove

Launch `Palo Alto Day 1 - Teardown`. The nightly teardowns never remove it.

Its Terraform state is in the OpenShift cluster, so remove it before that cluster
expires. After that, nothing here can delete it.
