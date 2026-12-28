# ---------------------------------------------------------------------------
# main.tf — the namespace, the VMs, and a Service per VM.
#
# Each VM clones a boot-source DataSource into its own DataVolume and takes its
# sizing from an sd1.* cluster instance type plus an OS preference.
#
# WHY A SERVICE. Azure gave each VM a public IP and FQDN. OpenShift Virt gives
# neither: a VM gets a pod-network address that is unknown until it boots and
# changes on restart, so it cannot appear in a plan-time output. A ClusterIP
# Service gives a stable in-cluster DNS name, known before anything is created,
# which is what the inventory outputs publish. AAP runs on this same cluster, so
# it can reach the VMs there.
#
# APPLY DOES NOT MEAN RUNNING. The default StorageClass is WaitForFirstConsumer,
# so the PVC binds and the disk clones only once the VM first schedules.
# terraform apply returns well before the guest is up.
# ---------------------------------------------------------------------------

# THE NAMESPACE AND THE sd1.* CATALOG ARE NO LONGER TERRAFORM'S (#348).
#
# They used to live here behind `var.manage_shared_objects`, which was true only
# for Linux. That made the Linux state their owner — and `terraform destroy`
# deletes what a state owns. Deleting a namespace deletes everything in it, so
# tearing down Linux while a Windows VM was running would have destroyed the
# Windows VM: exactly the failure #301 introduced per-OS state to prevent. #301
# stopped one OS planning the OTHER OS's VM for destruction; it did not stop one
# OS deleting the namespace that VM lives in.
#
# Both objects are shared, cluster-lifetime, and must outlive either OS, so
# playbooks/tasks/ensure_shared_objects.yml now creates them idempotently before
# terraform runs — for BOTH OSes, and teardown leaves them alone. Resources below
# reference var.namespace directly and no longer depend on a namespace resource.

# ---------------------------------------------------------------------------
# Instance IDs — unique per build, stable across converging applies (#354).
#
# random_id persists in state until `terraform destroy` drops it, so the AAP
# host name stays the same across re-applies but differs across genuine
# build/teardown/build cycles. It appears ONLY in outputs, never in a
# kubernetes_manifest, so the plan-time-known constraint is not triggered.
#
# ONE PER VM SINCE #389, not one per state. A farm whose members shared a hex
# would put them all on the same Host Metrics row, which is the exact defect
# #354 existed to fix — it would have been fixed for one VM and reintroduced
# for three. The index is the same one `local.vm_names` uses, so
# `random_id.windows_instance[i]` belongs to `local.vm_names[i]`.
# ---------------------------------------------------------------------------

resource "random_id" "linux_instance" {
  count       = local.create_linux ? var.vm_count : 0
  byte_length = 3
}

resource "random_id" "windows_instance" {
  count       = local.create_windows ? var.vm_count : 0
  byte_length = 3
}

# ---------------------------------------------------------------------------
# Linux — RHEL 9 from the CNV-shipped boot source. Works today.
# ---------------------------------------------------------------------------

