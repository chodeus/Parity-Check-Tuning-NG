#!/bin/bash
# Opens the plugin's PHP files as the web server does, and saves settings that its page would refuse.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
array
rm "$flash"/*
cat >> "$root/usr/local/emhttp/webGui/include/Helpers.php" <<'PHP'
<?php
function _var($array, $key, $default = '') { return $array[$key] ?? $default; }
function my_explode($separator, $text, $count) { return array_pad(explode($separator, $text, $count), $count, ''); }
PHP
sed -i.b '/^<?php$/{1!d;}' "$root/usr/local/emhttp/webGui/include/Helpers.php"
touch "$root/var/log/syslog"
tag='<i>x</i>'
{
  echo '2026 Dec  7 10:30:00|9000|113.8 MB/s|0|0|check P|1000000|9000|1|Scheduled Non-Correcting Parity-Check'
  echo "2026 Dec  8 10:30:00|9000|$tag|$tag|$tag|check P|1000000|9000|1|Scheduled $tag"
} > "$root/boot/config/parity-checks.log"
history=$(web "$plugin/parity.check.history.php")
check "the history page shows a check" "$(echo "$history" | grep -o '<td>Scheduled Non-Correcting.*' | sed 's/<[^>]*>/ /g; s/&nbsp;//g; s/  */ /g')" \
  " Scheduled Non-Correcting Parity-Check 2026-12-07, 10:30:00 (Monday) 1 GB 2 hr, 30 min 113.8 MB/s OK 0 2 hr, 30 min 1 "
check "and what its file holds as text" "$(echo "$history" | grep -c "$tag") $(echo "$history" | grep -o '&lt;i&gt;x&lt;/i&gt;' | wc -l | tr -d ' ')" "0 4"
sed -i.b "s/return str_replace(/if (\$text == 'Unavailable') \$text = \"N'existe pas\"; return str_replace(/" "$root/usr/local/emhttp/webGui/include/Translations.php"
echo '2026 Dec  9 10:30:00|9000|0|-4|0|check P|1000000|9000|1|Scheduled Non-Correcting Parity-Check' > "$root/boot/config/parity-checks.log"
check "a translation with an apostrophe stays as it is" "$(web "$plugin/parity.check.history.php" | grep -o 'N[^;<]*[;<]existe pas')" "N&apos;existe pas"
check "the syslog page opens" "$(web "$plugin/parity.check.entries.php" | grep -c 'No parity check entries')" 1
check "and none of this writes to the flash during a check" "$(ls "$flash")" ""

cat > "$root/open.php" <<PHP
<?php
\$argv = ['', 'cancel'];
require '$plugin/parity.check.tuning.php';
PHP
web "$root/open.php" > /dev/null
check "the plugin's script does nothing for the web server, whatever is asked" "$(did)$(ls "$flash")" ""
PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$root/open.php" > /dev/null
check "and does act on the command line" "$(did | head -1)" "nocheck cancel"

array
setting parityTuningFrequency 1
setting parityTuningResumeCustom '30 21 * * mon-fri'
setting parityTuningPauseCustom '*/15 7-9 1,15 Jan *'
plugin config
times() { sed -n "s#^\(.*\) $plugin/.* \"\(resume\|pause\)\".*#\2 \1#p" "$flash/parity.check.tuning.cron"; }
check "custom times go to cron, each with its own action" "$(times) $(did)" "resume 30 21 * * mon-fri
pause */15 7-9 1,15 Jan * "
setting parityTuningResumeCustom $' 30  21 *\t* mon-fri '
plugin config
check "also with more spaces or a tab, which cron takes" "$(times | head -1)$(did)" $'resume  30  21 *\t* mon-fri '
for wrong in "0 7 * * *
* * * * * reboot #" "0 7 * * * reboot #" "0 7 * *" "" "0 7 * * ;" "foo 7 * * *" "0 7 * * monday" "0 7- * * *"; do
  setting parityTuningPauseCustom '0 7 * * *'
  setting parityTuningResumeCustom "$wrong"
  plugin config
  check "but not '${wrong//$'\n'/ and }', and that is said" "$(grep -c 'reboot\|"resume"\|"pause"' "$flash/parity.check.tuning.cron") $(grep -c '"monitor"' "$flash/parity.check.tuning.cron") $(did)" \
    "0 1 Pause and Resume times not valid | Array operations will not be paused at set times until this is corrected in the settings"
done
setting parityTuningPauseCustom "foo 7 * * *"
setting parityTuningResumeCustom "0 21 * * *"
plugin config
check "a check that is paused now still has its resume when only the time to pause is wrong" "$(times) $(did | cut -d'|' -f1)" "resume 0 21 * * * Pause and Resume times not valid "
setting parityTuningFrequency 0
plugin config
check "a wrong custom time does not matter with daily hours" "$(grep -c '"resume"\|"pause"' "$flash/parity.check.tuning.cron") $(did)" "2 "
exit "$failed"
