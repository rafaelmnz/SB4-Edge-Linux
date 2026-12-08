# AGENTS.md

Guide for AI coding agents (and people) working on this repository: Linux for the Samsung Galaxy Book4 Edge 16"
(Snapdragon X Elite X1E-84-100), packaged as a remastered Ubuntu 27.04 arm64 ISO (built from Ubuntu 26.10's ISO, every layer upgraded to 27.04).

Start here:

1. `ai/KNOWLEDGE.md` - what the hardware needs and how each part was solved, independent of Ubuntu. Read this if you
   want to redo the work another way (Fedora, Arch, NixOS, upstream patches).
2. `docs/DEVELOPMENT-NOTES.md` - the full chronological log, including dead ends and measurements.
3. `README.md` (status, credits), `INSTALL.md` (dual boot with Windows).

A single-file version of all of this plus every text source is attached to each ISO release on GitHub as
`sb4edge-ai-bundle.md` (made by `scripts/make-ai-bundle.py`).

## Layout

| Path | What |
|---|---|
| `build.sh` | Orchestrates every step in Docker (`sb4build` image from `docker/`) |
| `prepare-kernel.sh`, `build-kernel.sh`, `patches/kernel/` | Kernel v7.4-rc6 + DT series + local patch |
| `scripts-build-dtbo.sh`, `dtbo/` | Out-of-tree modules and test DT overlays |
| `extra/` | Out-of-tree drivers (EC battery/keyboard, USB-C), rebuilt packages (libcamera, libfprint) |
| `build-*.sh`, `patches/<pkg>/` | Rebuilt Ubuntu packages (cryptsetup, Resources), libssc, fastrpc |
| `build-media.sh`, `patches/media/<component>/` | FFmpeg master, GStreamer main (+ libnice), Mesa main, qcom-va-driver from upstream git with Ubuntu's packaging -> `out/media/` (`./build.sh media`) |
| `build-gnome.sh`, `patches/gnome-*` | GNOME Settings + settings daemon with the automatic brightness modes and fingerprint relabelling |
| `package/` | Every file installed onto the system, at its install path (`package/usr/lib/sb4edge/...` is installed as `/usr/lib/sb4edge/...`). See `CLAUDE.md`. |
| `build-tweaks.sh`, `debian-tweaks/` | Builds `out/sb4edge-tweaks_*.deb`: `package/`, the GNOME extensions, the `extra/` drivers as DKMS sources (`debian-tweaks/dkms/`), and the build outputs of `usbc`, `ssc`, `fastrpc` plus rEFInd and the GNOME patches; `./build.sh tweaks` (or natively, after those steps) |
| `overlay/` | Inputs that are not installed as-is: GNOME extension zips (unpacked at install), the live ISO's `grub.cfg` and live-session-only files (`overlay/live`), audio source notes |
| `remaster.sh` | Builds the ISO from Ubuntu's: installs everything above, sanity-checks the DTB, writes the ISO |
| `refind/` | Boot menu (rEFInd config, theme, GRUB build), `refind/mockup` = design drafts |
| `windows/`, `windows-files/`, `fw/`, `sensors/qcom-root` | Windows-derived firmware/config (third-party, not GPL) |
| `display/`, `fluence/` | EDID tools, VRR test; Qualcomm Fluence (mic noise suppression) tooling and notes |
| `test/` | QEMU harness: install-next-to-Windows test, rEFInd screenshots |
| `tools/`, `dev/scratch/` | Hardware test helpers; one-off development scripts |
| `docs/`, `ai/` | Notes and knowledge base |

## Building and testing

- `./build.sh` (all) or `./build.sh <step>`; needs an arm64 Docker host and ~60 GB. Long steps: run detached.
- `remaster.sh` and `build.sh` are read by bash while they run: never edit them during a build.
- The `sb4build` image is Ubuntu 27.04 (from ubuntu:26.10, suites switched to tenacious on ports.ubuntu.com).
  The kernel and its modules (`kernel`, `modules`) are built in `sb4build:kernel` (`docker/kernel`, Ubuntu 26.04): the kernel tree's host tools
  (sign-file) link libcrypto.so.3.
- QEMU (`test/qemu-test.sh`, `test/vm/run.sh install|boot`) checks boot and the dual-boot install; it cannot test
  BitLocker, the EC, audio, sensors or the fingerprint reader - those need the laptop.
- `remaster.sh` fails the build if the DTB lacks expected nodes (retimers, keyboard, battery, camera, SD card), if
  rebuilt packages / PAM settings did not land, or if DKMS did not build the five drivers for the image's kernel. Keep those checks when changing things.

## Safety rules on real hardware

- Never write to the Windows partitions or resize them from Linux; Windows is BitLocker-encrypted. Shrink C: in
  Windows only.
- Restarting the ADSP (remoteproc stop/start) or running the sensors domain with a read-only registry can reset
  the whole laptop (TrustZone). Test ADSP changes by reboot.
- Warn the user before any test that may crash or reset the machine.
- Never enroll the same finger in Linux and Windows (each deletes the other's copy); see `ai/KNOWLEDGE.md`.

## Publishing rules

- Scope: this repository holds what every Galaxy Book4 Edge owner can use (drivers, kernel and GNOME updates,
  fixes, hardware features, GNOME improvements worth proposing upstream). Tweaks for one person's apps, accounts or
  setup do not belong here (see `CLAUDE.md`, section 1).
- No personal data in the repository: no names, usernames, passwords, IP addresses, host keys, serial numbers.
  Run `scripts/check-secrets.sh <extra words...>` before every commit meant for GitHub; pass private words as
  arguments, never store them in the repo.
- Windows-derived files stay in their directories with the third-party note in README.md; decompiled Windows code
  is never committed (describe protocols instead).
- Commit messages describe what changed and why; keep `docs/DEVELOPMENT-NOTES.md` and `ai/KNOWLEDGE.md` current
  when a finding changes.
- Releases: an ISO release carries the ISO parts, kernel and `sb4edge-tweaks` packages, media tar, update script, AI
  bundle and `SHA256SUMS`. Between ISOs, an update release carries only the new `.deb` packages and `SHA256SUMS`.
  Older releases are deleted only when a new ISO release is uploaded.