resource "kubernetes_manifest" "linux_vm" {
  count = local.create_linux ? var.vm_count : 0

  # KubeVirt's mutating webhook fills in defaults the manifest never sent —
  # domain.machine, domain.firmware, domain.resources, template metadata, and
  # DataVolume template defaults. Without declaring those subtrees server-managed,
  # the provider compares what it sent against what came back and fails with
  # "Provider produced inconsistent result after apply", even though the object
  # was created correctly. Note this list REPLACES the default
  # ["metadata.annotations", "metadata.labels"], so both are repeated here.
  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
    "spec.template.spec.domain",
    "spec.template.metadata",
    "spec.dataVolumeTemplates",
    "spec.runStrategy",
  ]

  manifest = {
    apiVersion = "kubevirt.io/v1"
    kind       = "VirtualMachine"
    metadata = {
      name      = local.vm_names[count.index]
      namespace = var.namespace
      labels    = merge(local.common_labels, { "sales-demos/os" = "linux" })
    }
    spec = {
      # runStrategy, NOT the deprecated `running` (#632). The two are mutually
      # exclusive, and KubeVirt's lifecycle API -- the OpenShift MCP server's
      # vm_lifecycle, the console's Stop/Start -- patches runStrategy, so a VM
      # declared with `running` could not be stopped or started by anything but
      # virtctl. Existing VMs are migrated before apply by
      # playbooks/tasks/terraform_ocpvirt.yml. spec.runStrategy stays in
      # computed_fields so a VM stopped on purpose is not a Terraform diff.
      runStrategy = "Always"

      instancetype = {
        kind = "VirtualMachineClusterInstancetype"
        name = local.instancetype
      }
      preference = {
        kind = "VirtualMachineClusterPreference"
        name = "rhel.9"
      }

      dataVolumeTemplates = [{
        metadata = {
          name = "${local.vm_names[count.index]}-root"
        }
        spec = {
          sourceRef = {
            kind      = "DataSource"
            name      = var.linux_datasource_name
            namespace = var.datasource_namespace
          }
          storage = {
            resources = {
              requests = {
                storage = "${local.linux_disk_gb}Gi"
              }
            }
          }
        }
      }]

      template = {
        metadata = {
          # This subtree is x-kubernetes-preserve-unknown-fields, so the provider
          # has no schema for it and infers the type from the manifest written
          # here. That makes the KEY SET load-bearing: it must match what the
          # server returns exactly. KubeVirt's webhook stamps
          # kubevirt.io/pci-topology-version and a null creationTimestamp onto
          # every template, so both are declared below even though neither is
          # ours to set. Omit them and plan fails reading the refreshed object
          # back (`can't use tftypes.Object[...] as tftypes.Object[...]`); omit
          # them at apply and it is "Provider produced inconsistent result after
          # apply: incorrect object attributes".
          #
          # computed_fields (spec.template.metadata, above) covers the VALUES, so
          # the "v3" below is only a placeholder the server overwrites — a bump
          # to v4 costs nothing. A NEW annotation key would need adding here.
          creationTimestamp = null
          annotations = {
            "kubevirt.io/pci-topology-version" = "v3"
          }
          labels = merge(local.common_labels, {
            "sales-demos/vm" = local.vm_names[count.index]
            "sales-demos/os" = "linux"
          })
        }
        spec = merge({
          # Required by the VirtualMachine CRD even though the instance type
          # supplies CPU and memory. It must not carry cpu or memory: setting
          # either conflicts with the instancetype and the webhook rejects it.
          # `interfaces` is not sizing; it appears only with a secondary network
          # (#990), and otherwise devices stays exactly the {} it always was.
          domain = {
            devices = merge({}, [
              for _ in [1] : { interfaces = local.secondary_interfaces[count.index] } if local.create_secondary
            ]...)
          }
          volumes = [
            {
              name = "rootdisk"
              dataVolume = {
                name = "${local.vm_names[count.index]}-root"
              }
            },
            {
              name = "cloudinitdisk"
              cloudInitNoCloud = merge({
                userData = <<-EOT
                  #cloud-config
                  user: ${var.linux_admin_username}
                  ${var.linux_admin_password != "" ? "password: ${var.linux_admin_password}\nchpasswd: { expire: False }" : ""}
                  ssh_pwauth: ${var.demo_ssh_public_key != "" ? "false" : "true"}
                  ${var.demo_ssh_public_key != "" ? "ssh_authorized_keys:\n  - ${var.demo_ssh_public_key}" : ""}
                  ${var.openshift_apps_domain != "" ? "write_files:\n  - path: /etc/cockpit/cockpit.conf\n    content: |\n      [WebService]\n      AllowUnencrypted = true\n      Origins = https://${local.cockpit_route_hosts[count.index]}" : ""}
                EOT
                }, [
                # Static address on the second NIC (#990). Absent, cloud-init
                # falls back to DHCP on the only NIC, as before.
                for _ in [1] : { networkData = local.linux_network_data[count.index] } if local.create_secondary
              ]...)
            },
          ]
          }, [
          for _ in [1] : { networks = local.secondary_networks } if local.create_secondary
        ]...)
      }
    }
  }

  depends_on = [
    terraform_data.memory_budget,
    terraform_data.secondary_network,
  ]
}

