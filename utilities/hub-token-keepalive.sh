#!/usr/bin/env bash
# ===========================================================================
# hub-token-keepalive.sh — use the Red Hat offline token so it does not die.
# Issues #915, #1059, #1063.
#
#   bash utilities/hub-token-keepalive.sh
#
# Run daily by the systemd user timer (Linux) or launchd agent (macOS) that
# utilities/install-hub-token-keepalive.sh installs. Safe to run by hand.
#
# A Red Hat offline token expires after 30 days WITHOUT USE, and the exchange
# check-hub-token.sh makes -- grant_type refresh_token, client_id
# cloud-services -- is a use. So the keepalive is that check on a schedule.
# It stores no token: ~/.ansible.cfg is read at run time, so a rotated token
# is picked up with nothing to update. The keepalive this replaced embedded its
# own copy, which drifted from ~/.ansible.cfg and kept the wrong token alive.
#
# Exit codes follow check-hub-token.sh:
#   0 live          log only
#   1 rejected      log AND desktop notification -- a dead token needs a
#                   browser login, so the point is to find out the same day
#   2 unreachable   retry for about 10 minutes, then log. Notify only when the
#                   last success is HUB_TOKEN_STALE_DAYS (10) or more days old
#
# WHY IT RETRIES (#1059). The timer fires a missed run as the laptop wakes,
# when the network may not be up. Without a retry the next attempt is a day
# later, at another wake: one laptop went 21 days that way with no success and
# no notification. HUB_TOKEN_RETRY_DELAYS is the list of waits in seconds;
# set it to "" for a single attempt.
#
# IT ALSO KEEPS AN OPTIONAL CUSTOMER PORTAL TOKEN ALIVE (#1063): the vault key
# rhsm_offline_token, through check-rhsm-token.sh. Exit 3 (not set) is skipped
# in silence. Exit 4 (vault unreadable) is logged; it alerts only once a token
# that used to work has gone stale. The exit code here is the worse of the two.
#
# Logs to ~/ansible-logs/hub-token-keepalive.log and
# rhsm-token-keepalive.log. Only the token's length is
# ever printed. HUB_TOKEN_CFG passes through to check-hub-token.sh.
#
# Portable to macOS's bash 3.2: no readlink -f, no GNU date flags.
# ===========================================================================
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
log_dir="${ANSIBLE_LOG_DIR:-$HOME/ansible-logs}"
hub_log="$log_dir/hub-token-keepalive.log"
rhsm_log="$log_dir/rhsm-token-keepalive.log"
new_url="https://console.redhat.com/ansible/automation-hub/token"

mkdir -p "$log_dir"

# run_check <check script> <log file>; returns the check's exit code.
run_check() {
  local out rc stamp
  out="$(bash "$here/$1" 2>&1)"
  rc=$?
  [[ $rc -eq 3 ]] && return 3
  stamp="$(date '+%Y-%m-%dT%H:%M:%S%z')"
  printf '%s\n' "$out" | while IFS= read -r line; do
    printf '%s rc=%s %s\n' "$stamp" "$rc" "$line"
  done >>"$2"
  printf '%s\n' "$out"
  return "$rc"
}

run_check check-hub-token.sh "$hub_log"; hub_rc=$?
run_check check-rhsm-token.sh "$rhsm_log"; rhsm_rc=$?
for delay in ${HUB_TOKEN_RETRY_DELAYS-30 60 120 180 210}; do
  [[ $hub_rc -eq 2 || $rhsm_rc -eq 2 ]] || break
  echo "   retrying in ${delay}s"
  sleep "$delay"
  if [[ $hub_rc -eq 2 ]]; then run_check check-hub-token.sh "$hub_log"; hub_rc=$?; fi
  if [[ $rhsm_rc -eq 2 ]]; then run_check check-rhsm-token.sh "$rhsm_log"; rhsm_rc=$?; fi
done

# Whole days since the last rc=0 line, or since the log began if there is none.
# python3 rather than date: BSD and GNU date parse differently.
days_since_success() {
  python3 - "$1" <<'PY'
import datetime
import sys

first = last_ok = None
with open(sys.argv[1], encoding="utf-8", errors="replace") as fh:
    for line in fh:
        fields = line.split(" ", 2)
        if len(fields) < 2:
            continue
        try:
            stamp = datetime.datetime.strptime(fields[0], "%Y-%m-%dT%H:%M:%S%z")
        except ValueError:
            continue
        first = first or stamp
        if fields[1] == "rc=0":
            last_ok = stamp
since = last_ok or first
print((datetime.datetime.now(datetime.timezone.utc) - since).days if since else 0)
PY
}

notify() {
  local title="$1" body="$2"
  case "$(uname -s)" in
    Darwin)
      # AppleScript string literals: escape backslashes and double quotes.
      body="${body//\\/\\\\}"; body="${body//\"/\\\"}"
      title="${title//\\/\\\\}"; title="${title//\"/\\\"}"
      osascript -e "display notification \"$body\" with title \"$title\" sound name \"Basso\"" \
        >/dev/null 2>&1 || true
      ;;
    *)
      if command -v notify-send >/dev/null 2>&1; then
        notify-send -u critical -a "sales.demos" "$title" "$body" >/dev/null 2>&1 || true
      fi
      ;;
  esac
}

# alert_if_stale <token name> <log file>
alert_if_stale() {
  local days
  days="$(days_since_success "$2")"
  if [[ "${days:-0}" -ge "${HUB_TOKEN_STALE_DAYS:-10}" ]]; then
    notify "$1 token not refreshed for $days days" \
      "It expires after 30 days unused. Connect to a network, then run: bash $here/hub-token-keepalive.sh  Log: $2"
  fi
}

case $hub_rc in
  1) notify "Automation Hub token is dead" \
       "Red Hat SSO rejected the offline token in ~/.ansible.cfg. Load a new one at $new_url and replace it in [rh_certified] and [rh_validated]. Log: $hub_log" ;;
  2) alert_if_stale "Automation Hub" "$hub_log" ;;
esac

case $rhsm_rc in
  1) notify "Customer Portal token is dead" \
       "Red Hat SSO rejected rhsm_offline_token. Generate a new one at https://access.redhat.com/management/api and update the vault. Log: $rhsm_log" ;;
  2) alert_if_stale "Customer Portal" "$rhsm_log" ;;
  4) if grep -q ' rc=0 ' "$rhsm_log" 2>/dev/null; then alert_if_stale "Customer Portal" "$rhsm_log"; fi ;;
esac

[[ $hub_rc -eq 1 || $rhsm_rc -eq 1 ]] && exit 1
[[ $hub_rc -eq 2 || $rhsm_rc -eq 2 ]] && exit 2
exit 0
