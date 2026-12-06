#!/bin/bash
# Compares this machine with the sb4edge-tweaks package and the repo. Read-only; no root needed.
#   tools/drift-check.sh        report problems (exit 1 if there are any)
#   tools/drift-check.sh -v     also list the allowed files, by reason
# Checks: package installed and as new as package/; installed files unchanged (dpkg --verify; your edits to /etc
# files are listed, not counted); sb4edge files no package owns (except tools/drift-allow); copies in /etc or your
# home folder that override packaged files; dpkg's leftover .dpkg-dist/.dpkg-old files.
set -u
cd "$(dirname "$0")/.."
verbose=; [ "${1:-}" = -v ] && verbose=1
PKGS=sb4edge-tweaks
# What goes into the package (the same list as build-tweaks.sh, which takes its version from it).
SRCS="package debian-tweaks build-tweaks.sh overlay/gnome/extensions patches/gnome-control-center
      patches/gnome-settings-daemon refind/theme/sb4edge $(echo refind/refind_*_arm64.deb) windows-files/adsp extra/usbc
      extra/samsung-galaxybook-battery extra/samsung-galaxybook-kbd extra/gb4e-typec extra/sb4-cdsp-stats extra/icc-hold"
problems=0
reported=" "
say() { printf '%s\n' "$*"; }
bad() { problems=$((problems + 1)); printf '  DRIFT  %s\n' "$*"; }
seen() { case $reported in *" $1 "*) return 0 ;; esac; return 1; }
info() { printf '  note   %s\n' "$*"; }

say "== Packages"
# shellcheck disable=SC2086
rv=0.$(git log -1 --format=%cd --date=format:%Y%m%d.%H%M -- $SRCS)
ok_pkgs=
for PKG in $PKGS; do
	inst=$(dpkg-query -W -f='${db:Status-Abbrev}${Version}' "$PKG" 2>/dev/null || true)
	case $inst in
	ii*)	iv=${inst#ii }; iv=${iv# }; ok_pkgs="$ok_pkgs $PKG"
		if dpkg --compare-versions "$iv" lt "$rv"; then
			bad "$PKG $iv is installed, the repo has changes up to $rv: ./build-tweaks.sh, then sudo apt install ./out/sb4edge-tweaks_${rv}_arm64.deb"
		else
			say "  ok     $PKG $iv installed (repo last changed: $rv)"
		fi ;;
	*)	bad "$PKG is not installed (state: ${inst:-none})" ;;
	esac
done
# Merged into sb4edge-tweaks (2026-12-06); apt removes it when the new sb4edge-tweaks is installed.
if dpkg-query -W -f='${db:Status-Abbrev}' sb4edge-tweaks-standard 2>/dev/null | grep -q '^ii'; then
	bad "sb4edge-tweaks-standard is still installed: it is part of sb4edge-tweaks now (install the new sb4edge-tweaks)"
fi
# shellcheck disable=SC2086
git diff --quiet HEAD -- $SRCS || info "the package sources have uncommitted changes"

