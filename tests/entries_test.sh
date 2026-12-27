#!/bin/bash
# Runs the shipped popup page that lists the syslog's parity check lines.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
server
cat > "$root/var/log/syslog" <<'LOG'
Dec 27 10:00:00 Tower kernel: md: recovery thread: P incorrect, sector=432
Dec 27 10:00:01 Tower kernel: eth0: link up
Dec 27 10:00:02 Tower app: kernel: md: recovery thread: <script>alert(1)</script>
LOG
check "the popup lists the parity check lines, a script in one of them as text" \
  "$(php -d short_open_tag=1 "$plugin/parity.check.entries.php" 2>&1 | grep '^<tr>')" \
  '<tr><td>Dec 27 10:00:00 Tower kernel: md: recovery thread: P incorrect, sector=432</td></tr><tr><td>Dec 27 10:00:02 Tower app: kernel: md: recovery thread: &lt;script&gt;alert(1)&lt;/script&gt;</td></tr></tbody></table>'
echo "Dec 27 10:00:03 Tower Parity Check Tuning NG: TESTING: ... fgrep 'kernel: md: recovery thread: '" > "$root/var/log/syslog"
check "a log line of the plugin itself is none of them, and it says there are none" \
  "$(php -d short_open_tag=1 "$plugin/parity.check.entries.php" 2>&1 | grep -o '<td.*</td>' | sed 's/<[^>]*>//g')" "No parity check entries found in syslog!"
exit "$failed"
