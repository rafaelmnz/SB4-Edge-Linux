#!/bin/bash
# Builds Wine from upstream git (master = the nightly; REF_WINE=wine-12.0 for a release) for arm64 with ARM64EC,
# plus FEX's emulator DLLs, so Windows x86, x64 and ARM64 programs all run:
#   wine  --enable-archs=arm64ec,aarch64,i386, PE side built with llvm-mingw (clang, the only ARM64EC compiler)
#   look  tools/wine-windows11-theme.py redraws Wine's Aero theme like Win32 controls on Windows 11 (every prefix);
#         patches/wine/0002 draws a Windows 11 title bar where wine-windows-look turned it on
#   FEX   libarm64ecfex.dll (x64 code inside ARM64EC processes) and libwow64fex.dll (32-bit x86 through WoW64);
#         patches/wine/0001 makes new prefixes use them instead of Windows' xtajit*.dll, which Wine does not ship.
# Run in sb4build:  ./build.sh wine  (= docker run --rm -v "$PWD":/work -v sb4wine-cache:/build sb4build:latest
#   bash /work/build-wine.sh). REF_WINE / REF_FEX pick another upstream ref (default: master / main); RESUME=1
#   reuses the last Wine build folder.
# Output: out/wine/sb4edge-wine_<wine version>+git<date>.<commit>-1_arm64.deb, installed in /usr/lib/sb4edge/wine
# with wine, wineserver, winecfg... linked in /usr/bin, the desktop entry that opens .exe/.msi files, and
# wine-windows-look (debian-wine/files). It replaces Ubuntu's wine packages (Conflicts/Provides: wine).
# Log: logs/wine.log.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
B=${WINE_BUILD:-/build}         # persistent volume when present (git trees, llvm-mingw, ccache), else scratch
[ -w "$B" ] || B=/tmp/wine
LLVM_MINGW=${LLVM_MINGW:-20261202}
REF_WINE=${REF_WINE:-master}
REF_FEX=${REF_FEX:-main}
PREFIX=/usr/lib/sb4edge/wine
J=${PARALLEL:-$(nproc)}
mkdir -p "$B/git" /work/out/wine /work/logs
exec > >(tee /work/logs/wine.log) 2>&1

step() { echo; echo "=== $* ($(date +%T))"; }

step "build dependencies"
grep -q '^Types: deb deb-src' /etc/apt/sources.list.d/ubuntu.sources ||
	sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources
apt-get update -qq
apt-get build-dep -y -qq wine >/dev/null || echo "warning: apt-get build-dep wine failed, installing the list below only"
# Wine's optional libraries (each one missing only disables a feature) and FEX's build tools.
for p in gcc g++ make flex bison gettext pkg-config ccache git cmake ninja-build nasm python3 librsvg2-bin imagemagick libxml-libxml-perl xz-utils curl unzip \
	libx11-dev libxext-dev libxrandr-dev libxi-dev libxcursor-dev libxinerama-dev libxcomposite-dev libxfixes-dev \
	libxrender-dev libxxf86vm-dev libxkbcommon-dev libxkbregistry-dev libwayland-dev wayland-protocols libegl-dev \
	libgl-dev libvulkan-dev libfreetype-dev libfontconfig-dev libgnutls28-dev libpulse-dev libasound2-dev \
	libdbus-1-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev libsdl2-dev libudev-dev libusb-1.0-0-dev \
	libpcap-dev libcups2-dev libkrb5-dev libunwind-dev libv4l-dev libpcsclite-dev libsane-dev libgphoto2-dev \
	samba-dev ocl-icd-opencl-dev libavcodec-dev libavformat-dev libavutil-dev libswscale-dev libswresample-dev; do
	apt-get install -y -qq --no-install-recommends "$p" >/dev/null 2>&1 || echo "warning: $p not available"
done
export CCACHE_DIR=$B/ccache PATH=/usr/lib/ccache:$PATH

