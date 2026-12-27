#!/bin/bash
# Usage: pkg_build.sh YYYY.MM.DD[a]
# Writes archives/parity.check.tuning-<version>.txz, then sets version and sha256 in the manifest.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
name=parity.check.tuning
version=${1:-}
[[ "$version" =~ ^[0-9]{4}\.[0-9]{2}\.[0-9]{2}[a-z]?$ ]] || { echo "usage: pkg_build.sh YYYY.MM.DD[a]" >&2; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf -- "$stage" "$name.plg.new"' EXIT
git ls-files -z source | xargs -0 tar -cf - | tar -xf - -C "$stage"
# Unraid unpacks as root and keeps the archive's owners and modes, for the system folders on the path too
plugin="$stage/source/usr/local/emhttp/plugins/$name"
chmod -R u=rwX,go=rX "$stage/source"
chmod 755 "$plugin"/event/* "$plugin/$name.php" "$plugin/$name.mdcmd" "$plugin/$name.hooks.sh" "$plugin/parity.check.history.php"
case "$(tar --version)" in
  *"GNU tar"*) owner=(--owner=0 --group=0 --numeric-owner) ;;
  *) owner=(--uid 0 --gid 0 --uname root --gname root) ;;  # bsdtar (macOS)
esac
pkg="archives/$name-$version.txz"
(cd "$stage/source" && COPYFILE_DISABLE=1 tar "${owner[@]}" --no-xattrs -cJf "$stage/pkg.txz" usr)
sha256=$(sha256sum "$stage/pkg.txz" | cut -d' ' -f1)
sed -E -e "s|^(<!ENTITY version \")[^\"]*|\1$version|" -e "s|^(<!ENTITY sha256 \")[^\"]*|\1$sha256|" \
  -e '/^<!ENTITY md5 /d' "$name.plg" > "$name.plg.new"
mv -- "$stage/pkg.txz" "$pkg"
mv -- "$name.plg.new" "$name.plg"
echo "built $pkg, sha256 $sha256"
