#!/bin/bash
# Lists every file in the ISO's squashfs layers (base, standard, live): one line per file with type+mode, owner,
# size and path (link targets for symlinks), no timestamps, sorted. Compare two builds with diff:
#   tools/image-files.sh out/a.iso > /tmp/a.txt; tools/image-files.sh out/b.iso > /tmp/b.txt; diff /tmp/a.txt /tmp/b.txt
# Runs in the sb4build container (xorriso, unsquashfs); call it from the repo root on the build host.
set -euo pipefail
cd "$(dirname "$0")/.."
ISO=$1
[ -f "$ISO" ] || { echo "no such ISO: $ISO" >&2; exit 1; }
docker run --rm -v "$PWD":/work sb4build:latest bash -c '
set -euo pipefail
T=$(mktemp -d)
for l in minimal minimal.standard minimal.standard.live; do
	xorriso -osirrox on -indev "/work/$1" -extract "/casper/$l.squashfs" "$T/$l.sq" >/dev/null 2>&1 || continue
	# -lls: "mode owner/group size date time path[ -> target]"; drop date and time, keep the rest.
	unsquashfs -lls "$T/$l.sq" | awk -v l="$l" "\$6 ~ /^squashfs-root/ {
		sub(/^squashfs-root/, \"\", \$6); \$4 = \"\"; \$5 = \"\"; print l, \$0 }" | tr -s " "
	rm -f "$T/$l.sq"
done | sort -k5' _ "$ISO"
