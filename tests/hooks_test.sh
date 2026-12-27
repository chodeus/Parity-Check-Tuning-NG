#!/bin/bash
# Runs the shipped hooks script on a copy of its files whose /usr/local is a temporary folder.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
failed=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; failed=1; fi; }
text() { cat "$root/$1" 2>/dev/null || echo missing; }
hooks() { bash "$root/hooks.sh" "$1" 2>&1; }
who() { if grep -q parity.check.tuning.php "$root/sbin/mdcmd"; then echo plugin; else echo unraid; fi; }

server() {  # a fresh boot, with the plugin's files unpacked; $1 is where this Unraid keeps its history script
  root=$(mktemp -d)
  roots+=("$root")
  mkdir -p "$root/sbin" "$root/emhttp/plugins/dynamix/scripts" "$root/emhttp/plugins/dynamix/include"
  cp -R "$repo/source/usr/local/emhttp/plugins/parity.check.tuning" "$root/emhttp/plugins/"
  sed "s|/usr/local/|$root/|" "$repo/source/usr/local/emhttp/plugins/parity.check.tuning/parity.check.tuning.hooks.sh" > "$root/hooks.sh"
  history="emhttp/plugins/dynamix/$1"
  echo 'echo "$*" >/proc/mdcmd' > "$root/sbin/mdcmd"
  echo "Unraid's history script" > "$root/$history"
}
roots=()
trap 'rm -rf -- "${roots[@]}"' EXIT

for place in scripts/parity_history include/ParityHistory.php; do
  server "$place"
  hooks install >/dev/null
  check "$place: install puts the plugin's mdcmd in place" "$(who)" plugin
  check "$place: install puts the plugin's history script in place" \
    "$(text "$history")" "$(cat "$repo/source/usr/local/emhttp/plugins/parity.check.tuning/parity.check.history.php")"
  hooks install >/dev/null
  hooks install >/dev/null
  check "$place: removing after two updates succeeds" "$(hooks remove; echo $?)" 0
  check "$place: remove puts Unraid's mdcmd back" "$(text sbin/mdcmd)" 'echo "$*" >/proc/mdcmd'
  check "$place: remove puts Unraid's history script back" "$(text "$history")" "Unraid's history script"
done

server scripts/parity_history
cp "$repo/source/usr/local/emhttp/plugins/parity.check.tuning/parity.check.tuning.mdcmd" "$root/sbin/mdcmd"
cp "$root/sbin/mdcmd" "$root/sbin/mdcmd.orig"
hooks install >/dev/null
check "with Unraid's mdcmd already lost, remove says a reboot is needed" "$(hooks remove)" \
  "ERROR: could not restore Unraid's own $root/sbin/mdcmd: a reboot brings it back"
check "and keeps a working mdcmd until then" "$(who)" plugin
check "and still puts the history script back" "$(text "$history")" "Unraid's history script"

server scripts/parity_history
rm "$root/emhttp/plugins/parity.check.tuning/parity.check.tuning.mdcmd"
check "a failed swap is reported" "$(hooks install 2>&1 | tail -1)" "ERROR: could not replace $root/sbin/mdcmd"
check "and leaves Unraid's mdcmd" "$(who)" unraid
exit "$failed"
