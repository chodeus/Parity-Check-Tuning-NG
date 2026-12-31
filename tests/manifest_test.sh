#!/bin/bash
# Runs the manifest's own steps in the order Unraid does. Stand-ins: Slackware's package tools, which unpack or skip as the real ones do.
set -uo pipefail
# shellcheck source=tests/lib.sh
. "$(dirname "$0")/lib.sh"
name=parity.check.tuning
version=2026.12.27.1
manifest() { sed -E "s|^(<!ENTITY version \")[^\"]*|\1$version|" "$repo/$name.plg" | xmllint --noent --xpath "string($1)" -; }
[ "$(manifest /PLUGIN/@version)" = "$version" ] || { echo "FAIL the manifest cannot be read"; exit 1; }
step() { manifest "//FILE[$1]/INLINE" | moved > "$root/step.sh"; PATH="$root/bin:$PATH" bash "$root/step.sh" > "$root/step.log" 2>&1; }
install() {
  local unpack
  read -ra unpack <<<"$(manifest "//FILE[contains(@Name, '.txz')]/@Run")"
  mkdir -p "$flash" && touch "$flash/$name-$version.txz"
  PATH="$root/bin:$PATH" "${unpack[@]}" "$flash/$name-$version.txz" && step "INLINE and not(@Method)"
}
remove() { step "@Method='remove'"; }
says() { if grep -qF -- "$1" "$root/step.log"; then echo yes; else echo no; fi; }
waiting() { if [ -e "$flash/$name.waiting" ]; then echo yes; else echo no; fi; }
records() { (cd "$root/var/log/packages" && echo *); }
mdcmd() { if grep -q "$name.php" "$root/usr/local/sbin/mdcmd"; then echo plugin; else cat "$root/usr/local/sbin/mdcmd"; fi; }

server
mkdir -p "$root/bin" "$root/var/log/packages" "$root/usr/local/bin"
sed -i.b '1s|.*|#!/usr/bin/env php|' "$plugin/$name.php" && rm "$plugin/$name.php.b" && chmod +x "$plugin/$name.php"
mv "$plugin" "$root/package"
echo "Unraid's mdcmd" > "$root/usr/local/sbin/mdcmd"
echo "Unraid's history script" > "$plugins/dynamix/scripts/parity_history"
printf '#!/bin/bash\n' > "$root/usr/local/sbin/update_cron"
cat > "$root/bin/upgradepkg" <<SH
#!/bin/bash
for pkg; do :; done
record="$root/var/log/packages/\$(basename "\$pkg" .txz)"
if [ -e "\$record" ] && [[ " \$* " != *" --reinstall "* ]]; then echo "Skipping package"; exit 0; fi
mkdir -p "$plugin" && cp -R "$root/package/." "$plugin/" && touch "\$record"
SH
cat > "$root/bin/removepkg" <<SH
#!/bin/bash
for pkg; do rm "$root/var/log/packages/\$pkg" || exit 1; done
SH
chmod +x "$root"/bin/* "$root/usr/local/sbin/update_cron"

# The original is installed: its package on the flash drive and its record
touch "$flash/$name-2026.04.24.txz" "$root/var/log/packages/$name-2026.04.24" "$root/var/log/packages/another-1.0"
mkdir "$plugin"
echo 'parityTuningHotAction="kept"' > "$flash/$name.cfg"
echo 2026.04.24 > "$plugin/$name.version"
touch "$flash/$name.mover" "$plugin/Parity.check.refresh.page" "$plugin/Parity.check.entries.php"
install
check "installing over the original succeeds" "$?" 0
check "and puts the plugin's mdcmd in place" "$(mdcmd)" plugin
check "and keeps the settings" "$(grep -c kept "$flash/$name.cfg")" 1
check "and leaves only this version's package on the flash drive" "$(cd "$flash" && echo *.txz)" "$name-$version.txz"
check "and a check that the original paused for mover will resume" "$(waiting)" yes
check "and the original's files that this plugin does not have are gone" "$(cd "$plugin" && find . -name 'Parity.check.*' | sort | tr '\n' ' ')" "./Parity.check.problems.page ./Parity.check.tuning.page "
check "and the text says installed, not updated" "$(says 'Parity Check Tuning NG — Installed')" yes
check "and names chodeus as the maintainer, and credits the original's author" "$(grep -E 'chodeus$|Dave Walker' "$root/step.log")" "  Maintained by: chodeus
  Credits: Dave Walker (itimpi), author of Parity Check Tuning"
rm "$flash/$name.waiting"
version=2026.12.27.2
install
check "installing over an earlier version of this plugin says updated" "$(says 'Parity Check Tuning NG — Updated')$(says "Version: $version")" yesyes
check "and leaves only the new version's package on the flash drive" "$(cd "$flash" && echo *.txz)" "$name-$version.txz"
rm -r "$plugin"
touch "$flash/$name.stopping"
install
check "but later installs do not take a check paused by hand for one of those" "$(waiting)" no
check "installing the same version again unpacks it again" "$([ -x "$plugin/$name.php" ] && echo yes)" yes
touch "$root/boot/config/forcesync"
"$plugin/$name.php" starting > /dev/null 2>&1
check "the one at a boot does not take an array that could not be stopped for a crash" "$(grep -c 'Unable to stop array' "$root/syslog")" 1

remove
check "uninstalling succeeds" "$?" 0
check "and puts Unraid's mdcmd back" "$(mdcmd)" "Unraid's mdcmd"
check "and Unraid's history script" "$(cat "$plugins/dynamix/scripts/parity_history")" "Unraid's history script"
check "and leaves no record that would stop any version from being unpacked later" "$(records)" "another-1.0"
check "and no files or settings" "$(ls -d "$plugin" "$flash" "$root/usr/local/bin/parity.check" 2>/dev/null)" ""

install
check "a first install says installed" "$(says 'Parity Check Tuning NG — Installed')" yes
check "and its settings are the defaults" "$(cmp "$plugin/default.cfg" "$flash/$name.cfg" && echo same)" same
exit "$failed"
