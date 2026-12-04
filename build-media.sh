#!/bin/bash
# Rebuilds the video/graphics stack from upstream git with Ubuntu's own Debian packaging:
#   ffmpeg     FFmpeg master                      (libavcodec63 & co., same ABI as Ubuntu's 9.0)
#   gstreamer  GStreamer main (core, base, good, bad, ugly, libav)
#   mesa       Mesa main (freedreno/turnip for the Adreno X1-85, plus Ubuntu's other drivers)
#   qcom-va    qcom-va-driver (VA-API on the Iris V4L2 decoder/encoder), upstream's own packaging
# Run in sb4build:  docker run --rm -v "$PWD":/work sb4build bash /work/build-media.sh ffmpeg gstreamer mesa qcom-va
#   (./build.sh media runs all four). REF_<COMPONENT>=<branch|tag|commit> picks another upstream ref; RESUME=1 keeps
#   what out/media already has at the same version (after fixing a failed step).
# Output: out/media/<component>/*.deb, versions "<upstream>+git<date>.<commit>-1+sb4edge1", pinned on installed
# systems by /etc/apt/preferences.d/sb4edge-media (from sb4edge-tweaks). tools/make-update-script.sh's update script
# upgrades the ones already installed when out/media is placed next to it as sb4edge-media_<date>_arm64.tar.
#
# Ubuntu's patches are kept when they still apply, dropped when upstream already has them (they reverse-apply), and
# dropped with a warning otherwise; patches/media/<component>/*.patch are applied after them. The log of each build is
# in logs/media-<package>.log.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
B=${MEDIA_BUILD:-/build}        # persistent volume when present (sources, ccache), else a scratch folder
[ -w "$B" ] || B=/tmp/media
mkdir -p "$B/git" "$B/ubu" /work/out/media /work/logs
export CCACHE_DIR=$B/ccache PATH=/usr/lib/ccache:$PATH
export DEBFULLNAME=sb4edge DEBEMAIL=sb4edge@localhost
export DEB_BUILD_OPTIONS="nocheck nodoc noautodbgsym parallel=${PARALLEL:-$(nproc)}" DPKG_GENSYMBOLS_CHECK_LEVEL=0

setup() {
	grep -q '^Types: deb deb-src' /etc/apt/sources.list.d/ubuntu.sources ||
		sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources
	apt-get update -qq
	apt-get install -y -qq devscripts quilt git ccache equivs rsync >/dev/null
}

# fetch <name> <url> <ref>: shallow checkout of <ref> in $B/git/<name>; prints nothing, sets REV/DATE
fetch() {
	local d=$B/git/$1
	[ -d "$d/.git" ] || git init -q "$d"
	git -C "$d" fetch -q --depth 1 "$2" "$3"
	git -C "$d" checkout -q --force FETCH_HEAD
	git -C "$d" clean -qfdx
	REV=$(git -C "$d" log -1 --format=%h --abbrev=7)
	DATE=$(git -C "$d" log -1 --format=%cd --date=format:%Y%m%d)
}

# prepare <source package> <upstream tree>: Ubuntu's debian/ on top of the upstream tree in $B/src/<package>
prepare() {
	local pkg=$1 tree=$2 dsc
	cd "$B/ubu"
	dsc=$(ls ${pkg}_*.dsc 2>/dev/null | tail -1 || true)
	[ -n "$dsc" ] || { apt-get source -qq --download-only "$pkg" >/dev/null; dsc=$(ls ${pkg}_*.dsc | tail -1); }
	rm -rf "$B/ubu/$pkg.x"; dpkg-source --no-check -x -q "$dsc" "$B/ubu/$pkg.x" >/dev/null
	S=$B/src/$pkg/$pkg; rm -rf "$B/src/$pkg"; mkdir -p "$S"   # own parent: dpkg-buildpackage writes to ..
	rsync -a --exclude .git "$tree/" "$S/"
	rm -rf "$S/debian"; cp -a "$B/ubu/$pkg.x/debian" "$S/debian"
	echo "3.0 (native)" > "$S/debian/source/format"
	cd "$S"
	filter_patches "$pkg"
	new_features_off "$pkg"
}

