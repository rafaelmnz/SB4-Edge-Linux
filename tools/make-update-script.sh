#!/bin/sh
# Builds out/sb4edge-update.sh: a single script that brings an installed SB4-Edge-Linux release up to date with the
# fixes made since that release, without reinstalling. The fixed files are embedded (gzip + base64) with their
# SHA-256, so the script needs no network access (except to install missing packages for the Windows drive item). Build first: ./build.sh ssc usbc libfprint, then ./build-tweaks.sh
#   tools/make-update-script.sh
set -eu
cd "$(dirname "$0")/.."
OUT=out/sb4edge-update.sh
REV=$(git describe --always --dirty)
LFP=$(ls out/libfprint/libfprint-2-2_*_arm64.deb)
GIR=$(ls out/libfprint/gir1.2-fprint-2.0_*_arm64.deb)
RES=$(ls out/resources/resources_*_arm64.deb)
TW=$(ls out/sb4edge-tweaks_*_arm64.deb 2>/dev/null | tail -1)
TWS=$(ls out/sb4edge-tweaks-standard_*_all.deb 2>/dev/null | tail -1)
[ -n "$TW" ] && [ -n "$TWS" ] || { echo "out/sb4edge-tweaks*.deb missing: run ./build-tweaks.sh"; exit 1; }
# Kernel modules are installed only next to the kernel package they were built for: KREL/KVER is the kernel this
# script can install (from its .debs placed next to it); OKREL/OKVER is the kernel of release v2026.11.16, whose
# module builds are kept in out/modules-$OKREL/ (from that release's update script).
OKREL=7.4.0-rc3-sb4edge OKVER=7.4rc3-2
OMOD=out/modules-$OKREL
KDEB=$(ls out/linux-image-*-sb4edge_*_arm64.deb)
KREL=$(basename "$KDEB" | sed 's/^linux-image-\(.*\)_\(.*\)_arm64\.deb$/\1/')
KVER=$(basename "$KDEB" | sed 's/^linux-image-\(.*\)_\(.*\)_arm64\.deb$/\2/')

emb() { # emb VAR file
	printf '%s_SHA=%s\n' "$1" "$(shasum -a 256 "$2" | cut -d' ' -f1)"
	printf "%s_B64='" "$1"
	gzip -9cn "$2" | base64 | tr -d '\n'
	printf "'\n"
}