# ---------------------------------------------------------------------------
# Windows — boots once this environment has been linked to a published golden
# image. Run playbooks/link_windows_image.yml (skill: ocpvirt-windows-image).
#
# CNV ships win2k22 as an EMPTY DataSource placeholder: SSP creates it, it is
# listed, and it reports Ready=False "PVC not found", because Red Hat cannot
# redistribute Windows media. link_windows_image.yml adds a DataImportCron
# template to the HyperConverged CR that imports the containerdisk from a
# private quay repository and takes ownership of that placeholder — the same
# mechanism that keeps rhel9 populated.
#
# UNLINKED, this module would still create the VM, and it would wait forever on
# a DataVolume that never imports. provision_vm.yml checks the DataSource and
# fails before Terraform runs (#615); a bare `terraform apply` has no such check.
#
# Building and publishing the image itself is ericcames/image.builder.pipeline#24.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# The sysprep answer file (#201).
#
# The golden image is published GENERALIZED — image.builder.pipeline's
# build_windows_image.yml runs `sysprep /generalize /oobe /shutdown` from its own
# answer file — so a clone boots into the OOBE specialize pass. Without an answer
# file waiting for it, it stops at the region-select screen forever, and the
# Administrator password baked into the image was random and discarded at build
# time. THAT is what this Secret fixes; the disk clone itself always worked.
#
# A Secret, not a ConfigMap: it carries a password. KubeVirt accepts either and
# reads the key `Unattend.xml`.
#
# ---------------------------------------------------------------------------
# TWO BUGS BLOCKED THIS — one producer-side, one here — and both had to be fixed.
# ---------------------------------------------------------------------------
# Windows has TWO answer-file search orders, not one:
#
#   1. During a fresh Windows Setup install:  searches for `Autounattend.xml`
#   2. During mini-setup after sysprep:       searches for `Unattend.xml`
#
# A sysprepped clone runs path 2, so the CD must contain `Unattend.xml`. This
# key was `autounattend.xml` — the fresh-install name — and Windows never looked
# at it. That error was invisible because a second bug masked it:
#
# The golden image cached the BUILD's answer file in %WINDIR%\Panther (search
# position 3), which wins before removable media (position 4). That cached file
# contained the build password, so even if the filename had been correct the
# cache would have prevented loading the consumer's answer file. Fixed by
# deleting the cache before sysprep: ericcames/image.builder.pipeline#69 (PR #71).
#
# With the cache gone, the filename mismatch became the remaining failure. The
# key is now `Unattend.xml` — the name Windows searches for after sysprep.
#
# THE PASSWORD IS THIS ENVIRONMENT'S OWN `windows_admin_password` (#305), no
# longer the Linux one. #201 had merged them because the old key was a single
# GLOBAL value baked into an image both environments pull, irreconcilable with a
# per-environment credential. Moving the real password onto the clone — which is
# what this resource does — is what removed that constraint, so splitting them
# again per environment does not reintroduce it.
#
# CIS L1 for Windows Server 2022 requires 14 characters. Sysprep silently fails
# to create the account below if the password is rejected, and the guest boots to
# a desktop where WinRM never answers, so provision_vm.yml asserts the length
# rather than letting that happen.
# ---------------------------------------------------------------------------

