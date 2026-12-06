#!/bin/sh
# Builds the system-tweaks package, out/sb4edge-tweaks_<version>_arm64.deb (no Docker needed, only dpkg-deb;
# ./build.sh tweaks runs it in the container). Maintainer scripts in debian-tweaks/. It holds:
#   package/                        every installed file of the repo, at its install path (fingerprint and camera
#                                   files included: they are used where the rebuilt libfprint/libcamera are)
#   overlay/gnome/extensions/*.zip  the GNOME extensions, unpacked
#   /usr/src/sb4edge-drivers-<v>/   DKMS sources of the out-of-tree drivers in extra/ (dkms.conf and Kbuild from
#                                   debian-tweaks/dkms/), built by postinst for every -sb4edge kernel with headers
#   build outputs                   out/sb4edge-usbc (./build.sh usbc), out/ssc/root (./build.sh ssc),
#                                   fluence/fastrpc-build (./build.sh fastrpc), the rEFInd binary (refind/*.deb) and
#                                   theme, the Windows ADSP files (windows-files/adsp) and the GNOME patches
#                                   (patches/gnome-*) for sb4edge-gnome-rebuild
#   ./build-tweaks.sh
#   USBC=/path/to/sb4edge-usbc ./build-tweaks.sh     (another build of the USB-C helper)
# Install:  sudo apt install ./out/sb4edge-tweaks_*_arm64.deb
set -eu
cd "$(dirname "$0")"
USBC=${USBC:-out/sb4edge-usbc}
SSC=out/ssc/root
FRPC=fluence/fastrpc-build/usr/local
WADSP=windows-files/adsp
need() { [ -e "$1" ] || { echo "missing $1: $2"; exit 1; }; }
need "$USBC" "run ./build.sh usbc first, or set USBC="
need "$SSC/usr/libexec/iio-sensor-proxy" "run ./build.sh ssc first"
need "$FRPC/sbin/adsprpcd" "run ./build.sh fastrpc first"
need "$WADSP/fluence_nn_module_fvxiii.so.1" "the Windows ADSP package (Fluence modules) is not in windows-files/adsp"
set -- refind/refind_*_arm64.deb; need "$1" "the rEFInd package is not in refind/"; REFIND=$1
# The out-of-tree drivers shipped as DKMS (the five the laptop loads; extra/sb4-dtbo is a development aid).
DRIVERS="samsung-galaxybook-battery samsung-galaxybook-kbd gb4e-typec sb4-cdsp-stats icc-hold"
SRCS="package debian-tweaks build-tweaks.sh overlay/gnome/extensions patches/gnome-control-center
      patches/gnome-settings-daemon refind/theme/sb4edge $REFIND $WADSP extra/usbc"
for d in $DRIVERS; do SRCS="$SRCS extra/$d"; done

# Version: commit time of the last change to what goes in the package, so later builds always sort higher.
# shellcheck disable=SC2086
V=0.$(git log -1 --format=%cd --date=format:%Y%m%d.%H%M -- $SRCS)
# shellcheck disable=SC2086
git diff --quiet HEAD -- $SRCS || V="$V+dirty"
MAINT=$(sed -n 's/^Maintainer: //p' debian-tweaks/control.in)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p out
# Only the package of this build in out/ (remaster.sh and the updater take exactly one). The second package of
# earlier versions (sb4edge-tweaks-standard) is part of this one now.
rm -f out/sb4edge-tweaks_*.deb out/sb4edge-tweaks-standard_*.deb

R=$T/sb4edge-tweaks
name=sb4edge-tweaks
mkdir -p "$R"
cp -a package/. "$R/"
install -Dm755 "$USBC" "$R/usr/lib/sb4edge/sb4edge-usbc"
strip --strip-unneeded "$R/usr/lib/sb4edge/sb4edge-usbc" 2>/dev/null || true
install -Dm644 -t "$R/usr/share/sb4edge/tweaks" debian-tweaks/units debian-tweaks/legacy-paths

