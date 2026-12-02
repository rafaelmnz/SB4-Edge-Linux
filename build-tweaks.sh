#!/bin/sh
# Builds the two system-tweak packages (no Docker needed, only dpkg-deb; ./build.sh tweaks runs it in the container):
#   out/sb4edge-tweaks_<version>_arm64.deb          package/ + the USB-C helper + the GNOME extensions
#                                                   (overlay/gnome/extensions/*.zip), maintainer scripts in debian-tweaks/
#   out/sb4edge-tweaks-standard_<version>_all.deb   package-standard/ (fingerprint and camera, for the extended install,
#                                                   where the rebuilt libfprint and libcamera are), scripts in
#                                                   debian-tweaks-standard/
#   ./build-tweaks.sh
#   USBC=/path/to/sb4edge-usbc ./build-tweaks.sh     (another build of the USB-C helper)
# Install:  sudo apt install ./out/sb4edge-tweaks_*_arm64.deb [./out/sb4edge-tweaks-standard_*_all.deb]
set -eu
cd "$(dirname "$0")"
USBC=${USBC:-out/sb4edge-usbc}
[ -f "$USBC" ] || { echo "missing $USBC: run ./build.sh usbc first, or set USBC="; exit 1; }
SRCS="package package-standard debian-tweaks debian-tweaks-standard build-tweaks.sh overlay/gnome/extensions"

# Version: commit time of the last change to what goes in the packages, so later builds always sort higher.
V=0.$(git log -1 --format=%cd --date=format:%Y%m%d.%H%M -- $SRCS)
git diff --quiet HEAD -- $SRCS || V="$V+dirty"
MAINT=$(sed -n 's/^Maintainer: //p' debian-tweaks/control.in)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p out
# Only the packages of this build in out/ (remaster.sh and the updater take exactly one of each).
rm -f out/sb4edge-tweaks_*.deb out/sb4edge-tweaks-standard_*.deb

# build <name> <arch> <tree> <metadir>: finishes the tree in <tree> (already filled) and builds the package.
build() {
	name=$1 arch=$2 R=$3 M=$4
	install -Dm644 debian-tweaks/copyright "$R/usr/share/doc/$name/copyright"
	[ ! -f "$M/lintian-overrides" ] || install -Dm644 "$M/lintian-overrides" "$R/usr/share/lintian/overrides/$name"
	{
		printf '%s (%s) unstable; urgency=medium\n\n' "$name" "$V"
		printf '  * Built from SB4-Edge-Linux commit %s.\n\n' "$(git rev-parse --short HEAD)"
		printf ' -- %s  %s\n' "$MAINT" "$(date -R)"
	} | gzip -9n > "$T/changelog.gz"
	install -Dm644 "$T/changelog.gz" "$R/usr/share/doc/$name/changelog.gz"
	find "$R" -type d -exec chmod 755 {} +
	find "$R" -type f ! -perm -u+x -exec chmod 644 {} +
	find "$R" -type f -perm -u+x -exec chmod 755 {} +
	mkdir -p "$R/DEBIAN"
	for s in preinst postinst prerm postrm; do
		[ -f "$M/$s" ] || continue
		sed "s/@EXTENSIONS@/$EXTS/g" "$M/$s" > "$R/DEBIAN/$s"; chmod 755 "$R/DEBIAN/$s"
	done
	# Everything under /etc is a conffile: dpkg keeps your changes on upgrade.
	(cd "$R" && find etc -type f 2>/dev/null | sed 's#^#/#' | sort) > "$R/DEBIAN/conffiles"
	[ -s "$R/DEBIAN/conffiles" ] || rm -f "$R/DEBIAN/conffiles"
	size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
	sed -e "s/@VERSION@/$V/g" -e "s/@SIZE@/$size/" "$M/control.in" > "$R/DEBIAN/control"
	O=out/${name}_${V}_${arch}.deb
	dpkg-deb --root-owner-group -Zxz --build "$R" "$O" >/dev/null
	echo "$O"
}

# sb4edge-tweaks
R=$T/sb4edge-tweaks
mkdir -p "$R"
cp -a package/. "$R/"
install -Dm755 "$USBC" "$R/usr/lib/sb4edge/sb4edge-usbc"
strip --strip-unneeded "$R/usr/lib/sb4edge/sb4edge-usbc" 2>/dev/null || true
install -Dm644 -t "$R/usr/share/sb4edge/tweaks" debian-tweaks/units debian-tweaks/legacy-paths
EXTS=
for z in overlay/gnome/extensions/*.zip; do
	u=$(basename "$z" .zip); X=$R/usr/share/gnome-shell/extensions/$u
	mkdir -p "$X"; python3 -I -m zipfile -e "$z" "$X"
	grep -q "\"uuid\": *\"$u\"" "$X/metadata.json" || { echo "extension $u: uuid mismatch"; exit 1; }
	rm -f "$X/schemas/gschemas.compiled"
	EXTS="$EXTS $u"
done
EXTS=${EXTS# }
build sb4edge-tweaks arm64 "$R" debian-tweaks

# sb4edge-tweaks-standard
R=$T/sb4edge-tweaks-standard
mkdir -p "$R"
cp -a package-standard/. "$R/"
install -Dm644 debian-tweaks-standard/units "$R/usr/share/sb4edge/tweaks/units-standard"
build sb4edge-tweaks-standard all "$R" debian-tweaks-standard
