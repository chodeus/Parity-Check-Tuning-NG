#!/bin/bash
# Runs the shipped script that puts the plugin's mdcmd and history script in place of Unraid's, and puts Unraid's back.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
text() { cat "$root/$1" 2>/dev/null || echo missing; }
hooks() { bash "$plugin/parity.check.tuning.hooks.sh" "$1" 2>&1; }
who() { if grep -q parity.check.tuning.php "$root/usr/local/sbin/mdcmd"; then echo plugin; else echo unraid; fi; }

boot() {  # a fresh boot, with the plugin's files unpacked; $1 is where this Unraid keeps its history script
  server
  history="usr/local/emhttp/plugins/dynamix/$1"
  echo 'echo "$*" >/proc/mdcmd' > "$root/usr/local/sbin/mdcmd"
  echo "Unraid's history script" > "$root/$history"
}

for place in scripts/parity_history include/ParityHistory.php; do
  boot "$place"
  hooks install >/dev/null
  check "$place: install puts the plugin's mdcmd in place" "$(who)" plugin
  check "$place: install puts the plugin's history script in place" \
    "$(text "$history")" "$(cat "$plugin/parity.check.history.php")"
  hooks install >/dev/null
  hooks install >/dev/null
  check "$place: removing after two updates succeeds" "$(hooks remove; echo $?)" 0
  check "$place: remove puts Unraid's mdcmd back" "$(text usr/local/sbin/mdcmd)" 'echo "$*" >/proc/mdcmd'
  check "$place: remove puts Unraid's history script back" "$(text "$history")" "Unraid's history script"
done

boot scripts/parity_history
cp "$source/parity.check.tuning.mdcmd" "$root/usr/local/sbin/mdcmd"
cp "$root/usr/local/sbin/mdcmd" "$root/usr/local/sbin/mdcmd.orig"
hooks install >/dev/null
check "with Unraid's mdcmd already lost, remove says a reboot is needed" "$(hooks remove; echo "exit $?")" \
  "ERROR: could not restore Unraid's own $root/usr/local/sbin/mdcmd: a reboot brings it back
exit 1"
check "and keeps a working mdcmd until then" "$(who)" plugin
check "and still puts the history script back" "$(text "$history")" "Unraid's history script"

for action in install remove; do
  boot scripts/parity_history
  for f in "$root/usr/local/sbin/mdcmd" "$root/$history"; do mv "$f" "$f.orig"; done
  check "with both files missing and only the .orig left, $action succeeds" "$(hooks $action; echo $?)" 0
  if [ "$action" = install ]; then hooks remove; fi
  check "and Unraid's mdcmd is back after remove" "$(text usr/local/sbin/mdcmd)" 'echo "$*" >/proc/mdcmd'
  check "and Unraid's history script too" "$(text "$history")" "Unraid's history script"
done

boot scripts/parity_history
rm "$plugin/parity.check.tuning.mdcmd"
check "a failed swap is reported" "$(hooks install 2>&1 | tail -1)" "ERROR: could not replace $root/usr/local/sbin/mdcmd"
check "and leaves Unraid's mdcmd" "$(who)" unraid
exit "$failed"