# Ambient light sensor: libssc + iio-sensor-proxy 3.9 with SSC support (build-ssc.sh).
install -Dm644 "$SSC/usr/lib/aarch64-linux-gnu/libssc.so.2" "$R/usr/lib/sb4edge/ssc/libssc.so.2"
install -m755 "$SSC/usr/libexec/iio-sensor-proxy" "$SSC/usr/bin/ssccli" "$R/usr/lib/sb4edge/ssc/"
# Fluence and the sensors domain: adsprpcd + libadsprpc (build-fastrpc.sh) and the Windows ADSP files it serves.
FD=$R/usr/lib/sb4edge/fluence
install -Dm755 "$FRPC/sbin/adsprpcd" "$FD/adsprpcd"
mkdir -p "$FD/lib" "$FD/adsp"
cp -a "$FRPC"/lib/libadsprpc.so* "$FRPC"/lib/libadsp_default_listener.so* "$FD/lib/"
cp -a "$WADSP"/. "$FD/adsp/"
# Host binaries stripped (the Hexagon files in adsp/ run on the DSP and stay as Windows ships them); libraries 0644.
for b in "$R"/usr/lib/sb4edge/ssc/* "$FD/adsprpcd" "$FD"/lib/*; do
	[ -L "$b" ] || strip --strip-unneeded "$b"
done
chmod 644 "$R/usr/lib/sb4edge/ssc/libssc.so.2" "$FD"/lib/*.so.*.*
# rEFInd boot menu, copied to the EFI partition by sb4edge-refind.service.
dpkg-deb -x "$REFIND" "$T/refind"
install -Dm644 "$T/refind/usr/share/refind/refind/refind_aa64.efi" "$R/usr/lib/sb4edge/refind/refind_aa64.efi"
mkdir -p "$R/usr/lib/sb4edge/refind/themes"; cp -r refind/theme/sb4edge "$R/usr/lib/sb4edge/refind/themes/"
# Patches applied by sb4edge-gnome-rebuild when Ubuntu updates GNOME Settings or the settings daemon.
for d in gnome-control-center gnome-settings-daemon; do
	install -Dm644 -t "$R/usr/share/sb4edge/patches/$d" patches/$d/*.patch
done
# Out-of-tree drivers as one DKMS module set: sources from extra/, dkms.conf and Kbuild from debian-tweaks/dkms/.
DK=$R/usr/src/sb4edge-drivers-$V
for d in $DRIVERS; do
	mkdir -p "$DK/$d"
	cp extra/$d/*.c extra/$d/Makefile "$DK/$d/"
	[ ! -f extra/$d/LICENSE ] || cp extra/$d/LICENSE "$DK/$d/"
done
install -m644 debian-tweaks/dkms/Kbuild "$DK/Kbuild"
sed "s/@VERSION@/$V/g" debian-tweaks/dkms/dkms.conf.in > "$DK/dkms.conf"

EXTS=
for z in overlay/gnome/extensions/*.zip; do
	u=$(basename "$z" .zip); X=$R/usr/share/gnome-shell/extensions/$u
	mkdir -p "$X"; python3 -I -m zipfile -e "$z" "$X"
	grep -q "\"uuid\": *\"$u\"" "$X/metadata.json" || { echo "extension $u: uuid mismatch"; exit 1; }
	rm -f "$X/schemas/gschemas.compiled"
	EXTS="$EXTS $u"
done
EXTS=${EXTS# }

install -Dm644 debian-tweaks/copyright "$R/usr/share/doc/$name/copyright"
install -Dm644 debian-tweaks/lintian-overrides "$R/usr/share/lintian/overrides/$name"
{
	printf '%s (%s) unstable; urgency=medium\n\n' "$name" "$V"
	printf '  * Built from SB4-Edge-Linux commit %s.\n\n' "$(git rev-parse --short HEAD)"
	printf ' -- %s  %s\n' "$MAINT" "$(date -R)"
} | gzip -9n > "$T/changelog.gz"
install -Dm644 "$T/changelog.gz" "$R/usr/share/doc/$name/changelog.gz"
find "$R" -type d -exec chmod 755 {} +
find "$R" -type f ! -perm -u+x -exec chmod 644 {} +
find "$R" -type f -perm -u+x -exec chmod 755 {} +
chmod 644 "$DK"/*/*.c "$DK"/*/Makefile
mkdir -p "$R/DEBIAN"
for s in preinst postinst prerm postrm; do
	sed -e "s/@EXTENSIONS@/$EXTS/g" -e "s/@VERSION@/$V/g" "debian-tweaks/$s" > "$R/DEBIAN/$s"; chmod 755 "$R/DEBIAN/$s"
done
# Everything under /etc is a conffile: dpkg keeps your changes on upgrade.
(cd "$R" && find etc -type f 2>/dev/null | sed 's#^#/#' | sort) > "$R/DEBIAN/conffiles"
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
sed -e "s/@VERSION@/$V/g" -e "s/@SIZE@/$size/" debian-tweaks/control.in > "$R/DEBIAN/control"
O=out/${name}_${V}_arm64.deb
dpkg-deb --root-owner-group -Zxz --build "$R" "$O" >/dev/null
echo "$O"
