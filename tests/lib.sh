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
    moved < "$source/${f##*/}" > "$f"
  done
  echo 'version="7.2.3"' > "$root/etc/unraid-version"
  # What the plugin uses of Unraid's own PHP
  touch "$plugins/dynamix/include/Wrappers.php"
  cat > "$root/usr/local/emhttp/webGui/include/Helpers.php" <<'PHP'
<?php
function parse_plugin_cfg($plugin) {
  $saved = PLUGINS_DIR . "/$plugin/$plugin.cfg";
  return array_replace(parse_ini_file(__DIR__ . "/../../plugins/$plugin/default.cfg"), is_file($saved) ? parse_ini_file($saved) : []);
}
function autov($file) { echo $file; }
PHP
  cat > "$root/usr/local/emhttp/webGui/include/Translations.php" <<'PHP'
<?php
function parse_plugin($name) {}
if (!function_exists('_')) { function _($text) { return $text; } }
PHP
}
