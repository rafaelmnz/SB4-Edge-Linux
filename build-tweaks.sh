#!/bin/sh
# Builds out/sb4edge-tweaks_<version>_arm64.deb: every file in package/ at its install path, plus the USB-C helper
# (built by ./build.sh usbc) and the maintainer scripts in debian-tweaks/. Needs only dpkg-deb, no Docker.
#   ./build-tweaks.sh
#   USBC=/path/to/sb4edge-usbc ./build-tweaks.sh     (another build of the USB-C helper)
# Install:  sudo apt install ./out/sb4edge-tweaks_*_arm64.deb   (keeps your edits to /etc files)
set -eu
cd "$(dirname "$0")"
USBC=${USBC:-out/sb4edge-usbc}
[ -f "$USBC" ] || { echo "missing $USBC: run ./build.sh usbc first, or set USBC="; exit 1; }

# Version: commit time of the last change to the package, so later builds always sort higher.
V=0.$(git log -1 --format=%cd --date=format:%Y%m%d.%H%M -- package debian-tweaks build-tweaks.sh)
git diff --quiet HEAD -- package debian-tweaks build-tweaks.sh || V="$V+dirty"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/root
mkdir -p "$R"
cp -a package/. "$R/"
install -Dm755 "$USBC" "$R/usr/lib/sb4edge/sb4edge-usbc"
strip --strip-unneeded "$R/usr/lib/sb4edge/sb4edge-usbc" 2>/dev/null || true
install -Dm644 -t "$R/usr/share/sb4edge/tweaks" debian-tweaks/units debian-tweaks/legacy-paths
install -Dm644 debian-tweaks/copyright "$R/usr/share/doc/sb4edge-tweaks/copyright"
install -Dm644 debian-tweaks/lintian-overrides "$R/usr/share/lintian/overrides/sb4edge-tweaks"
{
	printf 'sb4edge-tweaks (%s) unstable; urgency=medium\n\n' "$V"
	printf '  * Built from SB4-Edge-Linux commit %s.\n\n' "$(git rev-parse --short HEAD)"
	printf ' -- %s  %s\n' "$(sed -n 's/^Maintainer: //p' debian-tweaks/control.in)" "$(date -R)"
} | gzip -9n > "$T/changelog.gz"
install -Dm644 "$T/changelog.gz" "$R/usr/share/doc/sb4edge-tweaks/changelog.gz"
find "$R" -type d -exec chmod 755 {} +
find "$R" -type f ! -perm -u+x -exec chmod 644 {} +
find "$R" -type f -perm -u+x -exec chmod 755 {} +

mkdir -p "$R/DEBIAN"
for s in preinst postinst prerm postrm; do install -m755 "debian-tweaks/$s" "$R/DEBIAN/$s"; done
# Everything under /etc is a conffile: dpkg keeps your changes on upgrade.
(cd "$R" && find etc -type f | sed 's#^#/#' | sort) > "$R/DEBIAN/conffiles"
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
sed -e "s/@VERSION@/$V/" -e "s/@SIZE@/$size/" debian-tweaks/control.in > "$R/DEBIAN/control"

mkdir -p out
O=out/sb4edge-tweaks_${V}_arm64.deb
dpkg-deb --root-owner-group -Zxz --build "$R" "$O" >/dev/null
echo "$O"