resource "kubernetes_secret" "windows_sysprep" {
  count = local.create_windows ? var.vm_count : 0

  metadata {
    name      = "${local.vm_names[count.index]}-sysprep"
    namespace = var.namespace
    labels    = merge(local.common_labels, { "sales-demos/os" = "windows" })
  }

  data = {
    "Unattend.xml" = <<-EOT
      <?xml version="1.0" encoding="utf-8"?>
      <unattend xmlns="urn:schemas-microsoft-com:unattend">
        <settings pass="specialize">
          <component name="Microsoft-Windows-Shell-Setup"
                     processorArchitecture="amd64"
                     publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <ComputerName>${local.vm_names[count.index]}</ComputerName>
          </component>
          <component name="Microsoft-Windows-TerminalServices-LocalSessionManager"
                     processorArchitecture="amd64"
                     publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <fDenyTSConnections>false</fDenyTSConnections>
          </component>

          <!-- ================================================================
               #377: STAGE THE WinRM SETUP SO IT DOES NOT NEED A HUMAN.

               FirstLogonCommands below runs only after somebody logs in, and a
               CIS L1 image is built to stop that happening unattended. Measured
               on the guest's own disk, from the hardened image:

                 legalnoticecaption = 'DoD Notice and Consent Banner'
                 disablecad         = '0'      (CTRL+ALT+DEL required)

               Either alone blocks AutoAdminLogon, so the clone boots to a
               consent banner and waits for a click that never comes. The
               evidence that neither FirstLogonCommand ran:
               LocalAccountTokenFilterPolicy absent, and exactly ONE certificate
               in the machine store - still the build-time thumbprint the HTTPS
               listener points at. Port 5986 answers and resets without ever
               presenting a certificate, and the guest is unmanageable for life.

               NOTE THE PRECEDENCE TRAP: Winlogon\DisableCAD is 1, set by the
               build. The POLICY key Policies\System\disablecad is 0, and policy
               wins. Reading only the first says CTRL+ALT+DEL is not required.

               (An earlier theory blamed CIS 18.5.1 AutoAdminLogon=0. That is
               wrong - the unattend's oobeSystem pass overrides it and the guest
               really does have AutoAdminLogon=1, DefaultUserName=demoadmin.
               Recorded so nobody re-derives it.)

               specialize runs as SYSTEM with no logon, so it stages
               SetupComplete.cmd - Windows' documented hook that runs at the end
               of Setup, still as SYSTEM, still before any logon prompt, with the
               ComputerName already final.

               Each line is echoed separately and deliberately contains no
               & | < > characters, so nothing needs escaping through BOTH the XML
               and cmd. Keep it that way.
               ================================================================ -->
          <component name="Microsoft-Windows-Deployment"
                     processorArchitecture="amd64"
                     publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <RunSynchronous>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>1</Order>
                <Description>Create the Setup scripts directory</Description>
                <Path>cmd /c md C:\Windows\Setup\Scripts</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>2</Order>
                <Description>winrm-https.ps1: keep going past non-fatal errors</Description>
                <Path>cmd /c echo $ErrorActionPreference='Continue'&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>3</Order>
                <Description>winrm-https.ps1: log what happened, since nobody is watching</Description>
                <Path>cmd /c echo Start-Transcript -Path 'C:\Windows\Setup\Scripts\winrm-https.log' -Force&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>4</Order>
                <Description>winrm-https.ps1: let non-built-in admins authenticate over WinRM</Description>
                <Path>cmd /c echo reg add "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" /v LocalAccountTokenFilterPolicy /t REG_DWORD /d 1 /f&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>5</Order>
                <Description>winrm-https.ps1: enable PS remoting</Description>
                <Path>cmd /c echo Enable-PSRemoting -Force -SkipNetworkProfileCheck&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>6</Order>
                <Description>winrm-https.ps1: drop the stale HTTPS listener from the image</Description>
                <Path>cmd /c echo foreach ($l in Get-ChildItem 'WSMan:\localhost\Listener') { if ($l.Keys -match 'HTTPS') { Remove-Item -Path $l.PSPath -Recurse -Force -ErrorAction SilentlyContinue } }&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>7</Order>
                <Description>winrm-https.ps1: mint a certificate for THIS machine name</Description>
                <Path>cmd /c echo $c = New-SelfSignedCertificate -DnsName $env:COMPUTERNAME -CertStoreLocation Cert:\LocalMachine\My&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>8</Order>
                <Description>winrm-https.ps1: bind the HTTPS listener to it</Description>
                <Path>cmd /c echo New-Item -Path 'WSMan:\localhost\Listener' -Transport HTTPS -Address * -CertificateThumbPrint $c.Thumbprint -Force&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>9</Order>
                <Description>winrm-https.ps1: open 5986 through the CIS-enabled firewall</Description>
                <Path>cmd /c echo [void](New-NetFirewallRule -DisplayName 'WinRM HTTPS' -Direction Inbound -LocalPort 5986 -Protocol TCP -Action Allow -ErrorAction SilentlyContinue)&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>10</Order>
                <Description>winrm-https.ps1: restart WinRM and close the transcript</Description>
                <Path>cmd /c echo Restart-Service WinRM&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>11</Order>
                <Description>winrm-https.ps1: stop the transcript</Description>
                <Path>cmd /c echo Stop-Transcript&gt;&gt;C:\Windows\Setup\Scripts\winrm-https.ps1</Path>
              </RunSynchronousCommand>
              <RunSynchronousCommand wcm:action="add"
                                     xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>12</Order>
                <Description>SetupComplete.cmd: run it at the end of Setup, as SYSTEM, before any logon</Description>
                <Path>cmd /c echo powershell -NoProfile -ExecutionPolicy Bypass -File C:\Windows\Setup\Scripts\winrm-https.ps1&gt;&gt;C:\Windows\Setup\Scripts\SetupComplete.cmd</Path>
              </RunSynchronousCommand>${try(local.windows_secondary_steps[count.index], "")}
            </RunSynchronous>
          </component>
        </settings>

        <settings pass="oobeSystem">
          <component name="Microsoft-Windows-International-Core"
                     processorArchitecture="amd64"
                     publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <InputLocale>en-US</InputLocale>
            <SystemLocale>en-US</SystemLocale>
            <UILanguage>en-US</UILanguage>
            <UserLocale>en-US</UserLocale>
          </component>
          <component name="Microsoft-Windows-Shell-Setup"
                     processorArchitecture="amd64"
                     publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
            <OOBE>
              <HideEULAPage>true</HideEULAPage>
              <HideLocalAccountScreen>true</HideLocalAccountScreen>
              <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
              <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
              <NetworkLocation>Work</NetworkLocation>
              <ProtectYourPC>3</ProtectYourPC>
            </OOBE>

            <UserAccounts>
              <AdministratorPassword>
                <Value>${var.windows_admin_password}</Value>
                <PlainText>true</PlainText>
              </AdministratorPassword>
              <LocalAccounts>
                <LocalAccount wcm:action="add"
                              xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                  <Name>${var.windows_admin_username}</Name>
                  <DisplayName>${var.windows_admin_username}</DisplayName>
                  <Group>Administrators</Group>
                  <Password>
                    <Value>${var.windows_admin_password}</Value>
                    <PlainText>true</PlainText>
                  </Password>
                </LocalAccount>
              </LocalAccounts>
            </UserAccounts>

            <AutoLogon>
              <Enabled>true</Enabled>
              <LogonCount>1</LogonCount>
              <Username>${var.windows_admin_username}</Username>
              <Password>
                <Value>${var.windows_admin_password}</Value>
                <PlainText>true</PlainText>
              </Password>
            </AutoLogon>

            <!-- KEPT DELIBERATELY, AND NO LONGER LOAD-BEARING (#377).

                 On an UNHARDENED image AutoLogon works and these still run, so
                 removing them would drop a working path before the replacement
                 above is proven - the additive-only rule. On a CIS L1 image
                 they never run at all; see the specialize block for why.

                 Running both is harmless: the specialize path removes the stale
                 HTTPS listener and rebinds, and if these ever do fire afterwards
                 they simply mint another certificate and rebind again. Delete
                 them only once the specialize path has proven itself on both
                 hardened and unhardened media. -->
            <FirstLogonCommands>
              <SynchronousCommand wcm:action="add"
                                  xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>1</Order>
                <Description>Re-create the WinRM HTTPS listener on 5986</Description>
                <!-- NOT redundant with the build's identical step. sysprep
                     /generalize strips the listener's certificate, which was
                     issued to the PRE-sysprep computer name, so the listener the
                     image was built with does not survive into the clone. This
                     mints a fresh one against the specialize-pass ComputerName.
                     5986 with a self-signed cert is the contract the windemo
                     inventory group encodes: ansible_port 5986 with
                     ansible_winrm_server_cert_validation ignore. -->
                <CommandLine>powershell -ExecutionPolicy Bypass -NoProfile -Command "&amp; { Enable-PSRemoting -Force -SkipNetworkProfileCheck; $c = New-SelfSignedCertificate -DnsName $env:COMPUTERNAME -CertStoreLocation Cert:\LocalMachine\My; New-Item -Path WSMan:\localhost\Listener -Transport HTTPS -Address * -CertificateThumbPrint $c.Thumbprint -Force; Set-Item -Path WSMan:\localhost\Service\Auth\Basic -Value $true; New-NetFirewallRule -DisplayName 'WinRM HTTPS' -Direction Inbound -LocalPort 5986 -Protocol TCP -Action Allow }"</CommandLine>
              </SynchronousCommand>
              <SynchronousCommand wcm:action="add"
                                  xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
                <Order>2</Order>
                <Description>Allow non-built-in Administrators to authenticate over WinRM</Description>
                <!-- Without this, UAC remote access restrictions cause NTLM
                     auth to fail with "credentials were rejected" for any
                     local admin account other than the built-in Administrator
                     (RID 500). demoadmin is such an account. -->
                <CommandLine>reg add HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System /v LocalAccountTokenFilterPolicy /t REG_DWORD /d 1 /f</CommandLine>
              </SynchronousCommand>
            </FirstLogonCommands>
          </component>
        </settings>
      </unattend>
    EOT
  }
}

resource "kubernetes_manifest" "windows_vm" {
  count = local.create_windows ? var.vm_count : 0

  # KubeVirt's mutating webhook fills in defaults the manifest never sent —
  # domain.machine, domain.firmware, domain.resources, template metadata, and
  # DataVolume template defaults. Without declaring those subtrees server-managed,
  # the provider compares what it sent against what came back and fails with
  # "Provider produced inconsistent result after apply", even though the object
  # was created correctly. Note this list REPLACES the default
  # ["metadata.annotations", "metadata.labels"], so both are repeated here.
  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
    "spec.template.spec.domain",
    "spec.template.metadata",
    "spec.dataVolumeTemplates",
    "spec.runStrategy",
  ]

  manifest = {
    apiVersion = "kubevirt.io/v1"
    kind       = "VirtualMachine"
    metadata = {
      name      = local.vm_names[count.index]
      namespace = var.namespace
      labels    = merge(local.common_labels, { "sales-demos/os" = "windows" })
    }
    spec = {
      # runStrategy, NOT the deprecated `running` (#632). The two are mutually
      # exclusive, and KubeVirt's lifecycle API -- the OpenShift MCP server's
      # vm_lifecycle, the console's Stop/Start -- patches runStrategy, so a VM
      # declared with `running` could not be stopped or started by anything but
      # virtctl. Existing VMs are migrated before apply by
      # playbooks/tasks/terraform_ocpvirt.yml. spec.runStrategy stays in
      # computed_fields so a VM stopped on purpose is not a Terraform diff.
      runStrategy = "Always"

      instancetype = {
        kind = "VirtualMachineClusterInstancetype"
        name = local.instancetype
      }
      preference = {
        kind = "VirtualMachineClusterPreference"
        name = "windows.2k22"
      }

      dataVolumeTemplates = [{
        metadata = {
          name = "${local.vm_names[count.index]}-root"
        }
        spec = {
          sourceRef = {
            kind      = "DataSource"
            name      = var.windows_datasource_name
            namespace = var.datasource_namespace
          }
          storage = {
            resources = {
              requests = {
                storage = "${local.windows_disk_g}Gi"
              }
            }
          }
        }
      }]

      template = {
        metadata = {
          # This subtree is x-kubernetes-preserve-unknown-fields, so the provider
          # has no schema for it and infers the type from the manifest written
          # here. That makes the KEY SET load-bearing: it must match what the
          # server returns exactly. KubeVirt's webhook stamps
          # kubevirt.io/pci-topology-version and a null creationTimestamp onto
          # every template, so both are declared below even though neither is
          # ours to set. Omit them and plan fails reading the refreshed object
          # back (`can't use tftypes.Object[...] as tftypes.Object[...]`); omit
          # them at apply and it is "Provider produced inconsistent result after
          # apply: incorrect object attributes".
          #
          # computed_fields (spec.template.metadata, above) covers the VALUES, so
          # the "v3" below is only a placeholder the server overwrites — a bump
          # to v4 costs nothing. A NEW annotation key would need adding here.
          creationTimestamp = null
          annotations = {
            "kubevirt.io/pci-topology-version" = "v3"
          }
          labels = merge(local.common_labels, {
            "sales-demos/vm" = local.vm_names[count.index]
            "sales-demos/os" = "windows"
          })
        }
        spec = merge({
          # CPU and memory still come from the instance type and MUST NOT appear
          # here — setting either conflicts with it and the webhook rejects the
          # VM. `devices` is no longer empty, and that is not a relaxation of
          # that rule: disks are not sizing.
          #
          # The disks are declared explicitly ONLY because of the sysprep volume.
          # KubeVirt auto-attaches a disk for any volume that lacks one — measured
          # on this VM, terraform sent `devices: {}` and the server produced
          # `disks: [{name: rootdisk, disk: {bus: sata}}]` from the windows.2k22
          # preference. But auto-attach produces a `disk`, and Windows OOBE reads
          # its answer file from removable media, so the sysprep volume has to be
          # a `cdrom` and therefore has to be spelled out. Once the list is
          # explicit it must be complete, so rootdisk is repeated at the sata bus
          # the preference already chose. bootOrder pins the boot to the hard
          # disk rather than relying on the non-bootable CD being skipped.
          domain = {
            devices = merge({
              disks = [
                {
                  name      = "rootdisk"
                  bootOrder = 1
                  disk = {
                    bus = "sata"
                  }
                },
                {
                  name = "sysprep"
                  cdrom = {
                    bus = "sata"
                  }
                },
              ]
              }, [
              # Second NIC on the secondary network (#990); see the Linux VM.
              for _ in [1] : { interfaces = local.secondary_interfaces[count.index] } if local.create_secondary
            ]...)
          }
          volumes = [
            {
              name = "rootdisk"
              dataVolume = {
                name = "${local.vm_names[count.index]}-root"
              }
            },
            {
              name = "sysprep"
              sysprep = {
                secret = {
                  name = kubernetes_secret.windows_sysprep[count.index].metadata[0].name
                }
              }
            },
          ]
          }, [
          for _ in [1] : { networks = local.secondary_networks } if local.create_secondary
        ]...)
      }
    }
  }

  depends_on = [
    terraform_data.memory_budget,
    terraform_data.secondary_network,
  ]
}

