#!/usr/bin/env bash
# ===========================================================================
# check-rhsm-token.sh — is the Customer Portal offline token in the vault LIVE?
#
#   bash utilities/check-rhsm-token.sh
#
# OPTIONAL. Reads the top-level vault key rhsm_offline_token, a token from
# https://access.redhat.com/management/api (SSO client rhsm-api). Like the
# Automation Hub token it lapses after 30 days unused, and this check is a use,
# so utilities/hub-token-keepalive.sh runs it daily. Nothing else here reads it.
#
# The token is read from the vault on every run and never written anywhere.
# Only its length is printed.
#
# Exit 0 live, 1 rejected, 2 Red Hat SSO unreachable or unable to answer,
#      3 not configured, 4 the vault could not be read.
#
# RHSM_TOKEN_SECRETS points at another secrets file; SALES_DEMOS_VAULT_PASS at
# another vault password. Portable to macOS's bash 3.2.
# ===========================================================================
set -uo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
secrets="${RHSM_TOKEN_SECRETS:-$repo/playbooks/group_vars/all/secrets.yml}"
vault_pass="${SALES_DEMOS_VAULT_PASS:-$HOME/secrets/.vault_pass_sales_demos}"
# launchd and systemd start with a short PATH; pip installs ansible here.
PATH="$PATH:$HOME/.local/bin"

[[ -f "$secrets" ]] || { echo "no secrets file at $secrets"; exit 3; }
if ! plain="$(ansible-vault view "$secrets" --vault-id "sales.demos@$vault_pass" 2>/dev/null </dev/null)"; then
  echo "❌ could not read $secrets to check the Customer Portal token"
  exit 4
fi

# The vault text goes in on fd 3, because stdin carries the program. A pipe, not
# a here-string: bash can write a here-string to a temporary file.
python3 - 3< <(printf '%s' "$plain") <<'PY'
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

SSO = "https://sso.redhat.com/auth/realms/redhat-external/protocol/openid-connect/token"
NEW = "https://access.redhat.com/management/api"

with os.fdopen(3, encoding="utf-8") as fh:
    match = re.search(r"""^rhsm_offline_token:[ \t]*["']?([^"'\s#]+)""", fh.read(), re.M)
token = match.group(1) if match else ""
if token in ("", "CHANGEME"):
    print("rhsm_offline_token is not set in the vault")
    sys.exit(3)

body = urllib.parse.urlencode(
    {"grant_type": "refresh_token", "client_id": "rhsm-api", "refresh_token": token}
).encode()
try:
    with urllib.request.urlopen(urllib.request.Request(SSO, data=body), timeout=30) as resp:
        print(f"✅ Customer Portal token is live ({len(token)} chars, Red Hat SSO HTTP {resp.status})")
except urllib.error.HTTPError as err:
    if err.code == 429 or err.code >= 500:
        print(f"❌ Red Hat SSO could not check the Customer Portal token: HTTP {err.code}")
        sys.exit(2)
    try:
        detail = json.load(err)
    except ValueError:
        detail = {}
    print(f"❌ Red Hat SSO rejected the Customer Portal token:"
          f" {detail.get('error', f'HTTP {err.code}')} — {detail.get('error_description', 'no description')}."
          f" Generate a new one at {NEW} and set rhsm_offline_token in the vault.")
    sys.exit(1)
except (urllib.error.URLError, OSError) as err:
    print(f"❌ could not reach Red Hat SSO to check the Customer Portal token: {err}")
    sys.exit(2)
PY
