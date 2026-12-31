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
automatic
inside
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

array
check "status names the running check" "$(parity_check status)" "Status: $half"
"$root/bin/mdcmd" nocheck PAUSE
check "and that it is paused" "$(parity_check status)" "Status: Scheduled Non-Correcting Parity-Check PAUSED (50.0% completed)"
idle
check "and says when nothing runs" "$(parity_check status)" "Status: No array operation currently in progress"
rm "$flash/parity.check.tuning.scheduled"
check "a check started from the command line is named at once" "$(parity_check nocorrect | tail -1)" "Status: Manual Non-Correcting Parity-Check (50.0% completed)"

paused="Status: ${half/ (/ PAUSED (}"
array
check "a pause from the command line says what came of it" "$(parity_check pause)" "$paused"
check "and so does a second one" "$(parity_check pause)" "Scheduled Non-Correcting Parity-Check already paused"
check "and a resume" "$(parity_check resume)" "Status: $half"
check "and a second one of those" "$(parity_check resume)" "Scheduled Non-Correcting Parity-Check already running"
setting parityTuningHeat 1
disk disk1 temp 42
plugin monitor
check "a resume says when the disks are too hot" "$(parity_check resume)" "Resume ignored as the disks are too hot"
rm "$flash/parity.check.tuning.hot"
mover_starts /bin/bash /usr/local/sbin/mover
check "and when it has to wait for the mover" "$(parity_check resume)" "Resume waits until mover or the backup has ended"
touch "$flash/parity.check.tuning.restart"
check "and both when a restart is still to come" "$(parity_check resume; parity_check pause)" "Resume ignored as a restart is pending
Pause ignored as a restart is pending"
rm "$flash/parity.check.tuning.restart"
touch "$flash/parity.check.tuning.partial"
check "or a partial check runs" "$(parity_check resume; parity_check pause)" "Resume ignored as a partial check is in progress
Pause ignored as a partial check is in progress"
idle
check "or nothing does" "$(parity_check resume; parity_check pause)" "Resume ignored as no array operation is in progress
Pause ignored as no array operation is in progress"
did > /dev/null
sed -i.b 's/STARTED/STOPPED/' "$root/var/local/emhttp/var.ini"
check "or the array is stopped" "$(parity_check resume; parity_check pause; parity_check correct)" "Array not yet started so nothing to resume
Array not yet started so nothing to pause
Status: Array not yet started"
check "and then no check is started either" "$(did)" ""

for write in default NOCORRECT ''; do
  array
  idle
  rm "$flash/parity.check.tuning.scheduled"
  if [ "$write" != default ]; then printf '[parity]\nwrite="%s"\n' "$write" > "$root/boot/config/plugins/dynamix/dynamix.cfg"; fi
  mode=nocorrect name=Non-Correcting; [ -n "$write" ] || mode=correct name=Correcting
  said=$(parity_check check)
  check "parity.check check with Unraid's 'write corrections' set to '$write'" "$(did | head -1)" "check $mode"
  check "and names that mode when it has started" "$(sed -n 2p <<< "$said")" "Manual $name Parity-Check Started"
done

# Unraid's schedule holds the mode of the check it starts. The saved setting can be missing, which its page shows as No
schedule() { echo "0 21 * 3,6,9,12 1 [[ \$(date +%e) -le 7 ]] && /usr/local/sbin/mdcmd check $1 &> /dev/null || :" > "$root/boot/config/plugins/dynamix/parity-check.cron"; }
for write in '' NOCORRECT; do
  array
  idle
  rm "$flash/parity.check.tuning.scheduled"
  schedule "$write"
  [ -z "$write" ] || unraid_parity write ''
  mode=nocorrect; [ -n "$write" ] || mode=correct
  parity_check check > /dev/null
  check "parity.check check does what a schedule with '$write' does, not what the setting says" "$(did | head -1)" "check $mode"
  array
  idle
  rm "$flash/parity.check.tuning.scheduled"
  # shellcheck disable=SC2086
  check "the start of that check by the schedule is recorded without a PHP error" "$(plugin mdcmd crond check $write)$(cut -d '|' -f 1 "$flash/parity.check.tuning.progress" | tail -1)" "SCHEDULED"
  check "and marks it as scheduled" "$(test -s "$flash/parity.check.tuning.scheduled" && echo yes)" "yes"
done

check "a check that another plugin's array_started script starts gives no PHP error" "$(plugin mdcmd array_started check)" ""

array
setting parityTuningLogging 2
help=$(parity_check --help)
check "there are two ways to ask for the help" "$(parity_check help)" "$help"
check "the help is not an error" "$(sed -n '1,3p' <<< "$help")" "
Usage: parity.check <action>
where action is one of"
check "and is what an unknown command gets, after one" "$(parity_check histroy | sed -n '2,3p')" "ERROR: Unrecognized option histroy
Usage: parity.check <action>"
listed=$(sed -nE 's/^  ([a-z]+)  .*/\1/p' <<< "$help")
check "the help lists the commands, those for testing too" "$(grep -cx 'pause\|partial' <<< "$listed")" 2
check "and no command that is not there" "$(while read -r command; do grep -q "case '$command':" "$source/parity.check.tuning.php" || echo "$command"; done <<< "$listed")" ""
check "nor one that is still to be written" "$(grep -cx history <<< "$listed")" 0
exit "$failed"