# ---------------------------------------------------------------------------
# Services — the stable address the inventory outputs publish.
#
# Selector matches the VMI pod labels stamped onto spec.template.metadata above.
# Typed resources rather than kubernetes_manifest: no CRD involved, and it keeps
# the plan readable.
# ---------------------------------------------------------------------------

resource "kubernetes_service" "linux" {
  count = local.create_linux ? var.vm_count : 0

  metadata {
    name      = local.vm_names[count.index]
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    selector = {
      "sales-demos/vm" = local.vm_names[count.index]
    }
    cluster_ip = "None" # Headless: DNS resolves straight to the VM's pod IP.

    port {
      name        = "ssh"
      port        = 22
      target_port = 22
    }
  }
}

resource "kubernetes_service" "windows" {
  count = local.create_windows ? var.vm_count : 0

  metadata {
    name      = local.vm_names[count.index]
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    selector = {
      "sales-demos/vm" = local.vm_names[count.index]
    }
    cluster_ip = "None"

    port {
      name        = "rdp"
      port        = 3389
      target_port = 3389
    }
    # WinRM over HTTPS. 5986, not 5985: the AAP `windemo` group registered by
    # playbooks/provision_vm.yml sets ansible_port 5986 with
    # ansible_winrm_server_cert_validation ignore, and this Service used to
    # publish 5985 — a mismatch that went unnoticed because no Windows guest
    # had ever booted. The golden image (ericcames/image.builder.pipeline#24) configures 5986.
    port {
      name        = "winrm"
      port        = 5986
      target_port = 5986
    }
  }
}

