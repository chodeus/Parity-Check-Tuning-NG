#!/bin/bash
# Builds a release in a copy of the repo: the manifest must name that package, and the package must hold the source.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
name=parity.check.tuning
version=2026.12.27.1
failed=0
fail() { echo "FAIL $*"; failed=1; }
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/repo" "$tmp/stage"
git ls-files -z | xargs -0 tar -cf - | tar -xf - -C "$tmp/repo"
git -C "$tmp/repo" init -q && git -C "$tmp/repo" add -f .

for args in "--version 2026.12.27a --branch beta" "--version $version" "--branch beta" "--version $version --branch beta --out" "--version $version --branch ../x"; do
  read -ra words <<<"$args"
  "$tmp/repo/pkg_build.sh" "${words[@]}" 2>/dev/null && fail "pkg_build.sh accepts $args"
done
git -C "$tmp/repo" diff --quiet || fail "a refused build changes the manifest"

"$tmp/repo/pkg_build.sh" --version "$version.0261227120000" --branch beta --out "$tmp/test-build" >/dev/null || fail "pkg_build.sh refuses a test build's version"
[ -f "$tmp/test-build/$name-$version.0261227120000.txz" ] || fail "--out is not where the package goes"
"$tmp/repo/pkg_build.sh" --version "$version" --branch testing >/dev/null || fail "pkg_build.sh fails"
pkg=$(cd "$tmp/repo" && echo dist/*)
manifest() { xmllint --noent --xpath "string($1)" "$tmp/repo/$name.plg"; }
file="//FILE[contains(@Name, '.txz')]"
[ "$(manifest "$file/URL")" = "https://github.com/chodeus/Parity-Check-Tuning-NG/releases/download/v$version/${pkg#dist/}" ] || fail "the manifest downloads $(manifest "$file/URL"), not $pkg"
[ "$(manifest "$file/MD5")" = "$(md5sum "$tmp/repo/$pkg" | cut -d' ' -f1)" ] || fail "the manifest has another md5 than $pkg"
[ "$(manifest /PLUGIN/@pluginURL)" = "https://raw.githubusercontent.com/chodeus/Parity-Check-Tuning-NG/testing/$name.plg" ] || fail "updates come from $(manifest /PLUGIN/@pluginURL)"

tar -xf "$tmp/repo/$pkg" -C "$tmp/stage" || fail "$pkg does not unpack"
cmp "$tmp/repo/LICENSE" "$tmp/stage/usr/local/emhttp/plugins/$name/LICENSE" || fail "the package comes without its licence"
diff -r -x LICENSE "$tmp/repo/source/usr" "$tmp/stage/usr" || fail "the package differs from the source"
# Unraid gives these owners and modes to its own folders on the path, / included if it is listed
listing=$(tar --numeric-owner -tvf "$tmp/repo/$pkg")
grep -qE ' \./?$' <<<"$listing" && fail "the package lists the root folder"
awk '$1 ~ /^.....w|^........w/' <<<"$listing" | grep . && fail "writable by others than root"
grep -vE '^[^ ]+ +(0/0|0 +0 +0) ' <<<"$listing" | grep . && fail "not owned by root"
plugin="$tmp/stage/usr/local/emhttp/plugins/$name"
for f in "$plugin"/event/* "$plugin/$name.php" "$plugin/$name.hooks.sh" "$plugin/parity.check.history.php"; do
  [ -x "$f" ] || fail "${f#"$plugin"/} is not executable"
done
[ "$failed" = 0 ] && echo "ok   $pkg"
exit "$failed"