# Ubuntu configures GStreamer with -Dauto_features=enabled, which would make every plugin added upstream since
# Ubuntu's release a hard requirement (e.g. ExecuTorch, not packaged): switch those new features off, so the plugin
# set stays Ubuntu's while the code is upstream's.
new_features_off() {
	grep -q -- '-Dauto_features=enabled' debian/rules 2>/dev/null || return 0
	local opts f new=""
	opts() { cat "$1"/meson_options.txt "$1"/meson.options 2>/dev/null |
		tr '\n' ' ' | grep -oE "option\( *'[a-z0-9_-]+' *, *type *: *'feature'" | sed "s/option( *'\([^']*\)'.*/\1/" | sort -u; }
	for f in $(comm -13 <(opts "$B/ubu/$1.x") <(opts .)); do new="$new -D$f=disabled"; done
	[ -z "$new" ] || echo "  $1: new upstream features left off as in Ubuntu's build:${new//-D/ }" | sed 's/=disabled//g'
	# and the other way round: features Ubuntu built (default "auto" there) that upstream now defaults to "disabled"
	# (e.g. dc1394) stay on; these flags come first, so whatever debian/rules sets later (e.g. per OS) still wins
	local on=""
	defaults() { cat "$1"/meson_options.txt "$1"/meson.options 2>/dev/null | tr '\n' ' ' |
		grep -oE "option\( *'[a-z0-9_-]+' *, *type *: *'feature' *, *value *: *'(auto|disabled)'" |
		sed "s/option( *'\([^']*\)'.*value *: *'\([a-z]*\)'/\1 \2/" | sort; }
	for f in $(join <(defaults "$B/ubu/$1.x") <(defaults .) | awk '$2 == "auto" && $3 == "disabled" {print $1}'); do
		on="$on -D$f=enabled"
	done
	[ -z "$on" ] || echo "  $1: kept on as in Ubuntu's build (upstream now defaults them off):${on//-D/ }" | sed 's/=enabled//g'
	[ -z "$new$on" ] || sed -i "0,/-Dauto_features=enabled/s//-Dauto_features=enabled$new$on/" debian/rules
}

