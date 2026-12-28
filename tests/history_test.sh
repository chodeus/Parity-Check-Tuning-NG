#!/bin/bash
# Runs the shipped script as cron and the array events do, and reads what it leaves in Unraid's parity history.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
history() { cat "$root/boot/config/parity-checks.log"; }
older='2026 Nov  2 04:10:11|90000|120.5 MB/s|0|0|check P|1000000
2026 Nov 30 09:15:20|400|110.1 MB/s|-4|0|check P|1000000'
# The date is the one Unraid gives the operation, so its page does not add it a second time
ours='2026 Dec  7 10:30:00|9000|113.8 KB/s|0|0|check P|1000000|9000|1|Scheduled Non-Correcting Parity-Check'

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

# One look by Unraid's Main page: it adds an operation that is over unless the last line has the same date
page() {
  local ended log="$root/boot/config/parity-checks.log"
  ended=$(sed -n 's/^sbSynced2="\(.*\)"/\1/p' "$root/var/local/emhttp/var.ini")
  if ! grep -q '^mdResyncPos="0"' "$root/var/local/emhttp/var.ini"; then return; fi
  # shellcheck disable=SC2016
  ended=$(php -r 'echo str_replace([".0", "."], ["  ", " "], gmdate("Y.M.d H:i:s", $argv[1]));' "$ended")
  if [ "$(tail -n 1 "$log" | cut -d'|' -f1)" != "$ended" ]; then echo "$ended|400|110.1 MB/s|-4|0|check P|1000000" >> "$log"; fi
}
began() { var 1000 500000 0; sed -i.b "s/^sbSynced=.*/sbSynced=\"$1\"/" "$root/var/local/emhttp/var.ini"; }

# parity.check cancel: the mdcmd in use is the plugin's, which is told of the command before Unraid is, and Unraid takes a while
array
echo "$older" > "$root/boot/config/parity-checks.log"
plugin monitor
cp "$plugin/parity.check.tuning.php" "$plugin/parity.check"
canceled 1796639400
mv "$root/var/local/emhttp/var.ini" "$root/canceled.ini"
var 1000 500000 0
cat > "$root/usr/local/sbin/mdcmd" <<SH
#!/bin/bash
php -d short_open_tag=1 -d date.timezone=UTC "$plugin/parity.check.tuning.php" mdcmd bash "\$@" > /dev/null 2>&1
touch "$root/told"
SH
# shellcheck disable=SC2016
during_waits '[ ! -f "$root/told" ] || { echo >> "$root/told"; [ "$(wc -l < "$root/told")" -ne 3 ] || mv "$root/canceled.ini" "$root/var/local/emhttp/var.ini"; }'
PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$plugin/parity.check" cancel > /dev/null 2>&1
page
plugin monitor
check "parity.check cancel adds one line, with Unraid's date and result" "$(history)" "$older
${ours/|113.8 KB\/s|0|/|0|-4|}"
check "and one notification says it was canceled" "$(grep -c 'Parity-Check canceled' "$root/notify.log") $(grep -c 'finished' "$root/notify.log")" "1 0"

# A partial check: the plugin starts it for the Parity Problems Assistant, and it is not listed in the history
partial_ends() {  # $1 = Unraid's result, 0 for the end of the disks, -4 for a cancel on the Main page
  array
  echo "$older" > "$root/boot/config/parity-checks.log"
  rm "$flash/parity.check.tuning.scheduled"
  idle
  plugin partial
  : > "$root/notify.log"
  if [ "$1" = -4 ]; then plugin mdcmd bash nocheck cancel; canceled 1796639400; else var 0 0 1796639400; fi
  plugin monitor
}
partial_ends -4
check "a partial check that is cancelled is not reported as completed" "$(cat "$root/notify.log")" ""
check "and is over for the plugin" "$(find "$flash" -name '*.partial' -o -name '*.progress')" ""
partial_ends 0
plugin monitor
check "one that runs to the end of the disks is reported once" "$(cut -d'|' -f1 "$root/notify.log")" "Completed partial check (Non-Correcting) "
check "and the plugin does not add it to the history" "$(history)" "$older"
array
plugin partial
check "none is started while another check runs, and that is said" "$(did) $(find "$flash" -name '*.partial')" "Partial check not started | Scheduled Non-Correcting Parity-Check running "
array
sed -i.b 's/STARTED/STOPPED/' "$root/var/local/emhttp/var.ini"
plugin partial
check "nor with the array stopped" "$(did)" "Partial check not started | Array must be started to use this assistant"
array
idle
sed -i.b 's/^mdResyncSize=.*/mdResyncSize="0"/' "$root/var/local/emhttp/var.ini"
disk parity status DISK_NP_DSBL
plugin partial
check "nor without a parity disk" "$(did)" "Partial check not started | No Parity disk present"
for typed in 7,000,000 900000abc 100.5 ''; do
  array
  idle
  setting parityProblemEndSector "$typed"
  plugin partial
  check "nor up to '$typed'" "$(did) $(find "$flash" -name '*.partial')" "Partial check not started | Start or end point not valid "
  setting parityProblemEndSector 100
  setting parityProblemStartSector "$typed"
  plugin partial
  check "nor from there" "$(did)" "Partial check not started | Start or end point not valid"
