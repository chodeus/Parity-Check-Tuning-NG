#!/bin/bash
# Runs the shipped script as cron does while Unraid's own "Cumulative parity check" is on, so that both could split the check.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

cumulative() {  # Unraid's hours: from that many hours from now, for three hours
  array
  unraid_parity mode 2 cumulative 1 frequency 1 duration 3 hour "0 $(hour "$1")"
}
told="Increments are left to Unraid | Cumulative parity check is on in Unraid, so Unraid splits the check itself and this plugin leaves that alone. To let the plugin do it, go to Settings → Scheduler → Parity Check, set \"Cumulative parity check\" to No and click Apply."

cumulative 23
plugin monitor
check "the user is told that Unraid makes the increments" "$(did)" "$told"
plugin monitor
check "once" "$(did)" ""
plugin pause
check "and the plugin does not pause the check at its own time" "$(did)" ""
"$root/bin/mdcmd" nocheck PAUSE; did > /dev/null
plugin resume
check "nor resume the one Unraid has paused" "$(did)" ""
check "the command line still can" "$(parity_check resume | tail -1) $(did | head -1)" "Status: $half check resume"
unraid_parity cumulative ''
plugin monitor; did > /dev/null
plugin pause
check "it does pause it once Unraid's option is off" "$(did | head -1)" "nocheck PAUSE"
unraid_parity cumulative 1
plugin monitor
check "and the user is told again when that is on again" "$(did)" "$told"

for off in "mode 1" "mode 0"; do
  cumulative 23
  # shellcheck disable=SC2086
  unraid_parity $off
  plugin monitor
  plugin pause
  check "with '$off' Unraid makes none, so the plugin does" "$(did | head -1)" "nocheck PAUSE"
done
cumulative 23
disk parity status DISK_NP_DSBL
plugin monitor
plugin pause
check "nor does it for a server without parity" "$(did | head -1)" "nocheck PAUSE"

cumulative 23
setting parityTuningScheduled 0
plugin monitor
check "nothing is said if the plugin was not to make increments" "$(did)" ""

# Disks get hot and cool down again; the pause for it was so many hours ago, or at the time given
hot_and_cool() {
  setting parityTuningHeat 1; outside
  plugin monitor
  disk disk1 temp 50
  plugin monitor; did > /dev/null
  php -r "touch('$flash/parity.check.tuning.progress', ${2:-time() - $1 * 3600});"
  disk disk1 temp 25
  plugin monitor; did | head -1
}
began() { sed -i.b "s/^sbSynced=.*/sbSynced=\"$(($(date +%s) / 3600 * 3600 - 3595 - $1 * 86400))\"/" "$root/var/local/emhttp/var.ini"; }  # that many days ago, five seconds into Unraid's hours, as the plugin's hook delays the start
cumulative 23
check "a check that was too hot is resumed in Unraid's hours" "$(hot_and_cool 5)" "check resume"
cumulative 20
check "but not when those ended meanwhile" "$(hot_and_cool 5)" ""
cumulative 20
check "unless Unraid had left it to run after them" "$(hot_and_cool 0)" "check resume"
ended() { echo $(($(date +%s) / 3600 * 3600 - 3600)); }  # an hour ago, with the start of 'cumulative 20'
cumulative 20
check "nor when it got too hot in the minute they ended, in which Unraid pauses it too" "$(hot_and_cool '' $(($(ended) + 59)))" ""
cumulative 20
check "but one that got too hot in the minute after that did run on" "$(hot_and_cool '' $(($(ended) + 60)))" "check resume"
cumulative 23
unraid_parity mode 3 frequency 7; began 2
check "with one increment a week, not on another day" "$(hot_and_cool 40)" ""
cumulative 23
unraid_parity mode 3 frequency 7; began 7
check "nor a week later, as Unraid counts whole days since the check started" "$(hot_and_cool 40)" ""
cumulative 23
unraid_parity mode 3 frequency 7; began 8
check "but the day after" "$(hot_and_cool 40)" "check resume"
cumulative 23
unraid_parity frequency 7; began 2
check "a weekly schedule has an increment every day, whatever is still saved" "$(hot_and_cool 40)" "check resume"

# The array was stopped two hours ago, and starts now
restart() {
  plugin stopping; canceled "$(date +%s)"
  sed -i.b -E "s/^(STOPPING[|][^|]*[|])[0-9]+/\1$(($(date +%s) - 7200))/" "$flash/parity.check.tuning.progress"
  plugin stopped; plugin starting; plugin array_started; did > /dev/null
  plugin started
}
restarted="check NOCORRECT 1000000
Array operation restarted | $half"
cumulative 20
setting parityTuningRestart 1
plugin monitor; restart
check "a check that ran in Unraid's hours is not continued by an array start after them" "$(did | head -2)" "check NOCORRECT 1000000
nocheck PAUSE"
cumulative 23
setting parityTuningRestart 1
plugin monitor; restart
check "but it is by one in them" "$(did)" "$restarted"
cumulative 17
setting parityTuningRestart 1
plugin monitor; restart
check "and so is one that Unraid had left to run after them" "$(did)" "$restarted"
cumulative 20
setting parityTuningRestart 1; setting parityTuningHeat 1
plugin monitor; disk disk1 temp 50; plugin monitor
restart; did > /dev/null
disk disk1 temp 25
plugin monitor
check "nor is one that was too hot resumed once it is cool" "$(did)" ""

for action in "recon D1:parityTuningRecon" "clear:parityTuningClear" "check:parityTuningScheduled"; do
  cumulative 23
  sed -i.b "s/check P/${action%:*}/" "$root/var/local/emhttp/var.ini"
  setting "${action#*:}" 1
  plugin monitor; did > /dev/null
  plugin pause
  check "'${action%:*}' is not split by Unraid, so the plugin still pauses it" "$(did | head -1)" "nocheck PAUSE"
  plugin resume
  check "and resumes it" "$(did | head -1)" "check resume"
done

cumulative 2
rm "$flash/parity.check.tuning.scheduled"
setting parityTuningAutomatic 1
outside
plugin array_started; did > /dev/null
plugin started
check "a check after an unclean shutdown is not paused for the plugin's hours" "$(did)" ""
exit "$failed"
