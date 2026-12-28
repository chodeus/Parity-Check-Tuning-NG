#!/bin/bash
# Runs the shipped script as cron does while Unraid's mover, or an appdata backup, starts and stops during a parity check.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"

for cmdline in "/bin/bash /usr/local/sbin/mover start" "/bin/bash /usr/local/emhttp/plugins/ca.mover.tuning/age_mover start"; do
  array
  # shellcheck disable=SC2086
  mover_starts $cmdline
  plugin monitor
  check "${cmdline#* } pauses the check, with one notification" "$(did)" "nocheck PAUSE
Mover running: Paused | $half"
  plugin monitor
  check "and is left to run" "$(did)" ""
  mover_ends
  plugin monitor
  check "and the check resumes when it ends, with one notification" "$(did)" "check resume
Mover no longer running: Resumed | $half"
done

array
printf '#!/bin/bash\necho "root 1 /usr/bin/python3 /app/seedbox-mover.py"\necho "root 2 sh -c ps -ef | grep mover"\necho "root 3 grep mover"\n' > "$root/bin/ps"
chmod +x "$root/bin/ps"
plugin monitor
check "another program with mover in its name does not pause the check" "$(did)" ""
mover_starts /usr/sbin/nginx
plugin monitor
check "nor does the number a killed mover left behind, now that of another program" "$(did)" ""

array
"$root/bin/mdcmd" nocheck PAUSE; did >/dev/null
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
mover_ends
plugin monitor
check "a check paused by hand stays paused when the mover ends, and nothing is said about a mover that changed nothing" "$(did)" ""

array
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
rm "$flash/parity.check.tuning.increment"
setting parityTuningResumeHour 0; setting parityTuningResumeMinute 0; setting parityTuningPauseHour 0; setting parityTuningPauseMinute 0
mover_ends
plugin monitor
check "a check is not resumed outside its increment window, and a notification says so" "$(did)" \
  "Mover no longer running: Array operation not resumed - outside increment window | $half"

for by in cron parity.check; do
  array
  inside
  mover_starts /bin/bash /usr/local/sbin/mover
  plugin monitor; did >/dev/null
  if [ "$by" = cron ]; then plugin pause; else
    cp "$plugin/parity.check.tuning.php" "$plugin/parity.check"
    PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$plugin/parity.check" pause > /dev/null
  fi
  mover_ends
  plugin monitor
  check "a pause by $by while the check waits for the mover holds when the mover ends" "$(did)" ""
done

array
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
setting parityTuningMover 0
plugin monitor
check "a check that waits for the mover resumes when the option for that is switched off" "$(did)" "check resume
No longer set to pause for mover or a backup: Resumed | $half"

array
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor
"$root/bin/mdcmd" check resume; did >/dev/null
plugin monitor
check "a check resumed by hand during the mover is paused again" "$(did)" "nocheck PAUSE
Mover running: Paused | $half"
plugin stopping
var 0 0 1796639400
plugin stopped
mover_ends
var 0 500000 0
did >/dev/null
plugin monitor
check "a check that the array stop ended while it waited does not make the next one resume" "$(did)" ""

array
mover_starts /bin/bash /usr/local/sbin/mover
touch "$root/tmp/appdata.backup/running"
plugin monitor
check "mover and a backup at once pause the check once" "$(did)" "nocheck PAUSE
Mover running, CA Backup or Restore running: Paused | $half"
mover_ends
plugin monitor
check "the check stays paused while the backup still runs" "$(did)" ""
rm "$root/tmp/appdata.backup/running"
plugin monitor
check "and resumes when the backup ends" "$(did)" "check resume
CA Backup or Restore no longer running: Resumed | $half"

array
"$root/bin/mdcmd" nocheck PAUSE; did >/dev/null
mover_starts /bin/bash /usr/local/sbin/mover
plugin resume
check "a scheduled resume waits for the mover" "$(did)" ""
mover_ends
plugin monitor
check "and is made up for when the mover ends" "$(did)" "check resume
Mover no longer running: Resumed | $half"

array
setting parityTuningScheduled 0
"$root/bin/mdcmd" nocheck PAUSE
mover_starts /bin/bash /usr/local/sbin/mover
plugin resume; did >/dev/null
mover_ends
plugin monitor
check "but not for a check that the schedule is not set to resume" "$(did)" ""