{
cat <<EOF
#!/bin/sh
# SB4-Edge-Linux update for an installed system (release v2026.11.16-27.04.2 or later), from commit $REV.
# Run once:  sudo sh sb4edge-update.sh   (then log out and back in, or restart for the boot/Wi-Fi/Windows items)
# Originals are kept in /var/lib/sb4edge/update-backup/<date>/. Running it again changes nothing.
#
# 2026-11-18, crashes found on an installed laptop:
#  1. Sensor service (iio-sensor-proxy) aborted when an app watching the sensors closed at the wrong moment, leaving
#     automatic brightness off until a reboot. Replaced with a build that skips that case; it also restarts itself.
#  2. Fingerprint import crashed while exiting, after its work was done.
#  3. Odyssey G9 HDMI EDID script crashed on EDIDs without the timings it expects; it now stops with a message.
# 2026-11-18, independent review:
#  4. Fingerprint import no longer gives Windows Hello prints to your account without proof: run
#     "sudo sb4edge-fingerprint-import" and touch the sensor (AUTO_IMPORT=yes in /etc/default/sb4edge-fingerprint
#     brings back the touch-free import, for laptops where nobody else uses Windows Hello).
#  5. Fingerprint library: the repaired sensor certificate now goes through the full certificate check.
#  6. Fan: if the CPU temperature cannot be read, the fan runs at full speed instead of stopping.
#  7. USB-C helper: a disk behind LUKS/LVM or used for swap on a USB-C port keeps its power at start-up
#     (takes effect at the next boot).
#  8. Wi-Fi: Ubuntu's firmware now has this laptop's board entry (same data); the project's copy, which would hide
#     future Ubuntu Wi-Fi firmware updates, is removed (takes effect at the next boot).
#  9. Keyboard backlight and room light: kept at your level in normal light, one step dimmer below 10 lux, off above
#     40 lux (as on Windows) and while the display is off. Settings: DIM_BELOW=, OFF_ABOVE=, DIM_BY= in
#     /etc/default/sb4edge-kbd-ambient (from the next login).
# 10. NPU in Resources: a read-only module reads the Hexagon NPU's load (it never wakes the NPU), and Resources gets
#     an NPU page (load, temperature, firmware state) plus Oryon CPU temperature and core count.
# 11. Video decoder (Iris): fixes a crash report while seeking in videos, and adds what VA-API needs, so apps using
#     Ubuntu's qcom-va-driver (ffmpeg and other VA-API apps) decode H.264/HEVC/AV1 in hardware (from the next boot).
# 2026-11-20/21:
# 12. Wi-Fi driver: Resources and "iw" froze for seconds at a time once one firmware statistics request had timed out
#     (ath12k waited 3 s on every later one). Fixed module, used from the next boot.
# 13. Boot: no "Loading Linux ..." text between rEFInd and the boot splash, no blinking cursor.
# 14. GNOME extensions of the reference laptop, installed system-wide and on by default (unless you chose your own):
#     auto-hiding top bar on every monitor, top bar organizer, weather, screenshot without the selection box, OCR
#     from a screen area, and overview: Esc / a click on empty space closes it and a click on
#     a neighbouring workspace switches to it. Ubuntu's snap search add-on (broke Esc in the overview) is turned off.
# 15. Ubuntu Dock: no more flicker or hiding by itself over maximized windows (Firefox) on the 166 % panel; reveals
#     reliably at the screen edge and forgives small pointer jumps. Fullscreen windows (Citrix, RustDesk) on that
#     panel no longer jump a few pixels when the top bar appears.
# 16. Fingerprint: one touch on the login screen's user list picks your account and logs in; the lock screen takes
#     a finger even with text in the password field.
# 17. Windows drive read-only, with "Unlock folder" / "Lock folder" (and Rename / Delete for unlocked folders) in
#     GNOME Files' right-click menu, from the next boot. ENABLED=no in /etc/default/sb4edge-windows-mount keeps it
#     writable as before.
# 18. These GNOME fixes are re-applied after package and release upgrades (sb4edge-gnome-persist), which also gives
#     the login screen your display setup: with two monitors the desktop no longer stutters for minutes after login.
# 2026-11-22:
# 19. Right-click menus: smoother edges in all apps (no dark outline line); desktop icon menus no longer cut off.
#     Boot: no more "Error running install command ... snd-pcm-oss" (sound OSS-emulation preload lines that fail in
#     the initramfs are removed; next boot).
# 20. Battery: the percentage no longer drops to 4 %/7 % or jumps to 100 % for a moment; Resources shows the design
#     capacity (next boot).
# 21. The project's own GNOME extensions (screenshot, OCR, overview) are now one extension,
#     Book 4 Edge Tweaks, with a switch per feature in its preferences; the four old ones are removed. It also cleans
#     up after the extra top bars of the auto-hiding top bar ("already disposed" errors and leaked work after every
#     monitor change or unlock), and shows the accessibility menu only when "Always Show Accessibility Menu" is on,
#     on every top bar (GNOME showed it whenever Large Text was on). From the next login.
# 22. Battery life: the auto-hiding top bar and the Ubuntu Dock no longer poll the pointer (about 20 wakeups a second
#     less while idle); the fan control and the backlight memory no longer start processes every 2-3 s; the USB-C
#     helper reads fewer registers per check (from the next boot).
# 23. Wi-Fi driver: after the access point switched channels (DFS), every Wi-Fi status check blocked 3 s (ath12k
#     counted the restarted connection twice). Fixed module, used from the next boot.
# 24. Boot: the Ubuntu logo shows once (the splash waits for the display driver instead of flashing on the firmware
#     framebuffer first). Kernel crashes leave their log again (kdump falls back to vmcore-dmesg).
# 25. Boot: shorter black screen after rEFInd. The initramfs no longer carries other laptops' DSP firmware
#     (113 -> 76 MB for the boot loader to read), and is built for this laptop's hardware only (184 instead of ~2570
#     drivers, 52 MB). The full one stays as a rescue entry: hold Esc after choosing Ubuntu in rEFInd.
# 26. Wi-Fi connects sooner after boot: set COUNTRY in /etc/default/sb4edge-wifi (e.g. COUNTRY=US). The Wi-Fi chip
#     then skips its own country scan, which blocked every other scan for several seconds (driver rebuilt to accept
#     the setting).
# 27. Boot no longer waits ~5 s for "udev settle" (Windows unlock service).
# 28. Restart / power off: the Ubuntu logo shows instead of the last desktop picture freezing (the splash waits until
#     GNOME Shell has let go of the screen); when GNOME Shell hangs while quitting, it is stopped after 2 s, not 5 s.
# 29. Book 4 Edge Tweaks (no longer "XR"): new Keyboard status feature, GNOME's on-screen display for Caps Lock and
#     Num Lock and "Caps"/"Num" in the top bar (from Keyboard Informer by Tomáš Mark, without its 5-times-a-second
#     polling). OpenLogi's own lock-key popup took keyboard focus, so typing stopped while it was shown: turn off
#     "lock key notifications" in OpenLogi. From the next login.
# 2026-11-23:
# 30. Kernel 7.4-rc4 integrated the Wi-Fi and video driver fixes.
# 31. Settings -> Power -> "When the Lid Is Closed" (On Battery Power / When Plugged In: Do Nothing, Sleep, Hibernate,
#     Shut Down): GNOME Settings is rebuilt with it in the background (a few minutes, see
#     journalctl -u sb4edge-gnome-rebuild@gnome-control-center).
# 2026-11-24:
# 32. Wi-Fi after sleep: the chip came back with no country set and ran its own country scan, so it could not
#     connect for minutes after waking up. The country from /etc/default/sb4edge-wifi is now sent again on resume.
# 33. Wi-Fi power saving is really off now (Ubuntu's default-wifi-powersave-on.conf was read after ours and turned
#     it back on). Fewer drops and lower latency.
# 34. Wi-Fi address stays the same at every boot (the chip made up a new one each time, so hotel/hospital guest
#     Wi-Fi asked to log in again after every restart). One stable address per network; an existing
#     /etc/NetworkManager/conf.d/zz-sb4edge-wifi-mac.conf is kept. Takes effect at the next connection.
# 2026-11-29:
# 35. Log Qualcomm sleep residency across suspend. Rebuilt battery modules pause EC polling during system sleep.
# 36. For Linux 7.4-rc5, place linux-image-${KREL}_${KVER}_arm64.deb and linux-headers-${KREL}_${KVER}_arm64.deb
#     next to this script. It installs the kernel and its matching battery, keyboard, USB-C and NPU drivers.
#     Earlier installed kernels remain available in GRUB's Advanced options.
# 2026-12-01:
# 37. The system tweaks (scripts, services, udev rules, boot, sound and sensor settings) now come as one package,
#     sb4edge-tweaks, instead of files placed one by one: "dpkg -L sb4edge-tweaks" lists them and apt keeps them
#     updated. Scripts move from /usr/libexec to /usr/lib/sb4edge and services from /etc/systemd/system to
#     /usr/lib/systemd/system. Old copies are removed, or moved to /var/lib/sb4edge/legacy/ if you had changed them.
#     Your settings in /etc (e.g. /etc/default/sb4edge-wifi) are kept. The fingerprint and camera files come as
#     sb4edge-tweaks-standard (extended install only), the GNOME extensions with sb4edge-tweaks.
# 2026-12-03:
# 38. Newest video/graphics stack, built from upstream git (FFmpeg master, GStreamer main, Mesa main, qcom-va-driver):
#     put the release's sb4edge-media_<date>_arm64.tar next to this script. It upgrades the packages of that set you
#     already have (plus qcom-va-driver, which gives Firefox and other VA-API apps hardware video decoding) and keeps
#     them over Ubuntu's (/etc/apt/preferences.d/sb4edge-media). Restart afterwards.
# 2026-12-04:
# 39. Mesa is built with GLES 1 again (in sb4edge-media_20261204_arm64.tar): GTK3 apps that draw with GL, such as
#     Flutter apps, opened empty windows.
# 40. Book 4 Edge Tweaks: new "Fullscreen apps without panels" switch: while a fullscreen window of an app you list
#     (e.g. a remote desktop client) has focus, the dock and the top bar don't slide in at the screen edges. The
#     extra top bars of other monitors now stay hidden over a fullscreen window too, like the main one.
# 41. Book 4 Edge Tweaks lost the "-xr" ending of its internal name; your settings and its place in your extension
#     list move by themselves at the next login. Its RustDesk window helper is gone: it served one personal setup.
# 2026-12-05:
# 42. Closing the lid and unplugging HDMI while the screens were blanked could freeze the desktop: GNOME lit the
#     built-in panel again with the lid shut, that failed, and the laptop neither slept nor reacted to the power key.
#     sb4edge-hdmi-sleep-guard now spots that failure in the kernel log and suspends the laptop itself.
set -eu
KREL=$KREL
KVER=$KVER
OKREL=$OKREL
OKVER=$OKVER
EOF
emb IIO out/ssc/root/usr/libexec/iio-sensor-proxy
emb TWEAKS "$TW"
emb TWEAKSSTD "$TWS"
emb LFP "$LFP"
emb GIR "$GIR"
emb RES "$RES"
emb NPU out/sb4_cdsp_stats.ko
emb NPU3 "$OMOD/sb4_cdsp_stats.ko"
emb IRIS3 "$OMOD/qcom-iris.ko"
emb ATH3 "$OMOD/ath12k.ko"
emb SGBAT out/samsung_galaxybook_battery.ko
emb SGBAT3 "$OMOD/samsung_galaxybook_battery.ko"
emb SGKBD out/samsung_galaxybook_kbd.ko
emb GB4E out/gb4e_typec.ko
emb ICCH out/icc_hold.ko
emb LIDP patches/gnome-control-center/sb4edge-lid-close.patch
cat <<'EOF'

[ "$(id -u)" = 0 ] || { echo "run it with sudo: sudo sh $0"; exit 1; }
[ -d /usr/lib/sb4edge ] || { echo "this is not an SB4-Edge-Linux system (no /usr/lib/sb4edge)"; exit 1; }
[ "$(uname -m)" = aarch64 ] || { echo "arm64 only"; exit 1; }

BK=/var/lib/sb4edge/update-backup/$(date +%Y%m%d-%H%M%S)
changed=0
backup() { [ -e "$1" ] || return 0; mkdir -p "$BK$(dirname "$1")"; cp -a "$1" "$BK$1"; }
extract() { # extract VAR file: writes the embedded file, checks its SHA-256
	eval "sha=\$${1}_SHA b64=\$${1}_B64"
	printf '%s' "$b64" | base64 -d | gunzip > "$2"
	[ "$(sha256sum "$2" | cut -d' ' -f1)" = "$sha" ] || { rm -f "$2"; echo "embedded file damaged: $1"; exit 1; }
}

put() { # put VAR target mode
	eval "sha=\$${1}_SHA"
	if [ -f "$2" ] && [ "$(sha256sum "$2" | cut -d' ' -f1)" = "$sha" ]; then
		echo "up to date: $2"; return 1
	fi
	mkdir -p "$(dirname "$2")"
	tmp=$(mktemp "$2.XXXXXX")
	extract "$1" "$tmp"
	backup "$2"
	chmod "$3" "$tmp"; mv -f "$tmp" "$2"
	echo "updated: $2"; changed=1
	return 0
}

restart_iio=0 reload=0
put IIO /usr/lib/sb4edge/ssc/iio-sensor-proxy 755 && restart_iio=1

# System tweaks: everything in the project's package/ tree as one package, sb4edge-tweaks. It replaces the files
# earlier versions of this script installed one by one; its install script removes those old copies (changed ones
# go to /var/lib/sb4edge/legacy/). Settings you changed in /etc are kept (--force-confold).
# The package brings the host-only initramfs: keep the generic one as <initrd>.full for the GRUB rescue entry first.
if [ ! -f /etc/dracut.conf.d/sb4edge-hostonly.conf ] && [ -d /sys/firmware/devicetree/base ]; then
	for i in /boot/initrd.img-*; do
		case $i in *.full|*.pre-*|*.old) continue;; esac
		[ -L "$i" ] || [ -f "$i.full" ] || cp -a "$i" "$i.full"
	done
