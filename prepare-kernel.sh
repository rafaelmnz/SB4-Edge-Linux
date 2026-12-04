#!/bin/bash
# Prepares the kernel tree for build-kernel.sh: mainline v7.4-rc5 + patches/kernel (Maxim Storetvedt's Galaxy Book4
# Edge devicetree series, then this project's changes). Run inside sb4build with the source volume on /src:
#   docker volume create sb4-src
#   docker run --rm -v sb4-src:/src -v "$PWD":/work sb4build bash /work/prepare-kernel.sh
set -euo pipefail
TAG=v7.4-rc5
G="git -c safe.directory=* -c user.name=sb4build -c user.email=build@localhost"
if [ ! -d /src/linux/.git ]; then
	git clone --depth 1 -b "$TAG" https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git /src/linux
fi
cd /src/linux
$G fetch --depth 1 origin tag "$TAG" --no-tags
$G checkout -f -q "$TAG"
$G clean -fdq
$G am -q /work/patches/kernel/000[123]-*.patch
$G apply /work/patches/kernel/0004-sb4edge-local-changes.patch
# Iris (video decoder): timestamp metadata index read one past its array while seeking (UBSAN); not fixed upstream yet.
$G apply /work/patches/kernel/0005-media-iris-wrap-the-timestamp-metadata-index-right-a.patch
# Iris for VA-API (qcom-va-driver): decode-order output, larger capture pools, encoder deblocking controls,
# timestamps on error buffers, NOSHOW recycling (AV1). From qcom-va-driver's patches/ (GPL-2.0); 0006 rebased on 7.4-rc3.
for p in /work/patches/kernel/00{06,07,08,09,10}-*.patch; do $G apply "$p"; done
# ath12k (WCN7850 Wi-Fi): the fw stats counter was never reset after a miss, so every station dump blocked 6 s.
$G apply /work/patches/kernel/0011-wifi-ath12k-reset-the-fw-stats-state-before-every-re.patch
# ath12k: a channel switch (vdev restart) counted the vdev as started again, so every station dump then waited 3 s.
$G apply /work/patches/kernel/0012-wifi-ath12k-don-t-count-a-vdev-restart-as-another-st.patch
# AudioReach: let ALSA retry a rejected DSP graph open and serialize graph lifetime.
$G apply /work/patches/kernel/0013-ASoC-qcom-q6apm-propagate-graph-open-errors.patch
# ath12k: keep debugfs entries tied to the device across firmware restarts.
$G apply /work/patches/kernel/0014-wifi-ath12k-create-device-debugfs-once.patch
# The shared eDP HPD pin state now supplies bias-disable. Keep the board's pull-down.
$G apply /work/patches/kernel/0015-arm64-dts-qcom-fix-sb4edge-edp-hpd-bias.patch
# Deep sleep at EL1 (Gunyah), from github.com/n1c0la84/book4-edge-linux (Galaxy Book4 Edge 14", reached cxsd ~100 %
# at EL1): a "system-sleep-only" domain idle state; SS1 for runtime idle with DRIPS only in system suspend (DRIPS
# from runtime idle confuses TrustZone); and a far virtual-timer deadline on idle CPUs, without which Gunyah never
# lets the CPUs power down in s2idle. 0016 rebased on 7.4-rc5 (one hunk in genpd_parse_state).
for p in /work/patches/kernel/00{16,17,18}-*.patch; do $G apply "$p"; done
# GMU driver (Akhil P Oommen, "drm/msm: Attach a driver to GMU" v2, 30 Oct 2026, in qualcomm-linux/kernel-topics):
# without a driver on 3d6a000.gmu, gcc and gpucc never reach sync_state, so boot-time clocks, power domains and
# rail votes stay on and CX cannot collapse in suspend. Patch 3/8 adapted to 7.4's devm_kzalloc_obj().
for p in /work/patches/kernel/00{19,20,21,22,23,24,25,26}-*.patch; do $G apply "$p"; done
# USB MP port 1 PHY clocked (xHCI reset needs it once clk_ignore_unused is gone) and the crypto node (driver BROKEN
# in mainline, blocks interconnect sync_state) disabled.
$G apply /work/patches/kernel/0027-arm64-dts-qcom-galaxy-book4-edge-usb-mp-port1-no-crypto.patch
$G log --oneline -4