array
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
mover_ends
plugin resume
check "a scheduled resume just after the mover ends resumes the check once" "$(did)" "check resume
Mover no longer running: Resumed | $half"

array
mover_starts /bin/bash /usr/local/sbin/mover
setting parityTuningMover 0
plugin monitor
check "a mover the check is not paused for is still notified" "$(did)" "Mover running | $half"
mover_ends
plugin monitor
check "and its end" "$(did)" "Mover no longer running | $half"
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor; did >/dev/null
var 0 0 1796639400
plugin monitor; did >/dev/null
mover_ends
plugin monitor
check "nor its end once the check is over" "$(did)" ""

array
"$root/bin/mdcmd" nocheck PAUSE; did >/dev/null
date > "$flash/parity.check.tuning.partial"
check "a scheduled resume during a partial check does not crash" "$(plugin resume; echo "exit $?")" "exit 0"
check "and leaves the check paused" "$(did)" ""

array
setting parityTuningBackground 0
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor
check "without the mover notifications, the one for a pause is sent" "$(did)" "nocheck PAUSE
Paused: Mover Running | $half"
setting parityTuningNotify 0
mover_ends
plugin monitor
check "with both kinds off, the check resumes without a notification" "$(did)" "check resume"

# Unraid's notifications are on until they are switched off in its settings, which may never have been saved
array
rm "$root/boot/config/plugins/dynamix/dynamix.cfg"
plugin pause
check "notifications are sent on a server whose notification settings were never saved" "$(did | tail -1)" "Paused: Scheduled Non-Correcting Parity-Check | $half"
printf '[notify]\nsystem=""\n' > "$root/boot/config/plugins/dynamix/dynamix.cfg"
plugin resume
check "and not on one where they are switched off" "$(did)" "check resume"
check "with the default settings the log on the flash drive is not used" "$(find "$flash" -name '*.log')" ""
setting parityTuningLogTarget 1; setting parityTuningLogging 1
plugin pause
check "nor with the choice for it of an older version, which only the Testing level offers" "$(find "$flash" -name '*.log')" ""
setting parityTuningLogging 2
plugin status
check "with that level it is" "$(find "$flash" -name '*.log')" "$flash/parity.check.tuning.log"

for kind in manual scheduled; do
  array
  if [ $kind = manual ]; then rm "$flash/parity.check.tuning.scheduled"; fi
  setting parityTuningHeat 1
  inside
  plugin monitor
  mover_starts /bin/bash /usr/local/sbin/mover
  plugin monitor
  mover_ends
  plugin monitor
  disk disk1 temp 42; plugin monitor; plugin monitor
  disk disk1 temp 30; plugin monitor; plugin monitor
  check "what the plugin does to a $kind check is not taken for something done by hand" "$(grep Manually "$root/syslog")" ""
  "$root/bin/mdcmd" nocheck PAUSE; plugin monitor; plugin monitor
  "$root/bin/mdcmd" check resume; plugin monitor; plugin monitor
  check "a pause and a resume by hand are logged once each" "$(grep -o 'Manually.*' "$root/syslog")" "Manually paused
Manually resumed"
done
# The hook records a pause before Unraid gets it, and cron can start the monitor in the same second
plugin mdcmd crond nocheck PAUSE
during_waits "\"$root/bin/mdcmd\" nocheck PAUSE"
plugin monitor
check "nor is one that the plugin is in the middle of" "$(grep -c Manually "$root/syslog")" 2
# Unraid drops a second notification of the same second
seconds() { sort -u "$root/seconds" | wc -l | tr -d ' '; }
array
setting parityTuningNotify 1; setting parityTuningShutdown 1
echo "date +%s >> \"$root/seconds\"" >> "$root/usr/local/emhttp/webGui/scripts/notify"
# shellcheck disable=SC2016
sed -i.b 's#min(0, \$free)#time_sleep_until($free)#' "$plugin/parity.check.tuning.php"  # this wait is the one under test
plugin monitor  # sends one, so that both of the next two have to wait
sent() { cat "$root/var/run/parity.check.tuning.notified"; }
first=$(sent)
mover_starts /bin/bash /usr/local/sbin/mover
plugin pause & plugin monitor & wait
check "a scheduled pause and a monitor pass at the same time both notify, in seconds of their own" "$(did | grep -c ' | ') $(seconds)" "3 3"
check "with two seconds for each, as Unraid may take the time a second late" "$(($(sent) - first >= 4))" 1
exit "$failed"