# ---------------------------------------------------------------------------
# IdM LDAP Service (#990) — how AAP reaches the IdM server.
#
# AAP's pods are on the pod network, not the secondary network IdM serves DNS
# and Kerberos on, so the gateway's LDAP authenticator (IdM Phase 4) needs an
# address it can reach. A ClusterIP Service on the IdM VM's pod NIC is that
# address; the #986 spike proved the gateway pod completes TLS 1.3 to it on 636.
#
# A FIXED NAME, `idm-ldap`, not one derived from the VM name, because Phase 4
# has to put this name in IdM's LDAP certificate as a SAN. IdM's own certificate
# names the server's FQDN, and hostname verification must stay on.
#
# One IdM server per environment, so it selects the first VM; replicas are not
# in scope.
# ---------------------------------------------------------------------------

resource "kubernetes_service" "idm_ldap" {
  count = local.create_linux && var.vm_role == "idm" ? 1 : 0

  metadata {
    name      = "idm-ldap"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    type = "ClusterIP"
    selector = {
      "sales-demos/vm" = local.vm_names[0]
    }

    port {
      name        = "ldap"
      port        = 389
      target_port = 389
    }
    port {
      name        = "ldaps"
      port        = 636
      target_port = 636
    }
  }
}

# ---------------------------------------------------------------------------
# AD LDAP Service (#1045) — how AAP reaches the domain controller. The same
# reasons as idm-ldap above, and the same fixed name in the certificate
# (playbooks/ad_link_aap.yml). 636 only: AAP never signs in unencrypted.
# ---------------------------------------------------------------------------

