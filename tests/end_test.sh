#!/bin/bash
# The end of a check: Unraid looks every minute and would send its own notification, so the plugin has to see it first.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
monitor_ini() { cat "$root/var/local/emhttp/monitor.ini" 2>/dev/null; }
messages() { did | cut -d'|' -f1 | sed 's/ *$//'; }
speed() { printf 'mdResyncDb="%s"\nmdResyncDt="10"\n' $(($1 * 10)) >> "$root/var/local/emhttp/var.ini"; }  # KB/s
# A check that the plugin knows, at this place and speed; Unraid has sent its own message about the start
running() {
  # It waits until the next monitor at most, so not just before one
  while [ $((10#$(TZ=UTC date +%M) % 6 * 60 + 10#$(date +%S))) -ge 345 ]; do sleep 1; done
  array
  history="$root/boot/config/parity-checks.log"
  plugin updatecron
  plugin monitor
  var 1000 "$1" 0
  speed "$2"
  printf '[array]\nparity="Parity check"\n' > "$root/var/local/emhttp/monitor.ini"
  did > /dev/null
}
seconds() { while_waiting_for_end "echo x >> $root/seconds; [ \$(wc -l < $root/seconds) != 3 ] || { $1; }"; }
waited() { [ ! -e "$root/seconds" ] || wc -l < "$root/seconds" | tr -d ' '; }
markers() { find "$flash" -name "*.$1" | wc -l | tr -d ' '; }
settle() { for _ in $(seq 100); do [ ! -s "$root/notify.log" ] || break; sleep 0.1; done; sleep 0.3; }
finished='Scheduled Non-Correcting Parity-Check finished (0 errors)'

running 999000 1000
seconds 'idle'
mkdir "$root/var/tmp"
touch "$root/var/tmp/stamps.ini" "$root/var/tmp/resync.ini"
echo "cp '$root/var/local/emhttp/monitor.ini' '$root/while_sending' 2>/dev/null || touch '$root/while_sending'" >> "$root/usr/local/emhttp/webGui/scripts/notify"
plugin monitor
settle
check "a check that ends between two monitors is reported at once" "$(waited) $(messages)" "3 $finished"
check "and before that, Unraid has nothing left to report" "$(cat "$root/while_sending")$(monitor_ini)" ""
check "its line is in the history, once" "$(grep -c '|check P|' "$history")" 1
check "and the times that Unraid kept for it are gone, or it takes them for the next check" "$(ls "$root/var/tmp")" ""
plugin monitor
check "the next monitor does not report it again" "$(messages)" ""

running 999000 1000
setting parityTuningShutdown 1
date > "$flash/parity.check.tuning.shutdown"
seconds "idle; printf 'parityTuningShutdown=\"0\"\nparityTuningPauseHour=\"4\"\n' >> $flash/parity.check.tuning.cfg"
plugin waitforend
check "settings saved while it waits count: no shutdown" "$(did | cut -d'|' -f1 | sed 's/ *$//')" "$finished
Shutdown aborted"
check "and the new hour to pause" "$(sed -n 's/^\([^/]*\) .*"pause".*/\1/p' "$flash/parity.check.tuning.cron")" "30 4 * * *"

running 999000 1000
setting parityTuningShutdown 1
date > "$flash/parity.check.tuning.shutdown"
idle
# Sending takes so long that the next monitor runs meanwhile
echo "[ -e '$root/again' ] || { touch '$root/again'; '$plugin/parity.check.tuning.php' monitor; }" >> "$root/usr/local/emhttp/webGui/scripts/notify"
plugin waitforend
check "a shutdown that was asked for comes, also if the next monitor tidies up meanwhile" "$(did)" "shutdown -h -P now
$finished | Elapsed Time 2 hr, 30 min, Runtime 2 hr, 30 min, Increments 1, Average Speed 113.8 KB/s
Array shutdown | Array operation completed"

running 999000 1000
sed -i.b "s/return str_replace(/if (\$text == 'normal') return 'normaal'; return str_replace(/" "$root/usr/local/emhttp/webGui/include/Translations.php"
sed -i.b "2s#^#echo \"\$*\" > '$root/sent'\n#" "$root/usr/local/emhttp/webGui/scripts/notify"
idle
PATH="$root/bin:$PATH" php -d disable_functions=_ -d short_open_tag=1 -d date.timezone=UTC "$plugin/parity.check.tuning.php" waitforend
check "in another language Unraid still gets the level by the name it knows" "$(grep -o -- '-i [a-z]*' "$root/sent")" "-i normal"

# A run of Unraid's monitor that began before the end, as cron shows it, writes its file when it is done
unraid_monitor_runs() {
  running 999000 1000
  printf '%s\n' '/bin/sh -c /usr/local/emhttp/plugins/dynamix/scripts/monitor &> /dev/null' \
    '/usr/bin/php -q /usr/local/emhttp/plugins/dynamix/scripts/monitor' > "$root/processes"
  cp "$root/var/local/emhttp/monitor.ini" "$root/read"
  cat >> "$root/bin/pgrep" <<SH
echo x >> "$root/looks"
[ "\$(wc -l < "$root/looks")" -ne "$1" ] || { cp "$root/read" "$root/var/local/emhttp/monitor.ini"; rm "$root/processes"; }
SH
  idle
  plugin waitforend
  [ ! -e "$root/processes" ] || cp "$root/read" "$root/var/local/emhttp/monitor.ini"
}
unraid_monitor_runs 3
check "a run of Unraid's monitor at that moment leaves it nothing to report either" "$(messages) $(monitor_ini)" "$finished "
unraid_monitor_runs 1000
check "and one that hangs keeps the message back for 20 seconds at most" "$(messages) $(wc -l < "$root/looks" | tr -d ' ')" "$finished 20"

# Two runs of the plugin see the end at the same time: the other one has just taken the progress file
running 999000 1000
idle
echo "mv '$flash/parity.check.tuning.progress' '$flash/parity.check.tuning.progress.save'" > "$root/taken.sh"
sed -i.b "s#^function parityTuningProgressSave() {#& exec('bash $root/taken.sh');#" "$plugin/parity.check.tuning.php"
plugin waitforend
check "the second of two runs that see the end leaves the records to the first" "$(messages) $(markers progress.save)" " 1"

for start in resume started; do
  running 999000 1000
  seconds 'idle'
  speed 100000  # Unraid's place after either is half way
  if [ $start = resume ]; then inside; var 0 500000 1796639400; speed 100000; fi
  if [ $start = started ]; then inside; setting parityTuningRestart 1; plugin stopping; canceled 1796639400; for event in stopped starting array_started; do plugin $event; done; did > /dev/null; speed 100000; fi
  plugin $start
  settle; sleep 1
  check "a last part that begins with '$start' is waited for as well" "$(waited) $(messages | grep finished)" "3 $finished"
done

running 999000 1000
setting parityProblemEndSector 2000000
date > "$flash/parity.check.tuning.partial"
seconds 'idle'
plugin monitor
sleep 1
check "the end of a partial check is the monitor's, which sends another message" "$(waited)$(messages)" ""

running 500000 1
seconds 'idle'
plugin monitor
sleep 1
check "far from the end nothing waits for it" "$(waited)$(messages)" ""

running 999000 1000
sed -i.b '/^mdResyncD/d' "$root/var/local/emhttp/var.ini"
plugin monitor
idle
check "without a speed the message is still Unraid's until the next monitor" "$(monitor_ini | grep -c parity)" 1
plugin monitor
check "which then sends the plugin's" "$(messages) $(monitor_ini)" "$finished "

for code in 0 -4; do  # what Unraid gives as the result of the run that was paused
  running 999000 1000
  seconds "var 0 999000 1796639400; sed -i.b 's/^sbSyncExit=.*/sbSyncExit=\"$code\"/' '$root/var/local/emhttp/var.ini'"
  plugin waitforend
  check "a pause while it waits is not the end (result $code)" "$(waited) $(messages) $(monitor_ini | grep -c parity) $(markers progress) $(markers scheduled)" "3  1 1 1"
done

running 999000 1000
seconds 'canceled 1796639400'
plugin waitforend
check "nor is a cancel, which the next monitor reports" "$(waited) $(messages) $(markers progress)" "3  1"
plugin monitor
check "as such" "$(messages)" "Scheduled Non-Correcting Parity-Check canceled (0 errors)"

running 999000 1000
# shellcheck disable=SC2016
seconds 'idle; sed -i.b s/^mdState=.*/mdState=\"STOPPED\"/ "$root/var/local/emhttp/var.ini"'
plugin waitforend
check "nor is the end of a check that stopped with the array" "$(waited) $(messages) $(markers progress)" "3  1"

running 999000 1000
plugin waitforend
check "a check that still runs when the next monitor is due is left to that one" "$(messages) $(markers progress) $(markers scheduled)" " 1 1"

running 999000 1000
idle
date > "$flash/parity.check.tuning.restart"
plugin waitforend
check "a check that is to go on after the array start keeps its files" "$(messages) $(markers progress) $(markers restart)" " 1 1"

# The array's own schedule: mdcmd tells the plugin of the check before Unraid has started it
array
rm "$flash"/*.scheduled
idle
setting parityTuningHeat 1
plugin updatecron
interval() { sed -n 's/^\(\*[^ ]*\) .*"monitor".*/\1/p' "$flash/parity.check.tuning.cron"; }
check "between checks the temperatures are looked at every 7 minutes" "$(interval)" "*/7"
plugin mdcmd crond check
var 1000 1000 0
plugin monitor
check "a scheduled check has the more frequent monitor from its first one on" "$(interval)" "*/6"
exit "$failed"
