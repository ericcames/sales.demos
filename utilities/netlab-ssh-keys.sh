#!/usr/bin/env bash
# ===========================================================================
# netlab-ssh-keys.sh — save the network lab's current SSH keys on this laptop.
#
#   ./utilities/netlab-ssh-keys.sh <lab_fqdn>    refresh them now
#   ./utilities/netlab-ssh-keys.sh --install     do it by itself at each login
#   ./utilities/netlab-ssh-keys.sh --uninstall   stop doing that
#
# The lab's devices start from scratch each time the lab starts, and make new
# SSH keys. ssh then refuses with REMOTE HOST IDENTIFICATION HAS CHANGED.
#
# THE KEY CHECK STAYS ON. The new keys are read on the lab server itself, over
# SSH. Its own key does not change on a restart, so it vouches for the devices.
#
# --install adds an entry to ~/.ssh/config. It runs this script before each ssh
# to the lab. Keys that still match are left alone.
#
# Works on Fedora and macOS: no GNU-only options, and bash 3.2 is enough.
#
#   SALES_DEMOS_SSH_KEY   the private key the lab server accepts.
#                         Default ~/.ssh/sales_demos_rsa
# ===========================================================================
set -u

PORTS="2322 2323 2424 2325"
KEY="${SALES_DEMOS_SSH_KEY:-$HOME/.ssh/sales_demos_rsa}"
KNOWN="${NETLAB_KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
CONFIG="${NETLAB_SSH_CONFIG:-$HOME/.ssh/config}"
BEGIN="# BEGIN sales.demos network lab"
END="# END sales.demos network lab"

say() { echo "netlab-ssh-keys: $*" >&2; }
usage() { sed -n '4,6p' "$0" | sed 's/^# *//' >&2; exit 2; }

check_name() {
  case "$1" in
    *[!A-Za-z0-9.-]* | -*) say "'$1' is not a host name"; exit 2 ;;
    netlab-*.cloudapp.azure.com) ;;
    *) say "'$1' is not a network lab address (netlab-....cloudapp.azure.com)"; exit 2 ;;
  esac
}

# "type key" for what is saved, and for what the device answers with.
saved() { ssh-keygen -F "[$1]:$2" -f "$KNOWN" 2>/dev/null | awk '!/^#/ {print $2, $3}'; }
live() { ssh-keyscan -T 5 -p "$2" "$1" 2>/dev/null </dev/null | awk '!/^#/ {print $2, $3}'; }

# True when something is saved and the device still has every saved key.
still_good() {
  local have now line
  have="$(saved "$1" "$2")"
  [ -n "$have" ] || return 1
  now="$(live "$1" "$2")"
  # No answer: the device is off or still starting. Nothing to compare.
  [ -n "$now" ] || return 0
  while IFS= read -r line; do
    printf '%s\n' "$now" | grep -qxF -- "$line" || return 1
  done <<EOF
$have
EOF
}

refresh() {
  local host="$1" keys port new done_ports="" missing=""
  if [ ! -r "$KEY" ]; then
    say "no SSH key at $KEY. Set SALES_DEMOS_SSH_KEY."
    return 1
  fi
  # -F /dev/null: without it the --install entry would run this script again.
  # -n: when ssh runs this script, stdin belongs to that ssh.
  # shellcheck disable=SC2016
  if ! keys="$(ssh -n -F /dev/null -i "$KEY" -o IdentitiesOnly=yes -o BatchMode=yes \
      -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new \
      -o UserKnownHostsFile="$KNOWN" -o LogLevel=ERROR "cloud-user@$host" \
      "for p in $PORTS; do ssh-keyscan -T 5 -p \$p 127.0.0.1 2>/dev/null & done; wait")"; then
    say "could not ask the lab server. Is the lab running, and is your address allowed in?"
    return 1
  fi
  for port in $PORTS; do
    new="$(printf '%s\n' "$keys" | awk -v f="[127.0.0.1]:$port" -v t="[$host]:$port" \
      '$1 == f && NF == 3 {print t, $2, $3}')"
    if [ -z "$new" ]; then missing="$missing $port"; continue; fi
    ssh-keygen -R "[$host]:$port" -f "$KNOWN" >/dev/null 2>&1
    printf '%s\n' "$new" >>"$KNOWN"
    done_ports="$done_ports $port"
  done
  [ -z "$done_ports" ] || say "saved the current keys for port$done_ports"
  [ -z "$missing" ] || say "no answer yet from port$missing. The device may still be starting."
  [ -n "$done_ports" ]
}

remove_entry() {
  [ -f "$CONFIG" ] || return 0
  local tmp
  tmp="$(mktemp)" || return 1
  awk -v b="$BEGIN" -v e="$END" '$0 == b {skip = 1} !skip {print} $0 == e {skip = 0}' "$CONFIG" >"$tmp" &&
    cat "$tmp" >"$CONFIG"
  rm -f "$tmp"
}

case "${1:-}" in
  --install)
    here="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
    case "$here" in *[\'\"%]*) say "cannot install from a path with quotes or % in it"; exit 1 ;; esac
    # In a git worktree .git is a file, and worktrees here are removed after a merge.
    if [ -f "$(dirname "$here")/../.git" ] && [ "${NETLAB_ALLOW_WORKTREE:-}" != 1 ]; then
      say "install from the main checkout, not a git worktree"; exit 1
    fi
    mkdir -p "$(dirname "$CONFIG")" && chmod 700 "$(dirname "$CONFIG")"
    [ -f "$CONFIG" ] || (umask 077 && : >"$CONFIG")
    remove_entry
    # The test keeps ssh working, without a message, if this checkout is moved.
    cat >>"$CONFIG" <<EOF
$BEGIN
Match host "netlab-*.cloudapp.azure.com" exec "test ! -x '$here' || '$here' --login %h %p"
$END
EOF
    say "added to $CONFIG. ssh to the lab now refreshes its keys when they change."
    ;;
  --uninstall)
    remove_entry && say "removed from $CONFIG"
    ;;
  --login)
    # Called by ssh. Never stop the login: ssh still makes its own check.
    [ $# -eq 3 ] || exit 0
    case " $PORTS " in *" $3 "*) ;; *) exit 0 ;; esac
    check_name "$2"
    still_good "$2" "$3" || refresh "$2"
    exit 0
    ;;
  "" | -*) usage ;;
  *)
    check_name "$1"
    refresh "$1"
    ;;
esac
