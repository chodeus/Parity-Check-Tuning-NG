#!/bin/bash
# Usage: pkg_build.sh --version YYYY.MM.DD[.N] --branch beta|main [--out DIR]
# Test builds add their build time to the version: YYYY.MM.DD.N.0<time>
# Writes <out>/parity.check.tuning-<version>.txz (dist/ by default), then sets version, md5 and the update branch in the manifest.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
name=parity.check.tuning
version="" branch="" out=dist
while [ $# -gt 1 ]; do
  case "$1" in
    --version) version=$2 ;;
    --branch) branch=$2 ;;
    --out) out=$2 ;;
    *) break ;;
  esac
  shift 2
done
[ $# -eq 0 ] && [[ "$version" =~ ^[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)*$ ]] && [[ "$branch" =~ ^[A-Za-z0-9._-]+$ ]] || {
  echo "usage: pkg_build.sh --version YYYY.MM.DD[.N] --branch beta|main [--out DIR]" >&2
  exit 1
}

stage=$(mktemp -d)
trap 'rm -rf -- "$stage" "$name.plg.new"' EXIT
git ls-files -z source | xargs -0 tar -cf - | tar -xf - -C "$stage"
# Unraid unpacks as root and keeps the archive's owners and modes, for the system folders on the path too
plugin="$stage/source/usr/local/emhttp/plugins/$name"
cp LICENSE "$plugin/"
chmod -R u=rwX,go=rX "$stage/source"
chmod 755 "$plugin"/event/* "$plugin/$name.php" "$plugin/$name.mdcmd" "$plugin/$name.hooks.sh" "$plugin/parity.check.history.php"
case "$(tar --version)" in
  *"GNU tar"*) owner=(--owner=0 --group=0 --numeric-owner) ;;
  *) owner=(--uid 0 --gid 0 --uname root --gname root) ;;  # bsdtar (macOS)
esac
pkg="$out/$name-$version.txz"
(cd "$stage/source" && COPYFILE_DISABLE=1 tar "${owner[@]}" --no-xattrs -cJf "$stage/pkg.txz" usr)
md5=$(md5sum "$stage/pkg.txz" | cut -d' ' -f1)
sed -E -e "s|^(<!ENTITY version \")[^\"]*|\1$version|" -e "s|^(<!ENTITY md5 \")[^\"]*|\1$md5|" \
  -e "s|^(<!ENTITY pluginURL \".*/)[^/]+(/&plugin;\.plg\">)$|\1$branch\2|" "$name.plg" > "$name.plg.new"
mkdir -p -- "$out"
mv -- "$stage/pkg.txz" "$pkg"
mv -- "$name.plg.new" "$name.plg"
echo "built $pkg for $branch, md5 $md5"
