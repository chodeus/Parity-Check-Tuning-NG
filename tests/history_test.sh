#!/bin/bash
# Runs the shipped script as cron and the array events do, and reads what it leaves in Unraid's parity history.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
history() { cat "$root/boot/config/parity-checks.log"; }
older='2026 Nov  2 04:10:11|90000|120.5 MB/s|0|0|check P|1000000
2026 Nov 30 09:15:20|400|110.1 MB/s|-4|0|check P|1000000'
# The date is the one Unraid gives the operation, so its page does not add it a second time
ours='2026 Dec  7 10:30:00|9000|50 MB/s|0|0|check P|1000000|9000|1|Scheduled Non-Correcting Parity-Check'

finished() {  # the check ran from 08:00 to 10:30
  plugin monitor
  var 0 0 1796639400
  plugin monitor
}
array
echo "$older" > "$root/boot/config/parity-checks.log"
finished
check "a finished check that Unraid has not listed is added, and the older lines stay" "$(history)" "$older
$ours"
plugin monitor
check "and is not added again" "$(history)" "$older
$ours"

array
printf '%s\n%s\n' "$older" '2026 Dec  7 10:30:00|9000|113.8 MB/s|0|3|check P|1000000' > "$root/boot/config/parity-checks.log"
finished
check "one that Unraid has listed keeps its result and gets the plugin's extra columns" "$(history)" "$older
${ours/|0|0|/|0|3|}"

array
later='2026 Dec  8 02:00:00|400|113.8 MB/s|0|0|check P|1000000'
printf '%s\n%s\n' "$older" "$later" > "$root/boot/config/parity-checks.log"
finished
check "a later check's line stays too" "$(history)" "$older
$later
$ours"

array
finished
check "the first check of a new server is added" "$(history)" "$ours"

array
printf '%s' "$older" > "$root/boot/config/parity-checks.log"
finished
check "a last line without a line end stays a line of its own" "$(history)" "$older
$ours"

restarted() {  # the array is stopped during the check and started again; with "listed", Unraid adds the cancelled check meanwhile
  array
  setting parityTuningRestart 1
  echo "$older" > "$root/boot/config/parity-checks.log"
  plugin monitor
  plugin stopping
  var 0 0 "$(date +%s)"
  plugin stopped
  if [ "$1" = listed ]; then echo "$(TZ=UTC date '+%Y %b %e %H:%M:%S')|400|110.1 MB/s|-4|0|check P|1000000" >> "$root/boot/config/parity-checks.log"; fi
  : > "$root/mdcmd.log"
  plugin starting
  plugin started
}
restarted unlisted
check "an array restart continues the check" "$(cat "$root/mdcmd.log")" "check NOCORRECT 1000000"
check "and keeps an older cancelled check in the history" "$(history)" "$older"
restarted listed
check "but drops the cancelled line that the restart itself caused" "$(history)" "$older"
exit "$failed"
