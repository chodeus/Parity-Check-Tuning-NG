#!/bin/bash
# Runs the shipped script for a check that Unraid starts after an unclean shutdown, and as parity.check.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

automatic() {  # Unraid starts a check after an unclean shutdown; increments are on for those
  array
  rm "$flash"/parity.check.tuning.scheduled
  setting parityTuningAutomatic 1
}
day() { echo $((($(TZ=UTC date +%w) + $1) % 7)); }
weekly() {  # resume and pause at 00:00, that many days from today
  setting parityTuningFrequency 2
  setting parityTuningResumeDay "$(day "$1")"; setting parityTuningPauseDay "$(day "$2")"
  hours 0 0
}
automatic
weekly 1 2
plugin array_started; did >/dev/null
plugin started
check "a check after an unclean shutdown is paused outside a weekly window, whatever ran before the shutdown" "$(did)" "nocheck PAUSE
Paused: Outside Increment Window | Automatic Non-Correcting Parity-Check (50.0% completed)"
automatic
weekly 6 1
plugin array_started; did >/dev/null
plugin started
check "and left to run inside one that began on another day" "$(did)" ""
hour() { echo $(((10#$(TZ=UTC date +%H) + $1) % 24)); }
automatic
hours "$(hour 23)" "$(hour 2)"
plugin array_started; did >/dev/null
plugin started
check "and inside the daily hours" "$(did)" ""
automatic
hours "$(hour 2)" "$(hour 23)"
disk parity2 status DISK_OK
plugin array_started; did >/dev/null
plugin started
check "but not outside them, with two parity disks" "$(did | head -1)" "nocheck PAUSE"
automatic
setting parityTuningFrequency 1
plugin array_started; did >/dev/null
plugin started
check "custom times that had started it before the shutdown still do" "$(did)" ""
automatic
setting parityTuningFrequency 1
rm "$flash/parity.check.tuning.increment"
plugin started
check "with custom times it is paused until their next resume" "$(did | head -1)" "nocheck PAUSE"
automatic
sed -i.b 's/check P/recon D1/' "$root/var/local/emhttp/var.ini"
setting parityTuningRecon 1; outside
plugin started
check "a rebuild that Unraid starts then is left to run" "$(did)" ""

parity_check() { ln -sf "$plugin/parity.check.tuning.php" "$root/bin/parity.check"; PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$root/bin/parity.check" "$@" 2>&1; }
array
check "status names the running check" "$(parity_check status)" "Status: $half"
"$root/bin/mdcmd" nocheck PAUSE
check "and that it is paused" "$(parity_check status)" "Status: Scheduled Non-Correcting Parity-Check PAUSED (50.0% completed)"
idle
check "and says when nothing runs" "$(parity_check status)" "Status: No array operation currently in progress"
rm "$flash/parity.check.tuning.scheduled"
check "a check started from the command line is named at once" "$(parity_check nocorrect | tail -1)" "Status: Manual Non-Correcting Parity-Check (50.0% completed)"
exit "$failed"