done

array
idle
setting parityProblemStartSector 101
plugin partial
check "nor to a sector before the first one" "$(did)" "Partial check not started | The end point must not be before the start"

array
idle
chmod a-w "$flash"
plugin partial > /dev/null
chmod u+w "$flash"
check "nor when its range cannot be saved, as it would then run to the end of the disks" "$(did)" "Partial check not started | Its range could not be saved"

array
idle
setting parityProblemEndSector 1500000
plugin partial
setting parityProblemEndSector 100
plugin partial
did > /dev/null
plugin monitor
check "one that runs is not stopped at the end of one that was refused" "$(did)" ""
var 1000 800000 0
plugin monitor
check "but at its own" "$(did)" "nocheck
Completed partial check (Non-Correcting) | Range: Sectors 0-1500000 Errors 0"
idle
plugin partial
did > /dev/null
idle
setting parityProblemStartSector 800; setting parityProblemEndSector 900
plugin partial
check "the next one has its own range, also when the one before was cancelled just now" "$(did | head -1)" "check nocorrect 800"

restarted() {  # the array is stopped during the check and started again; with "listed", Unraid adds the cancelled check meanwhile
  array
  setting parityTuningRestart 1
  echo "$older" > "$root/boot/config/parity-checks.log"
  local ended=
  if [ "$1" = paused ]; then ended=$(($(date +%s) - 600)); var 0 500000 "$ended"; fi
  plugin monitor
  plugin stopping
  canceled "${ended:-$(date +%s)}"
  plugin stopped
  if [ "$1" != unlisted ]; then page; fi
  if [ "$1" = open ]; then during_waits "$(declare -f page); page"; fi
  did > /dev/null
  plugin starting
  plugin started
}
restarted unlisted
check "an array restart continues the check" "$(cat "$root/mdcmd.log")" "check NOCORRECT 1000000"
check "and keeps an older cancelled check in the history" "$(history)" "$older"
restarted listed
check "but drops the cancelled line that the restart itself caused" "$(history)" "$older"
restarted open
check "also while Unraid's Main page is open" "$(history)" "$older"
restarted paused
check "also when the check was paused before the array was stopped" "$(history)" "$older"

# The array takes minutes to stop its services and to mount its disks, and cron goes on meanwhile
array
setting parityTuningRestart 1
plugin monitor
plugin stopping
canceled "$(date +%s)"
plugin monitor
plugin stopped
plugin starting
plugin monitor
did > /dev/null
check "meanwhile the command line says what is to come" "$(parity_check status; parity_check check)$(did)" "Status: Restart pending
using scheduled mode of nocorrect
Status: Restart pending"
plugin started
check "a check is continued after an array stop and start that take long" "$(did | head -1)" "check NOCORRECT 1000000"
plugin stopping
canceled "$(date +%s)"
plugin stopped
plugin starting
plugin stopped
check "an array that did not start leaves nothing behind but the restart" "$(find "$flash" -name '*.st*ing' -o -name '*.restart')" "$flash/parity.check.tuning.restart"
plugin starting; plugin stopping; plugin stopped; plugin starting
did > /dev/null
plugin started
check "one stopped again before the check could continue keeps the place as well" "$(did | head -1)" "check NOCORRECT 1000000"

array
setting parityTuningRestart 1
plugin monitor
plugin stopping
canceled "$(date +%s)"
plugin stopped
disk disk1 status DISK_NEW
plugin starting
did > /dev/null
plugin started
check "a check is not continued with a new disk in the array" "$(did)" "Scheduled Non-Correcting Parity-Check will not be restarted | Detected a change to the disk configuration"

array
setting parityTuningRestart 1
plugin monitor
plugin stopping
canceled "$(date +%s)"
plugin stopped
disk disk1 id another
plugin starting
began "$(date +%s)"
sed -i.b 's/check P/recon D1/' "$root/var/local/emhttp/var.ini"
plugin started
plugin monitor
var 0 0 "$(($(date +%s) + 60))"
sed -i.b -e 's/check P/recon D1/' -e "s/^sbSynced=.*/sbSynced=\"$(date +%s)\"/" "$root/var/local/emhttp/var.ini"
plugin monitor
check "the rebuild of a disk replaced during a check has its own end" "$(history | cut -d'|' -f6,10) $(grep -c 'finished' "$root/notify.log")" "recon D1|Parity Sync/Data Rebuild 1"

