#!/bin/bash
# The package the manifest names is there, is the one it has the checksum of, and holds the source as it is now.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
name=parity.check.tuning
failed=0
fail() { echo "FAIL $*"; failed=1; }
entity() { sed -nE "s|^<!ENTITY $1 \"([^\"]*)\">\$|\1|p" "$name.plg"; }
pkg="archives/$name-$(entity version).txz"
tmp=$(mktemp -d)
stage="$tmp/package"
mkdir "$stage"
trap 'rm -rf -- "$tmp"' EXIT

[ "$(sha256sum "$pkg" | cut -d' ' -f1)" = "$(entity sha256)" ] || fail "$pkg does not have the manifest's sha256"
tar -xf "$pkg" -C "$stage" || fail "$pkg does not unpack"
git ls-files -z source | xargs -0 tar -cf - | tar -xf - -C "$tmp"
diff -r "$tmp/source/usr" "$stage/usr" || fail "the package is not built from this source: run pkg_build.sh"

# Unraid gives these owners and modes to its own folders on the path, / included if it is listed
listing=$(tar --numeric-owner -tvf "$pkg")
grep -qE ' \./?$' <<<"$listing" && fail "the package lists the root folder"
awk '$1 ~ /^.....w|^........w/' <<<"$listing" | grep . && fail "writable by others than root"
grep -vE '^[^ ]+ +(0/0|0 +0 +0) ' <<<"$listing" | grep . && fail "not owned by root"
plugin="$stage/usr/local/emhttp/plugins/$name"
for f in "$plugin"/event/* "$plugin/$name.php" "$plugin/$name.hooks.sh" "$plugin/parity.check.history.php"; do
  [ -x "$f" ] || fail "${f#"$plugin"/} is not executable"
done
[ "$failed" = 0 ] && echo "ok   $pkg"
exit "$failed"
