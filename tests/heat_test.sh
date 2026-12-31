#!/bin/bash
# Runs the shipped script as cron does while an array disk gets hot, and around the shutdown options.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
field() { sed -i.b "/^name=\"$1\"/a\\
$2=\"$3\"
" "$root/var/local/emhttp/disks.ini"; }  # one that disk does not have yet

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
disk disk1 temp 30
plugin stopped; plugin starting; did >/dev/null
plugin array_started
check "the next start of the array says why it was shut down" "$(did)" "Detected shutdown that was due to following drives reaching critical temperature | disk1(53C) "

array
setting parityTuningHeatShutdown 1
setting parityTuningShutdown 1
plugin monitor; did >/dev/null
idle
disk disk1 temp 53
plugin monitor
check "one shutdown when a check has just finished and that would shut it down too" "$(did | grep -c ^shutdown)" 1

array
setting parityTuningHeatShutdown 1
disk disk1 temp 50
plugin monitor
check "with only the shutdown option on, a hot disk does not pause the check" "$(did)" ""
field disk1 rotational 0
disk disk1 temp 60
plugin monitor
check "an SSD may reach the limit Unraid has for hard disks" "$(did)" ""
disk disk1 temp 68
plugin monitor
check "and is held to the one for SSDs" "$(did | head -1)" "shutdown -h -P now"
field disk1 transport nvme; field disk1 device nvme0n1
plugin monitor
check "an NVMe disk is held to its own" "$(did)" ""
disk disk1 temp 78
plugin monitor
check "and no higher" "$(did | head -1)" "shutdown -h -P now"
field disk1 maxTemp 85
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
setting parityTuningHeatShutdown 1
setting parityTuningHeat 1
disk disk1 temp 255
plugin monitor
check "a reading that Unraid ignores, above 120, does nothing" "$(did)" ""
disk disk1 temp 30
printf '["cache"]\nname="cache"\nid="cache"\nstatus="DISK_OK"\ntemp="90"\nsize="1000000"\n' >> "$root/var/local/emhttp/disks.ini"
plugin monitor
check "nor does a hot disk outside the array" "$(did)" ""
sed -i.b 's/unit="C"/unit="F"/' "$root/boot/config/plugins/dynamix/dynamix.cfg"
setting parityTuningHeatHigh 9; setting parityTuningHeatLow 18; setting parityTuningHeatCritical 9
disk disk1 temp 39
plugin monitor
check "in Fahrenheit the settings are in Fahrenheit: 102F is not 9F below 113F" "$(did)" ""
disk disk1 temp 40
plugin monitor
check "and 104F is" "$(did)" "nocheck PAUSE
Pause | Following drives overheated: disk1(104F) <br>$half"
disk disk1 temp 49
plugin monitor
check "120F is not 9F below 131F" "$(did)" ""
disk disk1 temp 50
plugin monitor
check "and 122F is" "$(did | head -1)" "shutdown -h -P now"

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
outside
plugin monitor
check "no word of a resume outside the increment hours" "$(did)" ""
rm -r "$flash"; mv "$root/before" "$flash"
setting parityTuningNotify 0
plugin monitor
check "a cooled disk resumes the check inside them" "$(did)" "check resume
Resume | Drives cooled down<br>$half"

heat_pause() { array; setting parityTuningHeat 1; disk disk1 temp 42; plugin monitor; did >/dev/null; }
array
sed -i.b 's/check P/recon D1/' "$root/var/local/emhttp/var.ini"
setting parityTuningRecon 1; setting parityTuningHeat 1
disk disk1 temp 42; plugin monitor; did >/dev/null
disk disk1 temp 30; outside
plugin monitor
check "a rebuild in increments that cools outside the hours stays paused" "$(did)" ""

heat_pause
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
disk disk1 temp 30
plugin monitor
check "a check that cools while mover runs stays paused" "$(did)" ""
mover_ends
plugin monitor
check "until mover ends" "$(did | grep ^check)" "check resume"

heat_pause
disk disk1 temp 39; "$root/bin/mdcmd" check resume
plugin monitor
disk disk1 temp 30; "$root/bin/mdcmd" nocheck PAUSE; did >/dev/null
plugin monitor
check "a pause by hand is not undone because of an earlier one for heat" "$(did)" ""

array
setting parityTuningHeat 1; setting parityTuningHeatLow ''
disk disk1 temp 43
plugin monitor
check "with the resume temperature left empty, a hot disk still pauses the check" "$(did | head -1)" "nocheck PAUSE"
disk disk1 temp 41
plugin monitor
check "and it resumes below the pause temperature" "$(did | head -1)" "check resume"

# 08:00 to 08:30, paused for heat until 09:30, then an hour more. Cron comes by during the pause and after it
synced() { sed -i.b -e "s/^sbSynced=.*/sbSynced=\"$1\"/" -e "s/^sbSynced2=.*/sbSynced2=\"$2\"/" "$root/var/local/emhttp/var.ini"; }
at() { sed -i.b "s/^\\($1|[^|]*\\)|[0-9]*|/\\1|$2|/" "$flash/parity.check.tuning.progress"; }
for how in scheduled manual; do
  array
  [ "$how" = scheduled ] || rm "$flash/parity.check.tuning.scheduled"
  setting parityTuningHeat 1
  plugin monitor
  disk disk1 temp 42; plugin monitor; at 'PAUSE (HOT)' 1796632200; synced 1796630400 1796632200
  plugin monitor; at 'PAUSE (MANUAL)' 1796632560
  disk disk1 temp 30; plugin monitor; at 'RESUME (COOL)' 1796635800; synced 1796635800 0
  plugin monitor; at 'RESUME (MANUAL)' 1796636160
  idle; synced 1796635800 1796639400
  plugin monitor
  check "a pause for heat is in the history as one, with the check $how" "$(cut -d'|' -f2,8,9 "$root/boot/config/parity-checks.log")" "5400|9000|2"
done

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

array
setting parityTuningHeat 1
setting parityTuningRestart 1
inside
disk disk1 temp 42
plugin monitor
plugin stopping
canceled 1796639400
plugin stopped; plugin starting; plugin array_started
did >/dev/null
plugin started
check "a check paused for heat is still paused after an array restart" "$(did | head -2)" "check NOCORRECT 1000000
nocheck PAUSE"
plugin monitor
check "stays so while the disk is hot" "$(did)" ""
disk disk1 temp 30
plugin monitor
check "and resumes when it has cooled down" "$(did)" "check resume
Resume | Drives cooled down<br>$half"
setting parityTuningRestart 0
disk disk1 temp 42
plugin monitor
plugin stopping
canceled 1796639400
plugin stopped; plugin starting; plugin array_started
check "a pause for heat is forgotten if the check is not continued" "$(find "$flash" -name '*.hot')" ""

array
setting parityTuningHeat 1
setting parityTuningHeatNotify 0
inside
disk disk1 temp 42; plugin monitor
disk disk1 temp 30; plugin monitor
check "with the notifications for heat off there is none for the pause, nor for its end" "$(did)" "nocheck PAUSE
check resume"
disk disk1 temp 42; plugin monitor; plugin pause
did > /dev/null
plugin resume
check "the next increment does not start while the disk is hot" "$(did)" ""
parity_check pause > /dev/null
disk disk1 temp 30
did > /dev/null
plugin monitor
check "a check paused on the command line as well does not resume when the disk cools down" "$(did)" ""

array
setting parityTuningHeat 1
setting parityTuningRestart 1
inside
disk disk1 temp 42
plugin monitor
plugin stopping
canceled 1796639400
plugin stopped
touch -t 202601010000 "$flash/parity.check.tuning.hot"
plugin starting; plugin array_started; plugin started
check "the time with the server off is not one that the disks were too warm" "$(find "$flash" -name '*.hot' -mmin -1)" "$flash/parity.check.tuning.hot"

array
setting parityTuningHeat 1
inside
disk disk1 temp 42; plugin monitor
did > /dev/null
disk disk1 temp 255
plugin monitor
check "a hot disk with a reading that Unraid ignores does not count as cool" "$(did)" ""
# shellcheck disable=SC2016
php -r 'touch($argv[1], time() - 33 * 60);' "$flash/parity.check.tuning.hot"
plugin monitor
check "nor after half an hour, when a notification says how long it takes" "$(did)" "Waiting | Drives have been above resume temperature threshold for 33 minutes<br>$half"

array
setting parityTuningHeat 1
inside
disk disk1 temp 42; plugin monitor
did > /dev/null
disk disk1 temp '*'
plugin monitor
check "nor does one that is spun down hold it" "$(did | head -1)" "check resume"

array
setting parityTuningHeat 1
inside
disk disk1 temp 42; plugin monitor
did > /dev/null
disk disk1 temp 30
disk parity temp 255
plugin monitor
check "nor does such a reading if another disk was the hot one" "$(did | head -1)" "check resume"

array
setting parityTuningHeat 1
inside
disk disk1 temp 42; plugin monitor
did > /dev/null
disk disk1 temp 255
field disk1 hotTemp 0
plugin monitor
check "nor if the limit of that disk is switched off meanwhile" "$(did | head -1)" "check resume"
exit "$failed"