# What started a check, also if the plugin pauses it before the monitor has seen it
for first in event check; do  # Unraid starts the check around the same time as this event
  array
  rm "$flash/parity.check.tuning.scheduled"
  setting parityTuningAutomatic 1
  outside
  touch "$root/boot/config/forcesync"
  idle
  plugin starting
  if [ $first = check ]; then var 1000 500000 0; fi
  plugin array_started
  var 1000 500000 0
  plugin started
  plugin monitor
  idle
  plugin monitor
  check "an automatic check paused at the array start is listed as one ($first first)" "$(history | cut -d'|' -f10)" "Automatic Non-Correcting Parity-Check"
done
array
var 0 500000 1796637600
plugin resume
idle
plugin monitor
check "a scheduled one that was paused before the plugin knew of it is listed as scheduled" "$(history | cut -d'|' -f10)" "Scheduled Non-Correcting Parity-Check"
array
rm "$flash/parity.check.tuning.scheduled"
mover_starts /bin/bash /usr/local/sbin/mover
plugin monitor
idle
plugin monitor
check "a check started while mover runs is listed as a manual one" "$(history | cut -d'|' -f10)" "Manual Non-Correcting Parity-Check"
array
rm "$flash/parity.check.tuning.scheduled"
setting parityTuningRestart 1
plugin stopping
canceled "$(date +%s)"
plugin stopped; plugin starting; plugin started
var 0 0 "$(($(date +%s) + 60))"
plugin monitor
check "and so is one with an array stop just after its start" "$(history | cut -d'|' -f10)" "Manual Non-Correcting Parity-Check"

# From 08:00 to 10:00 and from 12:00 to 13:00
for kind in scheduled manual; do
  array
  if [ $kind = manual ]; then rm "$flash/parity.check.tuning.scheduled"; fi
  plugin monitor
  var 0 500000 1796637600; plugin monitor
  began 1796644800; plugin monitor
  var 0 0 1796648400; sed -i.b 's/^sbSynced=.*/sbSynced="1796644800"/' "$root/var/local/emhttp/var.ini"; plugin monitor
  check "a $kind check paused with Unraid's own button ran for 3 of 5 hours" "$(history | cut -d'|' -f2,8,9)" "10800|18000|2"
done

same_run() { sed -i.b "s/^sbSynced=.*/sbSynced=\"$((now - 1000))\"/" "$root/var/local/emhttp/var.ini"; }
# The run goes on after the array stop began, or it was paused at 10:00 and cancelled at 13:00
array
plugin monitor
now=$(date +%s)
began "$((now - 1000))"
plugin stopping
ended=$((now + 600))
canceled "$ended"; same_run
plugin stopped
check "a check that an array stop cuts off ran until then, and like Unraid no speed is given for it" "$(history | cut -d'|' -f2-4,8,9)" "1600|0|-4|1600|1"
check "nor in the notification" "$(grep -c 'Average Speed Unavailable' "$root/notify.log")" 1
array
plugin monitor
var 0 500000 1796637600; sed -i.b 's/^sbSyncExit=.*/sbSyncExit="-4"/' "$root/var/local/emhttp/var.ini"; plugin monitor
canceled 1796648400; plugin monitor
check "one cancelled while it was paused ran until the pause" "$(history | cut -d'|' -f2-4,8,9)" "7200|0|-4|18000|1"
array
plugin monitor
now=$(date +%s)
began "$((now - 1000))"
plugin pause  # before Unraid shows its time
canceled "$((now + 5000))"; same_run
plugin monitor
check "also if the plugin paused it" "$(history | awk -F'|' '{ print ($2 >= 1000 && $2 < 1100), $9 }')" "1 1"

# Unraid shows the size of a parity check again when the rebuild is over
array
rebuild() { sed -i.b -e 's/^mdResyncAction=.*/mdResyncAction="recon D1"/' -e 's/^mdResyncSize=.*/mdResyncSize="600000"/' "$root/var/local/emhttp/var.ini"; }
rebuild
plugin monitor
var 0 0 1796639400
plugin monitor
check "the rebuild of a disk smaller than parity has its own size and speed" "$(history | cut -d'|' -f2,3,6,7)" "9000|68.3 KB/s|recon D1|600000"

array
setting parityTuningRestart 1
outside
plugin monitor
plugin stopping
canceled "$(date +%s)"
plugin stopped; plugin starting
did > /dev/null
plugin started
check "one continued outside its hours is paused, and the notification says why" "$(did | grep -i pause)" "nocheck PAUSE
Paused: Outside Increment Window | $half"

