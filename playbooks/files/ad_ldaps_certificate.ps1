# ad_ldaps_certificate.ps1 -- keep an IdM-issued LDAPS certificate on the
# domain controller (#1045). Run by playbooks/ad_link_aap.yml, twice when a
# certificate is needed: the first run returns a signing request, the second
# gets the signed certificate. The private key never leaves this server.
#
# THE NTDS STORE, NOT ONLY THE COMPUTER'S. Windows picks an LDAPS certificate
# from the computer's store by its own rules, and sysprep's self-signed WinRM
# certificate is in there too. AD prefers its own service store, so ours goes
# there and is the only one in it. A service store has no cmdlet; its registry
# key is the same format as the computer store's, so the entry is copied.
param([string]$CaPem, [string]$Fqdn, [string]$Alias, [string]$Certificate = '')

$ErrorActionPreference = 'Stop'
$Ansible.Changed = $false
$x509 = 'System.Security.Cryptography.X509Certificates'
$mine = 'HKLM:\SOFTWARE\Microsoft\SystemCertificates\MY\Certificates'
$ntds = 'HKLM:\SOFTWARE\Microsoft\Cryptography\Services\NTDS\SystemCertificates\My\Certificates'

$work = Join-Path $env:TEMP ('ldaps-' + [guid]::NewGuid())
[void](New-Item -ItemType Directory -Path $work)
try {
    # AD refuses a certificate whose issuer it does not trust. A rebuilt IdM
    # has a new CA under the same name, so the old one goes.
    $ca = New-Object "$x509.X509Certificate2" (, [Text.Encoding]::ASCII.GetBytes($CaPem))
    $root = New-Object "$x509.X509Store" 'Root', 'LocalMachine'
    $root.Open('ReadWrite')
    foreach ($old in @($root.Certificates | Where-Object { $_.Subject -eq $ca.Subject -and $_.Thumbprint -ne $ca.Thumbprint })) {
        $root.Remove($old)
        $Ansible.Changed = $true
    }
    if (-not @($root.Certificates | Where-Object { $_.Thumbprint -eq $ca.Thumbprint }).Count) {
        $root.Add($ca)
        $Ansible.Changed = $true
    }
    $root.Close()

    if ($Certificate) {
        Set-Content -Path "$work\signed.cer" -Value $Certificate -Encoding Ascii
        $out = certreq.exe -accept -machine -q "$work\signed.cer" 2>&1
        if ($LASTEXITCODE -ne 0) { throw "certreq -accept failed: $out" }
        $Ansible.Changed = $true
    }

    # Every certificate this script has installed, and the newest usable one.
    $ours = @(Get-ChildItem Cert:\LocalMachine\My | Where-Object {
            $names = @($_.DnsNameList | ForEach-Object { $_.Unicode })
            $names -contains $Fqdn -and $names -contains $Alias
        })
    $good = $ours | Where-Object {
        $chain = New-Object "$x509.X509Chain"
        $chain.ChainPolicy.RevocationMode = 'NoCheck'
        $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(30) -and $chain.Build($_) -and
        $chain.ChainElements[$chain.ChainElements.Count - 1].Certificate.Thumbprint -eq $ca.Thumbprint
    } | Sort-Object NotAfter -Descending | Select-Object -First 1

    if (-not $good) {
        if ($Certificate) { throw 'The certificate IdM signed is installed but is not usable: check its names, key and issuer.' }
        # Requests an interrupted run left behind.
        Get-ChildItem Cert:\LocalMachine\REQUEST | Where-Object { $_.Subject -eq "CN=$Fqdn" } | Remove-Item
        @"
[Version]
Signature = "`$Windows NT`$"
[NewRequest]
Subject = "CN=$Fqdn"
KeyLength = 2048
KeySpec = 1
KeyUsage = 0xa0
HashAlgorithm = sha256
MachineKeySet = TRUE
Exportable = FALSE
ProviderName = "Microsoft RSA SChannel Cryptographic Provider"
ProviderType = 12
RequestType = PKCS10
[EnhancedKeyUsageExtension]
OID = 1.3.6.1.5.5.7.3.1
[Extensions]
2.5.29.17 = "{text}"
_continue_ = "dns=$Fqdn&"
_continue_ = "dns=$Alias&"
"@ | Set-Content -Path "$work\request.inf" -Encoding Ascii
        $out = certreq.exe -new -machine -q "$work\request.inf" "$work\request.csr" 2>&1
        if ($LASTEXITCODE -ne 0) { throw "certreq -new failed: $out" }
        $Ansible.Changed = $true
        # certreq writes the older "NEW CERTIFICATE REQUEST" header.
        $csr = (Get-Content "$work\request.csr" -Raw) -replace 'NEW CERTIFICATE REQUEST', 'CERTIFICATE REQUEST'
        $Ansible.Result = @{ csr = $csr; thumbprint = ''; serial = ''; expires = '' }
        return
    }

    $reload = $false
    if (-not (Test-Path $ntds)) { [void](New-Item -Path $ntds -Force) }
    if (-not (Test-Path "$ntds\$($good.Thumbprint)")) {
        Copy-Item -Path "$mine\$($good.Thumbprint)" -Destination $ntds -Recurse
        $reload = $true
    }
    foreach ($key in @(Get-ChildItem $ntds | Where-Object { $_.PSChildName -ne $good.Thumbprint })) {
        Remove-Item -Path $key.PSPath -Recurse
        $reload = $true
    }
    foreach ($old in @($ours | Where-Object { $_.Thumbprint -ne $good.Thumbprint })) {
        Remove-Item -Path $old.PSPath
        $Ansible.Changed = $true
    }

    # Microsoft's way to make AD pick up a certificate without a restart.
    if ($reload) {
        "dn:`r`nchangetype: modify`r`nadd: renewServerCertificate`r`nrenewServerCertificate: 1`r`n-`r`n" |
            Set-Content -Path "$work\renew.ldf" -Encoding Ascii
        $out = ldifde.exe -i -f "$work\renew.ldf" -j $work 2>&1
        if ($LASTEXITCODE -ne 0) { throw "ldifde failed: $out" }
        $Ansible.Changed = $true
    }

    $Ansible.Result = @{
        csr        = ''
        thumbprint = $good.Thumbprint
        serial     = $good.SerialNumber
        expires    = $good.NotAfter.ToString('yyyy-MM-dd')
    }
} finally {
    Remove-Item -Path $work -Recurse -Force
}