step "llvm-mingw $LLVM_MINGW"
LM=$B/llvm-mingw-$LLVM_MINGW
if [ ! -x "$LM/bin/clang" ]; then
	curl -fsSL -o "$B/llvm-mingw.tar.xz" \
		"https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW/llvm-mingw-$LLVM_MINGW-ucrt-ubuntu-22.04-aarch64.tar.xz"
	rm -rf "$LM"; mkdir -p "$LM"
	tar -xJf "$B/llvm-mingw.tar.xz" -C "$LM" --strip-components=1
	rm -f "$B/llvm-mingw.tar.xz"
fi
# llvm-mingw after the host tools: Wine's Unix side still builds with Ubuntu's gcc.
export PATH=$PATH:$LM/bin

# fetch <dir> <url> <ref>: shallow checkout of <ref> in $B/git/<dir>; sets REV and DATE
fetch() {
	local d=$B/git/$1
	[ -d "$d/.git" ] || git init -q "$d"
	git -C "$d" fetch -q --depth 1 "$2" "$3"
	git -C "$d" checkout -q --force FETCH_HEAD
	git -C "$d" clean -qfdx
	REV=$(git -C "$d" log -1 --format=%h --abbrev=7)
	DATE=$(git -C "$d" log -1 --format=%cd --date=format:%Y%m%d)
}

step "Wine $REF_WINE"
fetch wine https://gitlab.winehq.org/wine/wine.git "$REF_WINE"
W=$B/git/wine
for p in /work/patches/wine/*.patch; do
	[ -e "$p" ] || continue
	echo "patch: ${p##*/}"; git -C "$W" apply --verbose "$p"
done
# Windows 11 look of Wine's own theme (tools/wine-windows11-theme.py), SVGs rendered with Wine's buildimage
python3 /work/tools/wine-windows11-theme.py "$W" > /dev/null
command -v magick >/dev/null && export CONVERT=magick
git -C "$W" diff --name-only -- dlls/aero.msstyles | grep '\.svg$' | while read -r f; do
	(cd "$W" && tools/buildimage "$f" "${f%.svg}.bmp")
done
echo "theme: $(git -C "$W" diff --name-only -- dlls/aero.msstyles | grep -c '\.bmp$') images redrawn"
UPSTREAM=$(sed -n 's/^Wine version //p' "$W/VERSION")          # e.g. 12.0-rc2
VERSION="${UPSTREAM//-/\~}+git$DATE.$REV-1"
echo "version $VERSION"
# RESUME=1 keeps the previous build folder (make only rebuilds what changed).
[ "${RESUME:-0}" = 1 ] && [ -f "$B/wine-build/Makefile" ] || {
	rm -rf "$B/wine-build"; mkdir -p "$B/wine-build"; cd "$B/wine-build"
	CFLAGS="-O2" CROSSCFLAGS="-O2" "$W/configure" -q --prefix=$PREFIX --disable-tests --with-mingw=clang \
		--enable-archs=arm64ec,aarch64,i386 --with-wayland --with-vulkan
}
cd "$B/wine-build"
make -s -j"$J"
D=$B/pkg; rm -rf "$D"; mkdir -p "$D"
make -s install DESTDIR="$D"

step "FEX $REF_FEX"
fetch fex https://github.com/FEX-Emu/FEX.git "$REF_FEX"
F=$B/git/fex; FEX_REV=$REV FEX_DATE=$DATE
git -C "$F" submodule update -q --init --recursive --depth 1
fexdll() {   # fexdll <triple> <target>
	rm -rf "$B/fex-$1"; mkdir -p "$B/fex-$1"
	cmake -S "$F" -B "$B/fex-$1" -G Ninja -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_TOOLCHAIN_FILE="$F/Data/CMake/toolchain_mingw.cmake" -DMINGW_TRIPLE="$1" \
		-DENABLE_LTO=False -DBUILD_TESTS=False -DBUILD_TESTING=False -DENABLE_JEMALLOC_GLIBC_ALLOC=False >/dev/null
	ninja -C "$B/fex-$1" "$2" | tail -3 >&2
	find "$B/fex-$1" -name "lib$2.dll" -print -quit
}
WINDLLS=$D$PREFIX/lib/wine/aarch64-windows
ec=$(fexdll arm64ec-w64-mingw32 arm64ecfex); wow=$(fexdll aarch64-w64-mingw32 wow64fex)
[ -f "$ec" ] && [ -f "$wow" ] || { echo "FEX DLLs not built" >&2; exit 1; }
install -m644 "$ec" "$wow" "$WINDLLS/"
"$LM/bin/llvm-strip" "$WINDLLS/libarm64ecfex.dll" "$WINDLLS/libwow64fex.dll"