errors() { sed -i.b "s/^sbSyncErrs=.*/sbSyncErrs=\"$1\"/" "$root/var/local/emhttp/var.ini"; }  # Unraid counts from 0 again after a restart
for later in 0 3; do
  array
  setting parityTuningRestart 1
  plugin monitor
  errors 5
  plugin stopping
  plugin stopping
  canceled "$(date +%s)"
  errors 5
  plugin stopped; plugin starting; plugin started
  errors "$later"
  setting parityTuningHeat 1
  disk disk1 temp 42
  did > /dev/null
  plugin monitor
  check "a pause after an array restart counts the 5 errors from before it and the $later since" "$(did | sed -n 's/ | .*//; $p')" "Pause ($((5 + later)) errors)"
  disk disk1 temp 30
  plugin monitor
  : > "$root/syslog"
  plugin pause
  plugin resume
  check "the pause and the resume at the set hours are warnings that count them too" \
    "$(sed -nE 's/^Send notification: (Paused|Resumed).* (\([0-9]+ errors\)): .*\(type=(warning) .*/\1 \2 \3/p' "$root/syslog")" "Paused ($((5 + later)) errors) warning
Resumed ($((5 + later)) errors) warning"
  var 0 0 "$(($(date +%s) + 60))"
  sed -i.b "s/^sbSynced=.*/sbSynced=\"$(date +%s)\"/" "$root/var/local/emhttp/var.ini"
  errors "$later"
  : > "$root/notify.log"
  plugin monitor
  check "5 errors before an array restart and $later after it are $((5 + later))" "$(history | cut -d'|' -f5) $(grep -o '(. errors)' "$root/notify.log")" "$((5 + later)) ($((5 + later)) errors)"
done

# The check is nearly done when the array stops, and it finishes before the disks are stopped
array
setting parityTuningRestart 1
setting parityTuningShutdown 1
sed -i.b 's/^mdResyncCorr=.*/mdResyncCorr="1"/' "$root/var/local/emhttp/var.ini"
plugin monitor
ended=$(($(date +%s) - 1))  # Unraid shows it a moment later
plugin stopping
var 0 0 "$ended"
plugin stopped; plugin starting
did > /dev/null
plugin started
left=$(find "$flash" -name '*.restart' -o -name '*.progress' -o -name '*.shutdown' -o -name '*.scheduled')
check "a check that finished while the array was stopping is not continued, and the server stays on" "$(cat "$root/mdcmd.log")" ""
check "but it is reported" "$(cut -d'|' -f1 "$root/notify.log")" "Scheduled Correcting Parity-Check finished (0 errors) "
check "and listed with its own end" "$(history | cut -d'|' -f2,4,8,9)" "$((ended - 1796630400))|0|$((ended - 1796630400))|1"
check "and no trace of it is left that the next check could be taken for" "$left" ""

array
setting parityTuningRestart 1
rebuild
plugin monitor
var 0 500000 1796637600; rebuild; sed -i.b 's/^sbSyncExit=.*/sbSyncExit="-4"/' "$root/var/local/emhttp/var.ini"; plugin monitor
plugin stopping; plugin stopped; plugin starting
var 1000 1000 0; rebuild; sed -i.b 's/^sbSynced=.*/sbSynced="1796648400"/' "$root/var/local/emhttp/var.ini"
did > /dev/null
plugin started
check "a paused rebuild that Unraid began again has not finished" "$(grep check "$root/mdcmd.log" | head -2)" "nocheck
check NOCORRECT 1000000"

array
setting parityTuningRestart 1
plugin monitor
plugin stopping
var 0 0 0
plugin starting
did > /dev/null
plugin started
check "nor has a check whose server lost its power while it was stopping" "$(head -1 "$root/mdcmd.log")" "check NOCORRECT 1000000"

array
setting parityTuningRestart 1
plugin monitor
plugin stopping
canceled "$(date +%s)"
plugin stopped; plugin starting
did > /dev/null
chmod a-r "$flash/parity.check.tuning.progress"
plugin started > /dev/null
check "a check is continued even if the record of its progress cannot be read" "$(did)" "check NOCORRECT 1000000
Array operation restarted | $half"
check "and the plugin is done with the restart" "$(find "$flash" -name '*.restart')" ""
chmod a-r "$flash/parity.check.tuning.progress"
setting parityTuningHeat 1
disk disk1 temp 42; plugin monitor
disk disk1 temp 30; plugin monitor
check "it still pauses and resumes the check then" "$(did | grep -v ' | ')" "nocheck PAUSE
check resume"

array
echo "$older" > "$root/boot/config/parity-checks.log"
plugin monitor
var 0 0 1796639400
mkdir "$flash/parity.check.tuning.history.new"
plugin monitor > /dev/null
check "a history that cannot be written stays as it was" "$(history) $(grep -c finished "$root/notify.log")" "$older 1"
exit "$failed"