filter_patches() {
	local pkg=$1 p keep=()
	if [ -f debian/patches/series ]; then
		while read -r p _; do
			case $p in ''|'#'*) continue ;; esac
			if patch -p1 -R --dry-run -s -f < "debian/patches/$p" >/dev/null 2>&1; then
				echo "  $pkg: dropped $p (upstream has it)"
			elif patch -p1 --dry-run -s -f < "debian/patches/$p" >/dev/null 2>&1; then
				patch -p1 -s < "debian/patches/$p"; keep+=("$p")
			else
				echo "  $pkg: WARNING dropped $p (does not apply to upstream $REV)"
			fi
		done < debian/patches/series
		rm -rf debian/patches
		[ ${#keep[@]} -eq 0 ] || echo "  $pkg: kept ${keep[*]}"
	fi
	local comp=${COMPONENT:-$pkg}
	for p in /work/patches/media/$comp/*.patch; do
		[ -f "$p" ] || continue
		patch -p1 -s < "$p"; echo "  $pkg: applied $(basename "$p")"
	done
}

# build <package> <version> <changelog text>
build() {
	local pkg=$1 ver=$2 msg=$3 out=/work/out/media/${COMPONENT}
	cd "$B/src/$pkg/$pkg"
	# RESUME=1: a package already built at this exact version is reused (its libraries still go in for the next one)
	if [ -n "${RESUME:-}" ] && ls "$out"/*.deb >/dev/null 2>&1; then
		local have; have=$(for d in "$out"/*.deb; do
			[ "$(dpkg-deb -f "$d" Source | sed 's/ .*//')" = "$pkg" ] || [ "$(dpkg-deb -f "$d" Package)" = "$pkg" ] || continue
			[ "$(dpkg-deb -f "$d" Version)" = "${ver#*:}" ] && echo "$d"; done)
		if [ -n "$have" ]; then
			echo "  $pkg $ver: already built, reused"
			[ "$COMPONENT" != gstreamer ] || apt-get install -y -qq --allow-downgrades $(echo "$have" | grep -E '/(lib|gir1\.2-)[^/]*$') >/dev/null
			return 0
		fi
	fi
	dch -b -v "$ver" -D tenacious "$msg" >/dev/null 2>&1
	# New upstream symbols are expected (removed ones would show as a soname problem at install): don't fail on them
	sed -i 's/^\(export \)\?DPKG_GENSYMBOLS_CHECK_LEVEL *[:?]\?= *[0-9]/export DPKG_GENSYMBOLS_CHECK_LEVEL = 0/' debian/rules
	# Upstream git installs files Ubuntu's lists do not know yet: list them (end of the log) instead of failing.
	if grep -q '^override_dh_missing' debian/rules; then
		sed -i 's/--fail-missing/--list-missing/' debian/rules
	else
		printf '\noverride_dh_missing:\n\tdh_missing --list-missing\n' >> debian/rules
	fi
	mk-build-deps -i -r -t "apt-get -y -qq --no-install-recommends" debian/control >/dev/null 2>&1 ||
		{ echo "build dependencies of $pkg could not be installed:"; mk-build-deps -i -r -t "apt-get -y --no-install-recommends" debian/control 2>&1 | tail -20; exit 1; }
	rm -f ../*.deb ../*.ddeb ../*.buildinfo ../*.changes
	echo "  $pkg $ver: building (log: logs/media-$pkg.log)"
	: > "/work/logs/media-$pkg.log"
	local try=0 gone gp f
	until dpkg-buildpackage -b -uc -us $([ $try = 0 ] || echo -nc) >> "/work/logs/media-$pkg.log" 2>&1; do
		# Plugins upstream removed (e.g. GStreamer's aasink/cacasink) are still named in Ubuntu's .install
		# files: drop those entries and finish the build without starting over.
		gone=$(sed -n 's/^dh_install: warning: .* missing files: //p' "/work/logs/media-$pkg.log" | sort -u)
		if [ $try -ge 3 ] || [ -z "$gone" ]; then tail -60 "/work/logs/media-$pkg.log"; exit 1; fi
		for gp in $gone; do
			echo "  $pkg: no longer built upstream, removed from the package lists: $gp"
			for f in debian/*.install; do
				grep -qxF -- "$gp" "$f" || continue
				grep -vxF -- "$gp" "$f" > "$f.new"; cat "$f.new" > "$f"; rm "$f.new"   # keeps dh-exec's mode
			done
			# or named by an explicit dh_install line in debian/rules (with $(DEB_HOST_MULTIARCH) for the arch)
			sed -i "\\|^\t*dh_install .*/gstreamer-1.0/${gp##*/}\$|d" debian/rules
		done
		: > "/work/logs/media-$pkg.log"; try=$((try + 1))
	done
	mkdir -p "$out"; cp ../*.deb "$out/"
	# GStreamer's modules build against each other: install this module's libraries, headers and introspection data
	# for the next one (and upgrade whatever else of it is already installed)
	apt-get install -y -qq --allow-downgrades $(for d in ../*.deb; do
		n=$(dpkg-deb -f "$d" Package)
		case $COMPONENT:$n in (gstreamer:lib*|gstreamer:gir1.2-*) echo "$d"; continue ;; esac
		dpkg -s "$n" >/dev/null 2>&1 && echo "$d"; done) >/dev/null
}

ffmpeg() {
	fetch ffmpeg https://git.ffmpeg.org/ffmpeg.git "${REF_FFMPEG:-master}"
	local base; base=$(sed 's/\.git$//' "$B/git/ffmpeg/RELEASE")
	prepare ffmpeg "$B/git/ffmpeg"
	build ffmpeg "7:${base}+git${DATE}.${REV}-1+sb4edge1" "FFmpeg master $REV ($DATE)."
}

gstreamer() {
	fetch gstreamer https://gitlab.freedesktop.org/gstreamer/gstreamer.git "${REF_GSTREAMER:-main}"
	local g=$B/git/gstreamer base pkg sub
	base=$(sed -n "s/^ *version *: *'\([0-9.]*\)'.*/\1/p" "$g/meson.build" | awk 'NR == 1')
	for pkg in gstreamer1.0:gstreamer gst-plugins-base1.0:gst-plugins-base gst-plugins-good1.0:gst-plugins-good \
	           gst-plugins-bad1.0:gst-plugins-bad gst-plugins-ugly1.0:gst-plugins-ugly gst-libav1.0:gst-libav; do
		sub=${pkg#*:}; pkg=${pkg%%:*}
		# gst-libav against this build's FFmpeg when it was built first
		if [ "$pkg" = gst-libav1.0 ] && ls /work/out/media/ffmpeg/libavcodec-dev_*.deb >/dev/null 2>&1; then
			apt-get install -y -qq --allow-downgrades $(ls /work/out/media/ffmpeg/lib*.deb | grep -v -- -extra) >/dev/null
		fi
		# GStreamer main's WebRTC (plugins-bad) needs libnice >= 0.1.24; Ubuntu still has 0.1.23
		if [ "$pkg" = gst-plugins-bad1.0 ] && ! pkg-config --atleast-version=0.1.24 nice 2>/dev/null; then
			libnice
		fi
		prepare "$pkg" "$g/subprojects/$sub"
		# main's TensorFlow Lite inference element needs a newer TFLite than Ubuntu's (2.14 lacks
		# TfLiteInterpreterSetCustomAllocationForTensor): leave it off until Ubuntu catches up
		if [ "$pkg" = gst-plugins-bad1.0 ] && ! grep -rqs TfLiteInterpreterSetCustomAllocationForTensor /usr/include/tensorflow/lite/; then
			echo "  $pkg: TensorFlow Lite element left off (Ubuntu's TFLite is too old for it)"
			sed -i 's/-Dauto_features=enabled/-Dauto_features=enabled -Dtflite=disabled/' debian/rules
		fi
		build "$pkg" "${base}+git${DATE}.${REV}-1+sb4edge1" "GStreamer main $REV ($DATE)."
	done
}

# libnice, newest release (a dependency of GStreamer main, built with it into out/media/gstreamer)
libnice() {
	local tag; tag=$(git ls-remote --tags --sort=-v:refname https://gitlab.freedesktop.org/libnice/libnice.git |
		sed -n 's|.*refs/tags/\([0-9.]*\)$|\1|p' | awk 'NR == 1')
	local rev=$REV date=$DATE
	fetch libnice https://gitlab.freedesktop.org/libnice/libnice.git "refs/tags/$tag"
	prepare libnice "$B/git/libnice"
	build libnice "${tag}-1+sb4edge1" "libnice $tag (GStreamer main's WebRTC needs >= 0.1.24)."
	REV=$rev DATE=$date
}

mesa() {
	# meson's downloads from an earlier run land in Ubuntu's cargo registry and confuse its wrap rewriter on the next
	find /usr/share/cargo/registry -maxdepth 1 -type f -delete 2>/dev/null || true
	fetch mesa https://gitlab.freedesktop.org/mesa/mesa.git "${REF_MESA:-main}"
	local base; base=$(sed 's/-devel$//' "$B/git/mesa/VERSION")
	prepare mesa "$B/git/mesa"
	# Ubuntu's 26.2 packaging vs. main: the separate anti-lag Vulkan layer is gone (RADV implements
	# VK_AMD_anti_lag itself since 26.3)
	grep -q "'anti-lag'" meson.options || sed -i 's/VULKAN_LAYERS += anti-lag /VULKAN_LAYERS += /' debian/rules
	# Ubuntu builds without GLES 1 (-Dgles1=disabled). Mesa main then leaves EGL_OPENGL_ES_BIT off every EGL config,
	# and eglChooseConfig without EGL_RENDERABLE_TYPE (whose default is that bit) finds nothing: GTK3's GtkGLArea on
	# Wayland asks that way, so Flutter apps such as RustDesk opened empty, transparent windows. Keep GLES 1 on.
	sed -i 's/-Dgles1=disabled/-Dgles1=enabled/' debian/rules
	grep -q -- '-Dgles1=enabled' debian/rules
	# main needs venus-protocol 1.1.3 (virtio Vulkan driver), which Ubuntu does not package yet: let meson fetch the
	# subprojects it needs at the revisions pinned in subprojects/*.wrap. Without a wrap for libarchive (optional,
	# only for freedreno's developer tools) it stays off as in Ubuntu's build instead of being bundled.
	sed -i 's/^confflags += \\$/confflags += --wrap-mode=default \\/' debian/rules
	grep -q -- '--wrap-mode=default' debian/rules
	rm -f subprojects/libarchive.wrap
	# RADV's new performance drirc goes with the Vulkan drivers
	if grep -q '01-radv-performance' src/amd/vulkan/meson.build && ! grep -q 'drirc.d/01-radv' debian/mesa-vulkan-drivers.install; then
		echo 'usr/share/drirc.d/01-radv-performance.conf' >> debian/mesa-vulkan-drivers.install
	fi
	build mesa "${base}~git${DATE}.${REV}-1+sb4edge1" "Mesa main $REV ($DATE)."
}

qcom_va() {
	fetch qcom-va-driver https://github.com/radxa-pkg/qcom-va-driver.git "${REF_QCOM_VA:-HEAD}"
	local base; base=$(sed -n "s/^ *version *: *'\([0-9.]*\)'.*/\1/p" "$B/git/qcom-va-driver/meson.build" | awk 'NR == 1')
	# upstream ships its own debian/ (newer than Ubuntu's); use it as is
	S=$B/src/qcom-va-driver/qcom-va-driver; rm -rf "$B/src/qcom-va-driver"; mkdir -p "$S"
	rsync -a --exclude .git "$B/git/qcom-va-driver/" "$S/"
	echo "3.0 (native)" > "$S/debian/source/format"
	cd "$S"; filter_patches qcom-va-driver
	# against this build's Mesa (GBM) when it was built first
	if ls /work/out/media/mesa/libgbm-dev_*.deb >/dev/null 2>&1; then
		local m=/work/out/media/mesa
		apt-get install -y -qq --allow-downgrades $m/libgbm1_*.deb $m/libgbm-dev_*.deb $m/libegl-mesa0_*.deb \
			$m/libglx-mesa0_*.deb $m/libgl1-mesa-dri_*.deb $m/mesa-libgallium_*.deb $m/mesa-vulkan-drivers_*.deb >/dev/null
	fi
	build qcom-va-driver "${base}+git${DATE}.${REV}-1+sb4edge1" "qcom-va-driver $REV ($DATE)."
}

setup
for c in "${@:-ffmpeg gstreamer mesa qcom-va}"; do
	for c1 in $c; do
		COMPONENT=$c1
		[ -n "${RESUME:-}" ] || rm -rf "/work/out/media/$c1"
		echo "=== $(date +%T) $c1"
		case $c1 in
		ffmpeg) ffmpeg ;; gstreamer) gstreamer ;; mesa) mesa ;; qcom-va) qcom_va ;;
		*) echo "unknown component: $c1" >&2; exit 2 ;;
		esac
		ls /work/out/media/$c1
	done
done
