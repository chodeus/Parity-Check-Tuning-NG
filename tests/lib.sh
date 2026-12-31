# shellcheck shell=bash disable=SC2034
# Sourced by the tests: check(), and server(), a temporary folder that stands in for / with the shipped plugin in it.
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source="$repo/source/usr/local/emhttp/plugins/parity.check.tuning"
failed=0
roots=()
trap 'rm -rf -- "${roots[@]}"' EXIT
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$3', got '$2'"; failed=1; fi; }

# A script with its system folders moved into $root
moved() { sed -E "s#/(usr/local|boot|etc|mnt|proc|sbin|tmp|var)/#$root&#g"; }

server() {
  root=$(mktemp -d)
  roots+=("$root")
  plugins="$root/usr/local/emhttp/plugins"
  plugin="$plugins/parity.check.tuning"
  flash="$root/boot/config/plugins/parity.check.tuning"
  mkdir -p "$plugins/dynamix/include" "$plugins/dynamix/scripts" "$root/usr/local/sbin" "$root/usr/local/emhttp/webGui/include" \
    "$root/var/log" "$root/etc" "$flash"
  cp -R "$source" "$plugins/"
  local f
  for f in "$plugin"/*.php "$plugin"/*.sh; do
    moved < "$source/${f##*/}" | sed -E -e 's#(sleep ?|time_sleep_until)\(#min(0, #' -e "s#syslog\(LOG_NOTICE, (.*)\);#file_put_contents('$root/syslog', \1 . \"\\n\", FILE_APPEND);#" > "$f"
  done
  # Runs of its own that it starts
  sed -i.b '1s|.*|#!/usr/bin/env -S php -d short_open_tag=1 -d date.timezone=UTC|' "$plugin/parity.check.tuning.php"
  chmod +x "$plugin/parity.check.tuning.php"
  echo 'version="7.2.3"' > "$root/etc/unraid-version"
  # What the plugin uses of Unraid's own PHP
  touch "$plugins/dynamix/include/Wrappers.php"
  cat > "$root/usr/local/emhttp/webGui/include/Helpers.php" <<'PHP'
<?php
function parse_plugin_cfg($plugin, $sections = false) {
  $files = array_filter([__DIR__ . "/../../plugins/$plugin/default.cfg", PLUGINS_DIR . "/$plugin/$plugin.cfg"], 'is_file');
  return array_replace_recursive([], ...array_map(function($file) use ($sections) { return parse_ini_file($file, $sections); }, array_values($files)));
}
function autov($file) { echo $file; }
function my_scale($value, &$unit, $decimals = 0) {
  for ($power = 0; $value >= 1000; $power++) $value /= 1000;
  $unit = ['B', 'KB', 'MB', 'GB', 'TB'][$power];
  return number_format($value, max(0, $decimals), '.', '');
}
PHP
  cat > "$root/usr/local/emhttp/webGui/include/Translations.php" <<'PHP'
<?php
function parse_plugin($name) {}
if (!function_exists('_')) { function _($text, $do = -1) { return str_replace("'", '&apos;', $text); } }
PHP
}

# A server with a scheduled parity check running, half done. Its mdcmd acts at once; it and notify keep a log
array() {
  server
  mkdir -p "$root/bin" "$root/var/run" "$root/var/local/emhttp" "$root/proc" "$root/tmp/appdata.backup" "$root/usr/local/emhttp/webGui/scripts" "$root/boot/config/plugins/dynamix"
  printf '[display]\nunit="C"\n[notify]\nsystem="1"\n[parity]\ncumulative="0"\n' > "$root/boot/config/plugins/dynamix/dynamix.cfg"
  echo 'DOCKER_ENABLED="no"' > "$root/boot/config/docker.cfg"
  printf '["%s"]\nname="%s"\nid="%s"\nstatus="DISK_OK"\ntemp="30"\nsize="1000000"\n' parity parity parity disk1 disk1 disk1 > "$root/var/local/emhttp/disks.ini"
  printf '["parity2"]\nname="parity2"\nid=""\nstatus="DISK_NP_DSBL"\ntemp="*"\nsize="0"\n' >> "$root/var/local/emhttp/disks.ini"
  var 1000 500000 0
  date > "$flash/parity.check.tuning.scheduled"
  date > "$flash/parity.check.tuning.increment"
  touch "$root/mdcmd.log" "$root/notify.log" "$root/var/local/emhttp/monitor.ini"
  cat > "$root/usr/local/sbin/mdcmd" <<SH
#!/bin/bash
until mkdir "$root/mdcmd.lock" 2>/dev/null; do :; done; trap 'rmdir "$root/mdcmd.lock"' EXIT  # one command at a time, as in Unraid
echo "\$*" >> "$root/mdcmd.log"
case "\$*" in
  "nocheck PAUSE") sed -i.b 's/^mdResync=.*/mdResync="0"/' "$root/var/local/emhttp/var.ini" ;;
  nocheck) sed -i.b -e 's/^mdResync=.*/mdResync="0"/' -e 's/^mdResyncPos=.*/mdResyncPos="0"/' "$root/var/local/emhttp/var.ini" ;;
  "check "*) sed -i.b -e 's/^mdResync=.*/mdResync="1000"/' -e 's/^mdResyncPos=.*/mdResyncPos="500000"/' "$root/var/local/emhttp/var.ini" ;;
esac
[ "\$*" != "check correct" ] || sed -i.b 's/^mdResyncCorr=.*/mdResyncCorr="1"/' "$root/var/local/emhttp/var.ini"
SH
  cp "$root/usr/local/sbin/mdcmd" "$root/bin/mdcmd"
  # Only the subject and the description: -s [TOWER] <subject> -d <description>
  cat > "$root/usr/local/emhttp/webGui/scripts/notify" <<SH