fi
# Left by earlier versions: the splash-wait initramfs module (it only waited its full timeout) and the first Wi-Fi
# power-save file (read before Ubuntu's, so it had no effect).
rm -f /etc/dracut.conf.d/sb4edge-splash-wait.conf /etc/NetworkManager/conf.d/99-sb4edge-wifi-powersave.conf
rm -rf /usr/lib/dracut/modules.d/95sb4edge-splash-wait
sums() { for f in "$@"; do [ -e "$f" ] && sha256sum "$f"; done 2>/dev/null | sha256sum | cut -d' ' -f1; }
initrd_in() { sums /etc/dracut.conf.d/sb4edge-* /etc/modprobe.d/sb4edge-* /usr/lib/modprobe.d/sb4edge-* \
	/etc/modules-load.d/sb4edge.conf /usr/lib/modules-load.d/sb4edge.conf /etc/plymouth/plymouthd.conf; }
grub_in() { sums /etc/default/grub.d/*sb4edge* /etc/grub.d/42_sb4edge_rescue; }
i0=$(initrd_in) g0=$(grub_in)
T=$(mktemp -d); extract TWEAKS "$T/sb4edge-tweaks.deb"; extract TWEAKSSTD "$T/sb4edge-tweaks-standard.deb"
new=$(dpkg-deb -f "$T/sb4edge-tweaks.deb" Version)
# The fingerprint and camera part needs the rebuilt libfprint, which only the extended install has.
debs="$T/sb4edge-tweaks.deb"
if dpkg-query -W -f='${Version}' libfprint-2-2 2>/dev/null | grep -q sb4edge; then
	# with the rebuilt Fprint bindings it needs (sb4edge-fingerprint-import), not Ubuntu's
	extract GIR "$T/gir1.2-fprint-2.0.deb"
	debs="$debs $T/gir1.2-fprint-2.0.deb $T/sb4edge-tweaks-standard.deb"
fi
cur=$(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' sb4edge-tweaks 2>/dev/null | awk '$1 == "ii" {print $2}' || true)
if [ "$cur" = "$new" ]; then
	echo "up to date: sb4edge-tweaks $new"
else
	# shellcheck disable=SC2086
	if DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::=--force-confold $debs; then
		echo "installed: sb4edge-tweaks $new"
	elif dpkg -i --force-confold $debs; then
		echo "installed: sb4edge-tweaks $new (without its suggested extras: connect to the internet and run this again)"
	else
		echo "sb4edge-tweaks could not be installed: connect to the internet, then run: sudo apt-get -f install"
	fi
	changed=1
	if command -v nmcli >/dev/null; then
		nmcli general reload conf 2>/dev/null || true
		for d in $(ls /sys/class/net 2>/dev/null); do [ -d /sys/class/net/$d/wireless ] && iw dev "$d" set power_save off 2>/dev/null || true; done
	fi
	# On a first install the package leaves the boot files as they were; rebuild here if they changed.
	if [ -z "$cur" ] && [ "$(grub_in)" != "$g0" ] && command -v update-grub >/dev/null; then
		update-grub >/dev/null 2>&1 && echo "  boot menu updated" || echo "  update-grub failed: run sudo update-grub"
	fi
	if [ -z "$cur" ] && [ "$(initrd_in)" != "$i0" ] && command -v update-initramfs >/dev/null; then
		update-initramfs -u -k all >/dev/null 2>&1 && echo "  initramfs rebuilt (next boot)"
	fi
fi
rm -rf "$T"

# Fingerprint library (SB4-Edge build only; it stays held and pinned as before).
cur=$(dpkg-query -W -f='${Version}' libfprint-2-2 2>/dev/null || true)
case $cur in
*sb4edge*)
	T=$(mktemp -d)
	extract LFP "$T/libfprint-2-2.deb"; extract GIR "$T/gir1.2-fprint-2.0.deb"
	new=$(dpkg-deb -f "$T/libfprint-2-2.deb" Version)
	lib=$(dpkg -L libfprint-2-2 | grep -m1 'libfprint-2\.so\.2\.')
	if [ "$cur" = "$new" ] && cmp -s "$lib" "$(cd "$T" && dpkg-deb -x libfprint-2-2.deb x && echo "$T/x$lib")"; then
		echo "up to date: libfprint-2-2 $cur"
	else
		backup "$lib"
		holds=$(apt-mark showhold libfprint-2-2 gir1.2-fprint-2.0 2>/dev/null || true)
		gir=; dpkg-query -W -f='${Status}' gir1.2-fprint-2.0 2>/dev/null | grep -q 'ok installed' && gir="$T/gir1.2-fprint-2.0.deb"
		dpkg -i "$T/libfprint-2-2.deb" $gir >/dev/null
		[ -z "$holds" ] || apt-mark hold $holds >/dev/null
		echo "updated: libfprint-2-2 $cur -> $new"; changed=1
		systemctl try-restart fprintd 2>/dev/null || true
	fi
	rm -rf "$T" ;;
*) echo "skipped: libfprint-2-2 is not the SB4-Edge build (${cur:-not installed})" ;;
esac

# Kernel from the release's .debs next to this script (with its out-of-tree drivers in place first, so the
# initramfs built by the package has them).
kv=$(dpkg-query -W -f='${Version}' "linux-image-$KREL" 2>/dev/null || true)
okv=$(dpkg-query -W -f='${Version}' "linux-image-$OKREL" 2>/dev/null || true)
here=$(cd "$(dirname "$0")" && pwd)
KI="$here/linux-image-${KREL}_${KVER}_arm64.deb" KH="$here/linux-headers-${KREL}_${KVER}_arm64.deb"
if [ "$kv" = "$KVER" ]; then
	echo "up to date: kernel $KREL $KVER"
elif [ -f "$KI" ]; then
	for m in SGBAT:samsung_galaxybook_battery SGKBD:samsung_galaxybook_kbd GB4E:gb4e_typec NPU:sb4_cdsp_stats ICCH:icc_hold; do
		mkdir -p "/usr/lib/modules/$KREL/updates"; extract "${m%%:*}" "/usr/lib/modules/$KREL/updates/${m#*:}.ko"
	done
	h=; [ -f "$KH" ] && h=$KH
	DEBIAN_FRONTEND=noninteractive dpkg -i "$KI" $h >/dev/null
	apt-mark hold "linux-image-$KREL" >/dev/null; [ -z "$h" ] || apt-mark hold "linux-headers-$KREL" >/dev/null
	depmod -a "$KREL"
	kv=$KVER
	echo "installed: kernel $KREL $KVER (used from the next boot; older kernels stay under Advanced options)"; changed=1
else
	echo "skipped: kernel $KREL (put linux-image-${KREL}_${KVER}_arm64.deb from the release next to this script)"
fi

# Video/graphics stack (FFmpeg, GStreamer, Mesa, qcom-va-driver from upstream git) from the release's
# sb4edge-media_<date>_arm64.tar next to this script: only the packages already installed (plus qcom-va-driver) are
# upgraded; sb4edge-tweaks' /etc/apt/preferences.d/sb4edge-media keeps them over Ubuntu's builds.
MT=$(ls "$here"/sb4edge-media_*_arm64.tar 2>/dev/null | tail -1 || true)
if [ -z "$MT" ]; then
	echo "skipped: video/graphics stack (put sb4edge-media_<date>_arm64.tar from the release next to this script)"
else
	T=$(mktemp -d); tar -xf "$MT" -C "$T"
	debs= n=0 todo=0
	for d in $(find "$T" -name '*.deb' | sort); do
		p=$(dpkg-deb -f "$d" Package); v=$(dpkg-deb -f "$d" Version)
		cur=$(dpkg-query -W -f='${db:Status-Abbrev} ${Version}' "$p" 2>/dev/null | awk '$1 == "ii" {print $2}' || true)
		[ -n "$cur" ] || [ "$p" = qcom-va-driver ] || continue
		debs="$debs $d"; n=$((n + 1)); [ "$cur" = "$v" ] || todo=$((todo + 1))
	done
	if [ "$todo" = 0 ]; then
		echo "up to date: video/graphics stack ($n packages from $(basename "$MT"))"
	# shellcheck disable=SC2086
	elif DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades -o Dpkg::Options::=--force-confold $debs; then
		echo "installed: video/graphics stack, $todo of $n packages from $(basename "$MT") (restart to use it everywhere)"
		changed=1
	else
		echo "video/graphics stack could not be installed (it may need packages from the internet): connect, run this again"
	fi
	rm -rf "$T"
fi

# kmod VAR file krel kver: a module into that kernel's updates/ when that kernel package (exact build) is installed.
kmod() {
	v=$(dpkg-query -W -f='${Version}' "linux-image-$3" 2>/dev/null || true)
	[ "$v" = "$4" ] || return 1
	put "$1" "/usr/lib/modules/$3/updates/$2" 644 && depmod -a "$3"
	return 0
}

# NPU load module (only next to the kernel package it was built for).
if [ "$kv" != "$KVER" ] && [ "$okv" != "$OKVER" ]; then
	echo "skipped: NPU load module (no matching SB4-Edge kernel installed)"
else
	kmod NPU sb4_cdsp_stats.ko "$KREL" "$KVER" || true
	# An earlier test package (sb4-cdsp-stats) owns the 7.4-rc3 copy where it is installed.
	if dpkg-query -W -f='${Status}' sb4-cdsp-stats 2>/dev/null | grep -q 'ok installed'; then
		echo "kept: NPU load module for $OKREL (installed by the sb4-cdsp-stats package)"
	else
		kmod NPU3 sb4_cdsp_stats.ko "$OKREL" "$OKVER" || true
	fi
	C=/etc/modules-load.d/sb4edge.conf
	if ! grep -qx 'sb4_cdsp_stats' "$C" 2>/dev/null; then
		backup "$C"; mkdir -p "$(dirname "$C")"
		printf '%s\n' '# Firmware load counter for the Resources NPU graph' 'sb4_cdsp_stats' >> "$C"
		echo "updated: $C (load the NPU module at boot)"; changed=1
	fi
	if { [ "$(uname -r)" = "$KREL" ] || [ "$(uname -r)" = "$OKREL" ]; } && [ ! -d /sys/module/sb4_cdsp_stats ]; then
		modprobe sb4_cdsp_stats && echo "NPU load module loaded"
	fi
fi

# Video decoder module with the Iris fixes for the 7.4-rc3 kernel (7.4-rc4 has them built in); from the next boot.
if [ "$okv" != "$OKVER" ]; then
	echo "skipped: video decoder module (only for linux-image-$OKREL $OKVER; installed: ${okv:-none})"
elif put IRIS3 "/usr/lib/modules/$OKREL/updates/qcom-iris.ko" 644; then
	depmod -a "$OKREL"
	echo "  the video decoder fix takes effect at the next boot"
fi

# Resources (system monitor) with the Snapdragon CPU, GPU and NPU pages; held like the other SB4-Edge packages.
cur=$(dpkg-query -W -f='${Version}' resources 2>/dev/null || true)
if [ -n "$cur" ]; then
	T=$(mktemp -d)
	extract RES "$T/resources.deb"
	new=$(dpkg-deb -f "$T/resources.deb" Version)
	if dpkg --compare-versions "$cur" gt "$new"; then
		echo "kept: resources $cur (newer than this update's $new)"
	elif [ "$cur" = "$new" ] && cmp -s /usr/bin/resources "$(cd "$T" && dpkg-deb -x resources.deb x && echo "$T/x/usr/bin/resources")"; then
		echo "up to date: resources $cur"
	else
		backup /usr/bin/resources
		dpkg -i "$T/resources.deb" >/dev/null
		apt-mark hold resources >/dev/null
		echo "updated: resources $cur -> $new (restart Resources if it is open)"; changed=1
	fi
	rm -rf "$T"
else
	echo "skipped: Resources is not installed"
fi

# Wi-Fi: drop the project's board-2.bin when Ubuntu's own file has this board with the same board data.
O=/usr/lib/firmware/updates/ath12k/WCN7850/hw2.0/board-2.bin
U=/usr/lib/firmware/ath12k/WCN7850/hw2.0/board-2.bin.zst
if [ -f "$O" ] && [ -f "$U" ] && command -v zstd >/dev/null && command -v python3 >/dev/null; then
	T=$(mktemp -d)
	zstd -qdc "$U" > "$T/ubuntu.bin"
	if python3 -I - "$T/ubuntu.bin" "$O" <<'PY'
import struct, sys
NEW = b"bus=pci,vendor=17cb,device=1107,subsystem-vendor=17cb,subsystem-device=1107,qmi-chip-id=2,qmi-board-id=255"
def board(path):
    d = open(path, "rb").read()
    m = b"QCA-ATH12K-BOARD\0"
    if not d.startswith(m):
        return None
    def tlvs(b):
        o = 0
        while o + 8 <= len(b):
            t, n = struct.unpack("<II", b[o:o + 8])
            yield t, b[o + 8:o + 8 + n]
            o += 8 + n + (-n % 4)
    for t, v in tlvs(d[len(m) + (-len(m) % 4):]):
        if t == 0:
            subs = list(tlvs(v))
            if any(st == 0 and s == NEW for st, s in subs):
                return next((s for st, s in subs if st == 1), None)
    return None
u, o = board(sys.argv[1]), board(sys.argv[2])
sys.exit(0 if u is not None and u == o else 1)
PY
	then
		backup "$O"; rm -f "$O"
		rmdir -p --ignore-fail-on-non-empty "$(dirname "$O")" 2>/dev/null || true
		echo "removed: $O (Ubuntu's firmware has the same entry; used from the next boot)"; changed=1
	else
		echo "kept: $O (Ubuntu's firmware does not have the same entry for this board)"
	fi
	rm -rf "$T"
fi

# Wi-Fi driver with the firmware statistics fixes for the 7.4-rc3 kernel (7.4-rc4 has them built in).
if [ "$okv" != "$OKVER" ]; then
	echo "skipped: Wi-Fi driver fix (only for linux-image-$OKREL $OKVER; installed: ${okv:-none})"
elif put ATH3 "/usr/lib/modules/$OKREL/updates/ath12k.ko" 644; then
	depmod -a "$OKREL"; plyc=1
	echo "  the Wi-Fi fix takes effect at the next boot"
fi

# Battery driver with consistent EC reads (same kernel check; reloading it would drop the keyboard backlight driver
# too, so it takes effect at the next boot).
if [ "$kv" != "$KVER" ] && [ "$okv" != "$OKVER" ]; then
	echo "skipped: battery driver fix (no matching SB4-Edge kernel installed)"
else
	for rel in "$KREL" "$OKREL"; do
		if [ "$rel" = "$KREL" ]; then
			[ "$kv" = "$KVER" ] || continue
			payload=SGBAT
		else
			[ "$okv" = "$OKVER" ] || continue
			payload=SGBAT3
		fi
		module=/usr/lib/modules/$rel/updates/samsung_galaxybook_battery.ko
		put "$payload" "$module" 644 || true
		# The EC driver is loaded from the initramfs. Also catch a retry after an interrupted rebuild.
		if [ "$module" -nt "/boot/initrd.img-$rel" ]; then
			depmod -a "$rel"
			update-initramfs -u -k "$rel"
			echo "  battery driver updated for $rel (next boot)"
		fi
	done
fi

# Lid-close setting in GNOME Settings: the patch goes with the others; the rebuild helper notices the new patch set.
if put LIDP /usr/share/sb4edge/patches/gnome-control-center/sb4edge-lid-close.patch 644; then
	if [ -x /usr/lib/sb4edge/sb4edge-gnome-rebuild ]; then
		systemctl start --no-block sb4edge-gnome-rebuild@gnome-control-center.service 2>/dev/null &&
			echo "  GNOME Settings is being rebuilt with the lid setting (a few minutes; reopen Settings afterwards)"
	fi
fi

# GNOME extensions: installed by sb4edge-tweaks (a copy in ~/.local/share/gnome-shell/extensions still takes
# precedence). Replaced by sb4edge-tweaks@sb4edge (2026-11-22): removed where this script installed them.
for uuid in no-screenshot-box-xr@sb4edge tesseract-ocr-xr@sb4edge sb4edge-overview-close@sb4edge rustdesk-window@sb4edge; do
	X=/usr/share/gnome-shell/extensions/$uuid M=/var/lib/sb4edge/extensions/$uuid.sha256
	[ -f "$M" ] || continue
	if [ -d "$X" ]; then
		backup "$X"; rm -rf "$X"
		echo "removed: extension $uuid (now part of sb4edge-tweaks@sb4edge)"; changed=1
	fi
	rm -f "$M"
done
# Keeps the GNOME fixes in place after upgrades (installed by sb4edge-tweaks); its first run applies the dock
# patches, builds the login screen overlay and adds the PAM lines (gdm-password / gdm-fingerprint).
rm -f /etc/apt/apt.conf.d/99-sb4edge-gdm-fp
[ ! -x /usr/lib/sb4edge/sb4edge-gnome-persist ] || /usr/lib/sb4edge/sb4edge-gnome-persist | sed 's/^/  /'

# Sound: drop alsa-base's OSS-emulation preload lines, which fail at every boot in the initramfs.
A=/etc/modprobe.d/alsa-base.conf
if grep -qsE '^install snd(-pcm|-mixer|-seq|-rawmidi)? /sbin/modprobe --ignore-install ' "$A"; then
	backup "$A"
	sed -i -E '/^install snd(-pcm|-mixer|-seq|-rawmidi)? \/sbin\/modprobe --ignore-install /d' "$A"
	echo "updated: $A (OSS preload lines that failed at boot removed)"; changed=1
	if command -v update-initramfs >/dev/null; then update-initramfs -u >/dev/null 2>&1 && echo "  initramfs rebuilt (next boot)"; fi
fi

# Initramfs for modules placed above that load from it (Wi-Fi driver).
if [ "${plyc:-0}" = 1 ] && command -v update-initramfs >/dev/null; then
	update-initramfs -u >/dev/null 2>&1 && echo "  initramfs rebuilt (next boot)"
fi

if command -v systemctl >/dev/null; then
	[ $reload = 0 ] && [ $restart_iio = 0 ] || systemctl daemon-reload 2>/dev/null || true
	if [ $restart_iio = 1 ] && { systemctl is-enabled --quiet iio-sensor-proxy 2>/dev/null || systemctl is-active --quiet iio-sensor-proxy; }; then
		systemctl restart iio-sensor-proxy && echo "sensor service restarted: $(systemctl is-active iio-sensor-proxy)"
		echo "log out and back in once so GNOME picks up the light sensor again (automatic brightness)"
	fi
fi

if [ $changed = 1 ]; then echo "done; originals saved in $BK"; else echo "nothing to do: already up to date"; fi
EOF
} > "$OUT"
chmod 755 "$OUT"
sh -n "$OUT"
echo "$OUT: $(wc -c < "$OUT") bytes (commit $REV)"