if [ -n "$ok_pkgs" ]; then
	say "== Installed files (dpkg --verify)"
	n=0
	while read -r flags type path; do
		[ -n "$flags" ] || continue
		[ -z "$path" ] && { path=$type; type=; }
		if [ "$type" = c ]; then info "your edit: $path"; else bad "changed or missing: $path ($flags)"; fi
		n=$((n + 1))
	done < <(for PKG in $ok_pkgs; do dpkg --verify "$PKG" 2>/dev/null; done)
	[ $n -gt 0 ] || say "  ok     every packaged file is as installed"

	say "== Overrides of packaged files"
	n=0
	while read -r f; do
		case $f in
		/usr/lib/systemd/system/*|/usr/lib/systemd/user/*|/usr/lib/udev/rules.d/*|/usr/lib/tmpfiles.d/*|\
		/usr/lib/modprobe.d/*|/usr/lib/modules-load.d/*|/usr/lib/NetworkManager/conf.d/*|/usr/lib/systemd/sleep.conf.d/*|\
		/usr/lib/environment.d/*) ;;
		*) continue ;;
		esac
		e=/etc${f#/usr/lib}
		[ "${f#/usr/lib/environment.d/}" != "$f" ] && e=$HOME/.config/environment.d/${f##*/}
		if [ -e "$e" ] && ! grep -qxF "$e" <(cut -f1 tools/drift-allow); then
			if cmp -s "$e" "$f"; then bad "$e duplicates the packaged $f (identical): delete it"
			else bad "$e overrides the packaged $f (different)"; fi
			reported="$reported$e "
			n=$((n + 1))
		fi
		if [ "${f#/usr/lib/systemd/user/}" != "$f" ] && [ -e "$HOME/.config/systemd/user/${f#/usr/lib/systemd/user/}" ]; then
			bad "~/.config/systemd/user/${f#/usr/lib/systemd/user/} overrides the packaged $f"; n=$((n + 1))
		fi
	done < <(for PKG in $ok_pkgs; do dpkg -L "$PKG"; done | while read -r p; do [ -f "$p" ] && echo "$p"; done)
	for x in /usr/share/gnome-shell/extensions/*; do
		dpkg-query -S "$x" 2>/dev/null | grep -q '^sb4edge-tweaks' || continue
		u=$HOME/.local/share/gnome-shell/extensions/${x##*/}
		[ -e "$u" ] && { bad "~/.local/share/gnome-shell/extensions/${x##*/} overrides the system-wide copy"; n=$((n + 1)); }
	done
	[ $n -gt 0 ] || say "  ok     nothing in /etc or your home folder overrides a packaged file"

	say "== Units the package enabled"
	n=0
	for kind in system user; do
		R=/var/lib/systemd/deb-systemd-helper-enabled; [ $kind = user ] && R=/var/lib/systemd/deb-systemd-user-helper-enabled
		for rec in "$R"/*.wants/sb4edge-*; do
			[ -e "$rec" ] || continue
			w=${rec#"$R"/}
			if [ ! -e "/etc/systemd/$kind/$w" ]; then
				bad "$kind unit ${w##*/} was enabled by the package, but /etc/systemd/$kind/$w is missing: sudo systemctl $([ $kind = user ] && echo '--global ')enable ${w##*/}"
				n=$((n + 1))
			fi
		done
	done
	[ $n -gt 0 ] || say "  ok     every unit the package enabled is still enabled"

	say "== dpkg leftovers"
	n=0
	for c in $(for PKG in $ok_pkgs; do dpkg-query --control-show "$PKG" conffiles 2>/dev/null; done | awk '{print $1}'); do
		for s in dpkg-dist dpkg-old dpkg-new; do
			[ -e "$c.$s" ] && { bad "$c.$s (compare with $c, keep one, delete the other)"; n=$((n + 1)); }
		done
	done
	[ $n -gt 0 ] || say "  ok     no .dpkg-dist/.dpkg-old files"
fi

say "== sb4edge files no package owns"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
find /etc /usr /var/lib /boot -xdev \( -path /usr/src -o -path /usr/share/doc -o -path /var/lib/dpkg -o -path /var/lib/apt \
	-o -path /var/lib/docker -o -path /usr/lib/modules \) -prune -o \( -iname '*sb4edge*' -o -path '*sb4edge*' \) \
	\( -type f -o -type l \) -print 2>/dev/null | sort > "$T/found"
tr '\n' '\0' < "$T/found" | xargs -0 -r dpkg-query -S 2>/dev/null | sed -n 's#^[^/]*: /#/#p' | sort -u > "$T/owned"
comm -23 "$T/found" "$T/owned" > "$T/strays"
declare -A why count
mapfile -t rules < <(grep -v -e '^#' -e '^$' tools/drift-allow)
n=0
while read -r p; do
	seen "$p" && continue
	# Enable links (…/*.wants/…) are fine when they point at a unit a package installed.
	if [ -L "$p" ] && [[ $p == /etc/systemd/*/*.wants/* ]]; then
		t=$(readlink -f "$p")
		if [ -n "$t" ] && dpkg-query -S "$t" >/dev/null 2>&1; then count[enable links]=$((${count[enable links]:-0} + 1)); continue; fi
		if grep -q "^${t//./\\.}	" tools/drift-allow 2>/dev/null; then count[enable links]=$((${count[enable links]:-0} + 1)); continue; fi
		bad "$p -> ${t:-missing target} (enable link to a unit no package owns)"; n=$((n + 1)); continue
	fi
	hit=
	for r in "${rules[@]}"; do
		g=${r%%	*}; reason=${r#*	}
		# shellcheck disable=SC2053
		if [[ $p == $g ]]; then hit=$reason; break; fi
	done
	if [ -n "$hit" ]; then
		count[$hit]=$((${count[$hit]:-0} + 1)); [ -z "${why[$hit]:-}" ] && why[$hit]=$p
		[ -n "$verbose" ] && printf '  allow  %s  (%s)\n' "$p" "$hit"
	else
		bad "$p"; n=$((n + 1))
	fi
done < "$T/strays"
[ $n -gt 0 ] || say "  ok     every unowned sb4edge file is accounted for"
if [ -z "$verbose" ]; then
	for k in "${!count[@]}"; do printf '  allow  %4d  %s\n' "${count[$k]}" "$k"; done | sort -k3
fi

say ""
if [ $problems -eq 0 ]; then say "No drift."; exit 0; fi
say "$problems problem(s). Fix them in the repo first (CLAUDE.md), then on the system."
exit 1