#!/bin/bash
while [ \$# -gt 0 ]; do case "\$1" in -s) s=\${2#* } ;; -d) d=\$2 ;; esac; shift 2; done
echo "\$s | \$d" >> "$root/notify.log"
SH
  printf '[display]\nhot="45"\nmax="55"\nhotssd="60"\nmaxssd="70"\n[notify]\nsystem="*/1 * * * *"\n[parity]\nmode="0"\nhour="0 0"\ndotm="1"\nmonth="1"\nday="0"\ncron=""\nwrite="NOCORRECT"\n' > "$plugins/dynamix/default.cfg"
  touch "$root/usr/local/emhttp/webGui/include/CustomMerge.php"
  # shellcheck disable=SC2016
  echo '<?php function get_nvme_info($device, $info) { return [70, 80]; }' > "$plugins/dynamix/include/Wrappers.php"
  mkdir "$root/sbin"
  printf '#!/bin/bash\necho "shutdown $*" >> "%s"\n' "$root/mdcmd.log" > "$root/sbin/shutdown"
  printf '#!/bin/bash\n' > "$root/usr/local/sbin/update_cron"
  # shellcheck disable=SC2016
  printf '#!/bin/bash\ngrep -E -- "$2" "%s" 2>/dev/null\n' "$root/processes" > "$root/bin/pgrep"
  chmod +x "$root"/sbin/* "$root"/usr/local/sbin/* "$root"/bin/* "$root/usr/local/emhttp/webGui/scripts/notify"
}
var() {  # mdResync, mdResyncPos, sbSynced2; the operation began on 2026 Dec 7 at 08:00 UTC
  printf '%s\n' 'NAME="Tower"' 'mdState="STARTED"' 'mdResyncAction="check P"' 'mdResyncSize="1000000"' 'mdResyncCorr="0"' 'startMode="Normal"' \
    'sbSyncErrs="0"' 'sbSyncExit="0"' 'sbSynced="1796630400"' "mdResync=\"$1\"" "mdResyncPos=\"$2\"" "sbSynced2=\"$3\"" > "$root/var/local/emhttp/var.ini"
}
mover_starts() { echo 4242 > "$root/var/run/mover.pid"; mkdir -p "$root/proc/4242"; printf '%s\0' "$@" > "$root/proc/4242/cmdline"; }
mover_ends() { rm -r "$root/var/run/mover.pid" "$root/proc/4242"; }
unraid_parity() { printf '%s="%s"\n' "$@" >> "$root/boot/config/plugins/dynamix/dynamix.cfg"; }  # name, value, ... as on Unraid's Scheduler page
setting() { echo "$1=\"$2\"" >> "$flash/parity.check.tuning.cfg"; }
plugin() { PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$plugin/parity.check.tuning.php" "$@" 2>&1; }
# A file of the plugin as the web server runs it when its address is opened
web() { PATH="$root/bin:$PATH" php-cgi -q -d opcache.enable=0 -d disable_functions=_ -d short_open_tag=1 -d date.timezone=UTC "$1" 2>&1; }
parity_check() { ln -sf "$plugin/parity.check.tuning.php" "$root/bin/parity.check"; PATH="$root/bin:$PATH" php -d short_open_tag=1 -d date.timezone=UTC "$root/bin/parity.check" "$@" 2>&1; }
# What the plugin did since the last call: the commands it gave Unraid, then the notifications it sent
did() { cat "$root/mdcmd.log" "$root/notify.log"; : > "$root/mdcmd.log"; : > "$root/notify.log"; }
half='Scheduled Non-Correcting Parity-Check (50.0% completed)'
disk() { sed -i.b "/^\\[\"$1\"\\]/,/^size/s/^$2=.*/$2=\"$3\"/" "$root/var/local/emhttp/disks.ini"; }  # name, field, value
idle() { var 0 0 1796639400; }
canceled() { var 0 0 "$1"; sed -i.b 's/^sbSyncExit=.*/sbSyncExit="-4"/' "$root/var/local/emhttp/var.ini"; }  # when
hours() { setting parityTuningResumeHour "$1"; setting parityTuningResumeMinute 0; setting parityTuningPauseHour "$2"; setting parityTuningPauseMinute 0; }
hour() { echo $(((10#$(TZ=UTC date +%H) + $1) % 24)); }
inside() { hours "$(hour 23)" "$(hour 2)"; }
outside() { rm -f "$flash/parity.check.tuning.increment"; hours 0 0; }
# Something that goes on each second that the plugin waits for the end of an operation
while_waiting_for_end() {
  { declare -p root; declare -f var idle canceled; echo "$1"; } > "$root/second.sh"
  # shellcheck disable=SC2016
  sed -i.b '/for (\$wait = /{n;s#min(0, 1)#exec("bash '"$root"'/second.sh")#;}' "$plugin/parity.check.tuning.php"
  grep -q second.sh "$plugin/parity.check.tuning.php" || { echo "FAIL nothing goes on while it waits for the end"; failed=1; }
}
# Something that goes on while the plugin waits, instead of the wait
during_waits() {
  { declare -p root; echo "$1"; } > "$root/wait.sh"
  # shellcheck disable=SC2016
  sed -i.b 's#min(0, \$delay)#exec("bash '"$root"'/wait.sh")#' "$plugin/parity.check.tuning.helpers.php"
  grep -q wait.sh "$plugin/parity.check.tuning.helpers.php" || { echo "FAIL nothing goes on during the waits"; failed=1; }
}