step "package"
strip --strip-unneeded "$D$PREFIX"/bin/wine* "$D$PREFIX"/lib/wine/aarch64-unix/*.so 2>/dev/null || true
find "$D$PREFIX/lib/wine" -path '*-windows/*' -type f -exec "$LM/bin/llvm-strip" --strip-debug {} + 2>/dev/null || true
du -sh "$D$PREFIX"
cp -a /work/debian-wine/files/. "$D/"
chmod -R u=rwX,go=rX "$D/usr/share/sb4edge" "$D/usr/share/applications" "$D/usr/lib/sb4edge/sb4edge-wine-windows-look"
chmod 755 "$D/usr/lib/sb4edge/sb4edge-wine-windows-look"
mkdir -p "$D/usr/bin" "$D/usr/share/doc/sb4edge-wine"
for b in wine wineserver winecfg wineboot winepath winedbg winefile msiexec notepad regedit regsvr32 wineconsole; do
	[ -e "$D$PREFIX/bin/$b" ] && ln -sf "$PREFIX/bin/$b" "$D/usr/bin/$b"
done
ln -sf ../lib/sb4edge/sb4edge-wine-windows-look "$D/usr/bin/wine-windows-look"
printf 'Wine %s (git %s, %s), FEX %s (git %s, %s), llvm-mingw %s.\nSource: https://gitlab.winehq.org/wine/wine, https://github.com/FEX-Emu/FEX\nBuilt by build-wine.sh of SB4-Edge-Linux; patches in patches/wine/.\n' \
	"$UPSTREAM" "$REV" "$DATE" "$REF_FEX" "$FEX_REV" "$FEX_DATE" "$LLVM_MINGW" > "$D/usr/share/doc/sb4edge-wine/README"
cp "$W/LICENSE" "$D/usr/share/doc/sb4edge-wine/copyright"

# Runtime dependencies from the Unix-side ELF files (the PE DLLs need nothing from Ubuntu).
T=$B/shlibs; rm -rf "$T"; mkdir -p "$T/debian"
printf 'Source: sb4edge-wine\n\nPackage: sb4edge-wine\nArchitecture: arm64\n' > "$T/debian/control"
mapfile -t elfs < <(find "$D$PREFIX" -type f \( -path '*/bin/*' -o -name '*.so' \) -exec sh -c 'head -c4 "$1" | grep -q ELF && echo "$1"' _ {} \;)
SHLIBS=$(cd "$T" && dpkg-shlibdeps -O --ignore-missing-info -l"$D$PREFIX/lib/wine/aarch64-unix" "${elfs[@]}" |
	sed -n 's/^shlibs:Depends=//p') || { echo "dpkg-shlibdeps failed" >&2; exit 1; }
echo "shlibs: $SHLIBS"
# Wine dlopen()s most libraries (FreeType, fontconfig, GnuTLS, Vulkan, Wayland...): depend on the common ones.
DEPENDS="${SHLIBS:+$SHLIBS, }libfreetype6, libfontconfig1, libgnutls30t64 | libgnutls30, libvulkan1, libwayland-client0, libxkbcommon0, libegl1, libpulse0, libgstreamer-plugins-base1.0-0"
mkdir -p "$D/DEBIAN"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SIZE@/$(du -sk --exclude=DEBIAN "$D" | cut -f1)/" -e "s/@DEPENDS@/$DEPENDS/" \
	/work/debian-wine/control > "$D/DEBIAN/control"
rm -f /work/out/wine/sb4edge-wine_*.deb
dpkg-deb --root-owner-group -Zxz -b "$D" "/work/out/wine/sb4edge-wine_${VERSION}_arm64.deb"
ls -l /work/out/wine
step "done"
