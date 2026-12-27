#!/bin/bash
# Runs the shipped script as cron does while an array disk gets hot, and around the shutdown options.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
half='Scheduled Non-Correcting Parity-Check (50.0% completed)'
disk() { sed -i.b "/^\\[\"$1\"\\]/,/^size/s/^$2=.*/$2=\"$3\"/" "$root/var/local/emhttp/disks.ini"; }  # name, field, value
idle() { var 0 0 1796639400; }

array
idle
setting parityTuningHeatShutdown 1
disk disk1 temp 52
plugin monitor
check "a disk below the shutdown temperature does nothing" "$(did)" ""
disk disk1 temp 53
plugin monitor
check "at 2 degrees below Unraid's critical limit the server is shut down, with no check running" "$(did)" "shutdown -h -P now
Array being shutdown due to drive overheating | Following drives overheated: disk1(53C) "
setting parityTuningHeatShutdown 0
plugin monitor
check "but not with that option off" "$(did)" ""

array
setting parityTuningHeatShutdown 1
disk disk1 temp 53
plugin monitor
check "a shutdown for heat during a check names the check" "$(did)" "shutdown -h -P now
Array being shutdown due to drive overheating | Following drives overheated: disk1(53C) <br>$half"

array
setting parityTuningHeatShutdown 1
disk disk1 temp 50
plugin monitor
check "with only the shutdown option on, a hot disk does not pause the check" "$(did)" ""
sed -i.b '/^name="disk1"/a\
rotational="0"' "$root/var/local/emhttp/disks.ini"
disk disk1 temp 60
plugin monitor
check "an SSD may reach the limit Unraid has for hard disks" "$(did)" ""
disk disk1 temp 68
plugin monitor
check "and is held to the one for SSDs" "$(did | head -1)" "shutdown -h -P now"
sed -i.b '/^name="disk1"/a\
maxTemp="80"' "$root/var/local/emhttp/disks.ini"
plugin monitor
check "a limit set for the disk itself comes first" "$(did)" ""

array
setting parityTuningHeatShutdown 1
sed -i.b 's/\[display\]/&\nmax="0"/' "$root/boot/config/plugins/dynamix/dynamix.cfg"
disk disk1 temp 90
plugin monitor
check "a critical limit of 0 means no limit" "$(did)" ""
disk disk1 temp '*'
plugin monitor
check "a disk that is spun down has no temperature" "$(did)" ""

array
setting parityTuningHeat 1
disk disk1 temp 42
plugin monitor
check "with the pause option on, a hot disk pauses the check" "$(did)" "nocheck PAUSE
Pause | Following drives overheated: disk1(42C) <br>$half"
setting parityTuningHeat 0
plugin monitor
check "with the option switched off meanwhile, it stays paused while the disk is hot" "$(did)" ""
disk disk1 temp 30
cp -R "$flash" "$root/before"
setting parityTuningHeat 1
rm "$flash/parity.check.tuning.increment"
setting parityTuningResumeHour 0; setting parityTuningResumeMinute 0; setting parityTuningPauseHour 0; setting parityTuningPauseMinute 0
plugin monitor
check "no word of a resume outside the increment hours" "$(did)" ""
rm -r "$flash"; mv "$root/before" "$flash"
setting parityTuningNotify 0
plugin monitor
check "a cooled disk resumes the check inside them" "$(did)" "check resume
Resume | Drives cooled down<br>$half"

# 08:00 to 08:30, paused for heat until 09:30, then an hour more
array
setting parityTuningHeat 1
plugin monitor
at() { sed -i.b "s/^\\($1|[^|]*\\)|[0-9]*|/\\1|$2|/" "$flash/parity.check.tuning.progress"; }
disk disk1 temp 42; plugin monitor; at 'PAUSE (HOT)' 1796632200
disk disk1 temp 30; plugin monitor; at 'RESUME (COOL)' 1796635800
sed -i.b 's/^sbSynced=.*/sbSynced="1796635800"/' "$root/var/local/emhttp/var.ini"
var 0 0 1796639400; sed -i.b 's/^sbSynced=.*/sbSynced="1796635800"/' "$root/var/local/emhttp/var.ini"
plugin monitor
check "time before and during a pause for heat counts in the history" "$(cut -d'|' -f2,8,9 "$root/boot/config/parity-checks.log")" "5400|9000|2"

for how in finished cancelled; do
  array
  setting parityTuningShutdown 1
  plugin monitor; did >/dev/null
  idle
  [ "$how" = finished ] || sed -i.b 's/^sbSyncExit=.*/sbSyncExit="-4"/' "$root/var/local/emhttp/var.ini"
  plugin monitor
  if [ "$how" = finished ]; then expected="shutdown -h -P now"; else expected=""; fi
  check "shut down when the check is over: the check $how" "$(did | grep ^shutdown)" "$expected"
  plugin monitor
  check "and only once" "$(did)" ""
done

array
setting parityTuningShutdown 1
plugin monitor; did >/dev/null
idle
plugin array_started; plugin started
check "after a power cut during that check, the server stays on" "$(did | grep ^shutdown)" ""

automatic() {  # Unraid starts a check after an unclean shutdown; increments are on for those
  array
  rm "$flash"/parity.check.tuning.scheduled
  setting parityTuningAutomatic 1
}
day() { echo $((($(TZ=UTC date +%w) + $1) % 7)); }
weekly() {  # resume and pause at 00:00, that many days from today
  setting parityTuningFrequency 2
  setting parityTuningResumeDay "$(day "$1")"; setting parityTuningPauseDay "$(day "$2")"
  setting parityTuningResumeHour 0; setting parityTuningResumeMinute 0; setting parityTuningPauseHour 0; setting parityTuningPauseMinute 0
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
automatic
setting parityTuningFrequency 1
setting parityTuningResumeHour 0; setting parityTuningResumeMinute 0; setting parityTuningPauseHour 23; setting parityTuningPauseMinute 59
rm "$flash/parity.check.tuning.increment"
plugin started
check "with custom times it is paused until their next resume" "$(did | head -1)" "nocheck PAUSE"

parity_check() { ln -sf "$plugin/parity.check.tuning.php" "$root/bin/parity.check"; PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$root/bin/parity.check" "$@" 2>&1; }
array
check "status names the running check" "$(parity_check status)" "Status: $half"
"$root/bin/mdcmd" nocheck PAUSE
check "and that it is paused" "$(parity_check status)" "Status: Scheduled Non-Correcting Parity-Check PAUSED (50.0% completed)"
idle
check "and says when nothing runs" "$(parity_check status)" "Status: No array operation currently in progress"
exit "$failed"
