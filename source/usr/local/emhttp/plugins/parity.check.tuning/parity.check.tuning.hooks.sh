#!/bin/bash
# Usage: parity.check.tuning.hooks.sh install|remove
# install: puts this plugin's mdcmd and parity history script in place of Unraid's, keeping Unraid's as <file>.orig
# remove:  puts Unraid's own back
mdcmd=/usr/local/sbin/mdcmd
history=/usr/local/emhttp/plugins/dynamix/scripts/parity_history
[ -f "$history" ] || [ -f "$history.orig" ] || history=/usr/local/emhttp/plugins/dynamix/include/ParityHistory.php  # Unraid before 6.11
plugin=/usr/local/emhttp/plugins/parity.check.tuning
failed=0

ours() { grep -q 'plugins/parity\.check\.tuning/parity\.check\.tuning\.' "$1"; }

# The original plugin can leave only the .orig behind, and nothing works without the file itself
found() { [ -f "$1" ] || { [ -f "$1.orig" ] && mv -- "$1.orig" "$1"; }; }

swap_in() {
  # An update runs this again: only a file that is still Unraid's may become the .orig
  if found "$1" && { ours "$1" || cp -p -- "$1" "$1.orig"; } \
    && cp -- "$2" "$1.new" && chmod 755 "$1.new" && mv -f -- "$1.new" "$1"; then return; fi
  echo "ERROR: could not replace $1"
  failed=1
}

put_back() {
  if ! found "$1" || ! ours "$1"; then return; fi
  if [ -f "$1.orig" ] && ! ours "$1.orig" && mv -f -- "$1.orig" "$1"; then return; fi
  echo "ERROR: could not restore Unraid's own $1: a reboot brings it back"
  failed=1
}

case "$1" in
  install)
    swap_in "$mdcmd" "$plugin/parity.check.tuning.mdcmd"
    swap_in "$history" "$plugin/parity.check.history.php" ;;
  remove)
    put_back "$mdcmd"
    put_back "$history" ;;
  *) echo "usage: $0 install|remove"; failed=1 ;;
esac
exit "$failed"