resource "kubernetes_service" "ad_ldap" {
  count = local.create_windows && var.vm_role == "ad" ? 1 : 0

  metadata {
    name      = "ad-ldap"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    type = "ClusterIP"
    selector = {
      "sales-demos/vm" = local.vm_names[0]
    }

    port {
      name        = "ldaps"
      port        = 636
      target_port = 636
    }
  }
}

# ---------------------------------------------------------------------------
# Web Service and Route — HTTP access to the Linux VM.
#
# The headless Service above cannot back a Route (no ClusterIP to proxy to).
# This adds a SEPARATE ClusterIP Service on port 80 as the Route target.
# Both Services coexist: the headless one stays for in-cluster DNS and AAP
# inventory, the web one exists only to give the Route something to target.
#
# The URL is live the moment apply finishes and returns 503 until httpd is
# installed by the AAP demo content (#5). That is expected, not a bug.
# ---------------------------------------------------------------------------

resource "kubernetes_service" "linux_web" {
  count = local.create_linux ? var.vm_count : 0

  metadata {
    name      = local.web_svc_names[count.index]
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    selector = {
      "sales-demos/vm" = local.vm_names[count.index]
    }

    port {
      name        = "http"
      port        = 80
      target_port = 80
    }

    # httpd's own TLS, with a certificate from IdM (#1018). Absent unless
    # web_tls_ca is set, so an ordinary build's Service is unchanged.
    dynamic "port" {
      for_each = local.create_linux_web_tls_route ? [1] : []
      content {
        name        = "https"
        port        = 443
        target_port = 443
      }
    }
  }
}

resource "kubernetes_manifest" "linux_web_route" {
  count = local.create_linux_web_route ? var.vm_count : 0

  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
  ]

  manifest = {
    apiVersion = "route.openshift.io/v1"
    kind       = "Route"
    metadata = {
      name      = local.web_svc_names[count.index]
      namespace = var.namespace
      labels    = local.common_labels
    }
    spec = {
      host = local.web_route_hosts[count.index]
      to = {
        kind   = "Service"
        name   = local.web_svc_names[count.index]
        weight = 100
      }
      port = {
        targetPort = "http"
      }
      # TLS AT THE EDGE, WHICH IS NOT OPTIONAL POLISH (#45). Without a tls
      # block the Route is HTTP-only, and every browser meets it badly:
      # Chrome auto-upgrades to HTTPS, finds no matching TLS route, and shows
      # "Application is not available" — the demo looks broken. Forcing http://
      # works but paints "Not secure" in the address bar for the whole demo.
      #
      # `edge` terminates at the router using the cluster's *.apps wildcard
      # certificate, which on RHDP is issued by Google Trust Services and
      # publicly trusted (confirmed in #35) — so this needs no certificate
      # management and produces a real padlock.
      #
      # `Redirect` keeps a bare http:// link working by sending it to https,
      # rather than serving content over plaintext.
      tls = {
        termination                   = "edge"
        insecureEdgeTerminationPolicy = "Redirect"
      }
      wildcardPolicy = "None"
    }
  }

  depends_on = [
    kubernetes_service.linux_web,
  ]
}

# ---------------------------------------------------------------------------
# The second web Route: reencrypt to httpd's IdM-issued certificate (#1018).
#
# The first Route above terminates at the router and talks plain HTTP to the
# guest. This one connects to httpd on 443 over TLS and refuses (503) unless
# httpd's certificate chains to web_tls_ca, the IdM CA. The browser still sees
# the router's public certificate either way; what this URL proves is the leg
# behind it. It answers 503 until Linux Day 1 - 6 Join IdM has had IdM issue
# the certificate, which is why the Day 1 checks keep using the first Route.
# ---------------------------------------------------------------------------

resource "kubernetes_manifest" "linux_web_tls_route" {
  count = local.create_linux_web_tls_route ? var.vm_count : 0

  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
  ]

  manifest = {
    apiVersion = "route.openshift.io/v1"
    kind       = "Route"
    metadata = {
      name      = "${local.web_svc_names[count.index]}-tls"
      namespace = var.namespace
      labels    = local.common_labels
    }
    spec = {
      host = local.web_tls_route_hosts[count.index]
      to = {
        kind   = "Service"
        name   = local.web_svc_names[count.index]
        weight = 100
      }
      port = {
        targetPort = "https"
      }
      tls = {
        termination                   = "reencrypt"
        destinationCACertificate      = var.web_tls_ca
        insecureEdgeTerminationPolicy = "Redirect"
      }
      wildcardPolicy = "None"
    }
  }

  depends_on = [
    kubernetes_service.linux_web,
  ]
}

