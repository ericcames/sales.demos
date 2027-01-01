---
name: sales-demos-netlab
description: "Build and run the network lab on Azure: four virtual routers from Cisco, Arista and Juniper, with an AAP execution node beside them. Launches Network Lab Day 1 - 0 Workflow in AAP, checks that all four routers answer and see each other, runs the read-only jobs (facts, report, backup), starts and stops the lab, and removes it. TRIGGER when: the user wants the network lab, containerlab, Cisco, Arista or Juniper routers, a multi-vendor network demo, or an AAP execution node on Azure, asks how to log in to rtr1 to rtr4, says their laptop can no longer reach the lab, or asks why a Network Lab job is pending or failed. SKIP: if the user wants a firewall in front of an app — that is sales-demos-panos — or a load balancer — that is sales-demos-f5."
---

# sales-demos-netlab

Runs `Network Lab Day 1 - 0 Workflow`. It builds two Azure VMs:

| VM | What it does |
|---|---|
| `netlab` | Runs the four routers, as virtual machines in containers |
| `netlab-node` | An AAP execution node: AAP sends the network jobs here |

| Router | Device | Laptop port |
|---|---|---|
| `rtr1` | Cisco C8000V, a router | 2322 |
| `rtr2` | Arista vEOS, a switch | 2323 |
| `rtr3` | Juniper vSRX, a firewall | 2424 |
| `rtr4` | Arista vEOS, a switch | 2325 |

They are wired in a line: rtr3, rtr1, rtr2, rtr4.

**This costs money every hour**, about $0.60 (an estimate). Confirm with the
user before launching, and stop it afterwards.

## Credit

This lab stands on other people's work. Keep these links when you write about it:

- [redhatautomation/containerlab_azure](https://gitlab.com/redhatautomation/containerlab_azure):
  the topology, router configurations and images. Downloaded when the lab is
  built, never copied here.
- [network-automation/toolkit](https://github.com/network-automation/toolkit)
  (GPL-3.0): the facts, backup and report roles. Downloaded from
  [our unchanged fork](https://github.com/ericcames/network-toolkit).
- [rhpds/zt-network-automation-workshop](https://github.com/rhpds/zt-network-automation-workshop)
  (MIT): the restart service and the fix for slow Cisco boots.

## Preflight Check

```bash
# 1. The environment has Azure keys and a router password (prints names, not values)
ansible-vault view playbooks/group_vars/all/secrets.yml \
  --vault-id sales.demos@~/secrets/.vault_pass_sales_demos \
  | python3 -c "import sys,yaml; e=yaml.safe_load(sys.stdin)['env_secrets']['sandbox']; [print('✅' if 'CHANGEME' not in str(e.get(k) or 'CHANGEME') else '❌', k) for k in ('azure_client_id','azure_client_secret','netlab_password')]"
```

If `netlab_password` is missing, add it to the vault under the environment: 16
or more letters and digits, nothing else. Then run `config.yml`, which also fills
in your laptop's address as the one allowed in.

The Red Hat activation key must offer the AAP packages. The join step fails and
says so if it does not.

## Run

Launch `Network Lab Day 1 - 0 Workflow` in AAP. It runs from AAP only, because
the execution node opens to AAP's address.

| Variable | Values | Default |
|---|---|---|
| `laptop_address` | one IPv4 address, or empty to keep the current one | the laptop that last ran `config.yml` |

Then the read-only jobs, in any order:

| Job | What it shows |
|---|---|
| `Network Lab Day 2 - Gather Facts` | Three vendors, one playbook, one table |
| `Network Lab Day 2 - Report` | A web page of interfaces, addresses and routing, on port 8080 of the lab |
| `Network Lab Day 2 - Check Standards` | Time servers compared with the standard on rtr1, rtr2 and rtr4, and the exact commands that would fix them |
| `Network Lab Day 2 - Backup` | Every configuration saved to the private `sales.demos-network-backups` |

One job changes a device: `Network Lab Day 2 - Set Banner` sets the login message
(`banner_text`, from its survey) on rtr1, or on all four with the limit `network`.
A second run changes nothing, and the devices forget it when the lab stops.

`Network Lab Day 2 - Fix Drift (as code)`, in Automation Orchestrator, finds a
changed time server, asks for approval, fixes it and proves it. With
`servicenow_host`, `servicenow_username` and `servicenow_password` in the vault,
it also opens a ServiceNow incident and resolves it, or notes the rejection on it.
Without them those steps skip.

## Log in from the laptop

The lab's name is `lab_fqdn` on any host in the `Network Lab` inventory. The user
is `admin` and the password is `netlab_password` in the vault.

```bash
ssh -o ServerAliveInterval=30 -p 2322 admin@<lab_fqdn>     # rtr1, Cisco. The others are 2323, 2424, 2325
```

Try `show version`, then `show ip interface brief`, then `exit`.

**`REMOTE HOST IDENTIFICATION HAS CHANGED`?** The devices make new SSH keys each time
the lab starts (#1111). Save the current ones, or have it done at each login:

```bash
./utilities/netlab-ssh-keys.sh <lab_fqdn>
./utilities/netlab-ssh-keys.sh --install      # once, from the main checkout
```

**Cannot connect any more?** The laptop's address changed. Launch
`Network Lab Day 1 - Set Laptop Address` with the one
<https://checkip.amazonaws.com> shows. It rebuilds nothing.

## Verify

`Network Lab Day 1 - 4 Check` logs in to all four and proves they see each other:
OSPF between rtr1 and rtr3, BGP between rtr1 and rtr2, LLDP between rtr2 and
rtr4. Check it yourself too, with the login above.

## When something is wrong

| Symptom | Cause |
|---|---|
| A Network Lab job stays **pending** | The execution node is off or not joined. Launch `Network Lab Day 1 - Start`. It waits on purpose: running it in the cluster would fill the cluster's disk |
| A router refuses the password for minutes | It is still starting. The Cisco router is the slowest |
| Changes made on a router are gone | The lab was stopped. Routers always start from their original configurations |

**Never give the `Network Lab EE` to a template without the `Network Lab`
instance group.** It is 3.6 GB, and pulling it into the cluster twice filled the
node's disk (#1071).

## Stop overnight, start again

`Network Lab Day 1 - Stop` runs every evening (6:20 and 10:20 PM Phoenix time on
sandbox, 6:20 PM on demo). Working late? Turn off the 6 PM schedule in AAP.

Nothing starts it for you. Launch `Network Lab Day 1 - Start`, which finishes
when all four routers answer and the report page is rebuilt. Every address stays
the same. **The link to the page is the last line of its last job**, `Network Lab
Day 2 - Report`, and is also under Artifacts on that job's Details tab. The full
build ends the same way.

## Remove

Launch `Network Lab Day 1 - Teardown` and answer yes. No schedule ever does.

Its Terraform state is in the OpenShift cluster, so remove it before that cluster
expires. After that, nothing here can delete it.