# ---------------------------------------------------------------------------
# Cockpit (RHEL web console) — browser terminal for customers (#63).
#
# Same pattern as the web Service and Route above, on port 9090 instead of 80.
# Cockpit is already installed, socket-activated, and firewall-opened by
# playbooks/roles/linux_configure — this adds the external path.
#
# cockpit.conf is written at first boot by cloud-init (write_files above) with
# AllowUnencrypted=true (because the Route terminates TLS, not Cockpit) and the
# Route hostname as an allowed Origin (Cockpit validates websocket Origins).
# ---------------------------------------------------------------------------

resource "kubernetes_service" "linux_cockpit" {
  count = local.create_linux ? var.vm_count : 0

  metadata {
    name      = local.cockpit_svc_names[count.index]
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    selector = {
      "sales-demos/vm" = local.vm_names[count.index]
    }

    port {
      name        = "cockpit"
      port        = 9090
      target_port = 9090
    }
  }
}

resource "kubernetes_manifest" "linux_cockpit_route" {
  count = local.create_linux_web_route ? var.vm_count : 0

  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
  ]

  manifest = {
    apiVersion = "route.openshift.io/v1"
    kind       = "Route"
    metadata = {
      name      = local.cockpit_svc_names[count.index]
      namespace = var.namespace
      labels    = local.common_labels
    }
    spec = {
      host = local.cockpit_route_hosts[count.index]
      to = {
        kind   = "Service"
        name   = local.cockpit_svc_names[count.index]
        weight = 100
      }
      port = {
        targetPort = "cockpit"
      }
      tls = {
        termination                   = "edge"
        insecureEdgeTerminationPolicy = "Redirect"
      }
      wildcardPolicy = "None"
    }
  }

  depends_on = [
    kubernetes_service.linux_cockpit,
  ]
}

# ---------------------------------------------------------------------------
# Windows web Service and Route (#340) — the Windows half of the demo payoff.
#
# WHY THIS EXISTS. The Linux demo's whole point is the Route going 503 -> 200:
# provision, and the URL is already there and correctly broken; configure, and
# it serves a page. Windows had no counterpart. `create_web_route` was gated on
# `create_linux`, so `os_type=windows` produced no Service, no Route and a null
# `web_url` — IIS could be installed and would serve nobody outside the cluster.
#
# THE SELECTOR WORKS THE SAME WAY IT DOES FOR LINUX. The VM template stamps
# `sales-demos/vm = <vm name>` on the virt-launcher pod, which is what both web
# Services select on. The headless `kubernetes_service.windows` above already
# proves arbitrary ports reach the guest through that pod — WinRM on 5986 is how
# AAP logs in (#257) — so :80 needs nothing special.
#
# PORT 80 IS IIS'S DEFAULT WEB SITE, so playbooks/roles/windows_configure only
# has to install the Web-Server feature and drop a page in
# C:\inetpub\wwwroot. No binding to manage.
# ---------------------------------------------------------------------------

resource "kubernetes_service" "windows_web" {
  count = local.create_windows ? var.vm_count : 0

  metadata {
    name      = local.web_svc_names[count.index]
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    selector = {
      "sales-demos/vm" = local.vm_names[count.index]
    }

    port {
      name        = "http"
      port        = 80
      target_port = 80
    }
  }
}

resource "kubernetes_manifest" "windows_web_route" {
  count = local.create_windows_web_route ? var.vm_count : 0

  computed_fields = [
    "metadata.annotations",
    "metadata.labels",
  ]

  manifest = {
    apiVersion = "route.openshift.io/v1"
    kind       = "Route"
    metadata = {
      name      = local.web_svc_names[count.index]
      namespace = var.namespace
      labels    = local.common_labels
    }
    spec = {
      host = local.web_route_hosts[count.index]
      to = {
        kind   = "Service"
        name   = local.web_svc_names[count.index]
        weight = 100
      }
      port = {
        targetPort = "http"
      }
      # EDGE TLS, for the same reasons as the Linux Route above (#45): without a
      # tls block Chrome auto-upgrades to HTTPS, finds no matching TLS route and
      # shows "Application is not available", so the demo looks broken. The
      # RHDP *.apps wildcard is publicly trusted, so this needs no certificate
      # management and produces a real padlock.
      tls = {
        termination                   = "edge"
        insecureEdgeTerminationPolicy = "Redirect"
      }
      wildcardPolicy = "None"
    }
  }

  depends_on = [
    kubernetes_service.windows_web,
  ]
}
