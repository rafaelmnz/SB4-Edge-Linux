# Auditing SB4-Edge-Linux (read me first)

This project was developed almost entirely by an AI coding agent (Claude Code) working on real hardware with its
owner, who did the physical tests (touching sensors, plugging cables, booting Windows). Independent review by people
and other AI models is welcome. This file tells a reviewer what the project claims, where the evidence is, and which
parts deserve the closest look.

The single-file bundle `sb4edge-ai-bundle.md` (attached to every GitHub release, rebuilt with
`scripts/make-ai-bundle.py`) contains this file, `AGENTS.md`, `ai/KNOWLEDGE.md`, the development notes, and every
text source of the repository under `### FILE:` headers, followed by a manifest with the SHA-256 of every tracked file
(binaries and omitted files included), so a reviewer can work from one file and still check it against the
repository at the commit named in its header.

## Suggested review tasks

1. **Correctness of claims.** For each item in `ai/KNOWLEDGE.md` marked [verified], check that the code in the bundle
   actually does what the text says. Report contradictions between the notes and the code.
2. **Security review.** Concentrate on the "Security-sensitive parts" below. Each one weakens or touches a security
   boundary on purpose; decide whether the trade-off is sound and whether the implementation is tight.
3. **Hardware safety.** Code that writes to the embedded controller, PD controllers, retimers, the charger, or the
   ADSP. Look for writes outside the documented commands, missing bounds checks, and races.
4. **Kernel patches.** `patches/kernel/0004-sb4edge-local-changes.patch` (devicetree and driver changes) and
   `patches/sb4edge-local/*`. Check devicetree bindings, register values, and whether anything is upstreamable.
   `0011` and `0012` are ath12k fixes meant for upstream (fw stats state per request; a vdev restart counted as a
   new start); check them against the current ath12k tree.
5. **Build reproducibility.** `build.sh` and the steps it runs. Inputs are pinned (kernel commit, libfprint MR
   commit, Ubuntu packages by version); report anything fetched unpinned.
6. **GNOME Shell patching.** `sb4edge-tweaks` (`overlay/gnome/extensions/`) wraps `GObject.Object.prototype
   .connect`/`connectObject` while an extra top bar is built, and the patches applied to Ubuntu Dock and Hide Top Bar
   change their pointer handling. Look for handlers that could be removed from the wrong object, wrappers not
   restored on disable, and states where the dock or top bar could stay hidden.
7. **Alternative designs.** Where would you solve a problem differently (upstream driver instead of userspace
   helper, another distribution's packaging)? `ai/KNOWLEDGE.md` lists open problems.

## Security-sensitive parts

| Area | File(s) | What to check |
|---|---|---|
| Fingerprint certificate repair | `extra/libfprint/0001-sdcp-model-certificate-verification-fixes.patch` | The sensor's SDCP model certificate has one zeroed byte in its issuer name. The patch restores it only if the CA found by key identifier then verifies the signature over the repaired certificate, and then verifies the CA chain. Is that a sound acceptance rule, or can a forged certificate get through? Is memory handled correctly? |
| SDCP itself | libfprint MR !547 (fetched by `extra/libfprint/build.sh` at a fixed commit) | Unmerged upstream code. Packaged as-is plus the patch above. |
| Fingerprint import | `package/usr/sbin/sb4edge-fingerprint-import`, `.service`, `.pam-config` | Runs as root at boot and from `pam_exec` at every login session; there it only reports new on-chip prints. A print is bound to a user only by `sudo sb4edge-fingerprint-import` after a touch identifies it among the new prints (chip prints carry no owner). `AUTO_IMPORT=yes` in `/etc/default/sb4edge-fingerprint` restores the touch-free import to the only regular user. Check: the identify step and its timeout, the AUTO_IMPORT parsing and default, file permissions, the `--pam` fork, and the environment it runs in. |
| Fingerprint relabel | `package/usr/sbin/sb4edge-fingerprint-import --rename`, `org.sb4edge.fingerprint-rename.policy`, `patches/gnome-control-center/sb4edge-fingerprint-rename.patch` | Settings runs the helper through pkexec (auth_admin_keep) to move a print file from one finger to another. Check argument validation (finger names, user name, paths) in the root helper. |
| GNOME rebuild on update | `package/.../sb4edge-gnome-rebuild*` | An apt hook starts a root service that rebuilds gnome-control-center / gnome-settings-daemon from Ubuntu's deb-src with the patches in `/usr/share/sb4edge/patches` after Ubuntu updates them, so the features survive updates. Check that it only builds Ubuntu sources and local patches and installs only packages already installed. |
| PAM | `remaster.sh` (`pam-auth-update --enable fprintd`, `sb4edge-fingerprint`), `debian-tweaks/postinst` (`pam-auth-update --package`), `package/usr/lib/sb4edge/sb4edge-gnome-persist` | Fingerprint is accepted for login, the lock screen and sudo (one try, then password). The GDM services are edited by the persist script (token line, pam_fprintd skip in gdm-password). Since 2026-12-06 the `sb4edge-fingerprint` profile comes with `sb4edge-tweaks` on every install, including the minimal one without FPrint bindings: there `sb4edge-fingerprint-import --pam` exits 0 at once (check that a missing or broken `gi`/FPrint can never fail or delay a login), and the two fingerprint services have `ConditionPathExists` on the FPrint typelib. |
| Drivers built on the machine | `debian-tweaks/postinst`, `debian-tweaks/prerm`, `debian-tweaks/dkms/` | `postinst` runs `dkms add/build/install` for every `-sb4edge` kernel with headers, as root, and deletes hand-placed copies of the five driver files in `/usr/lib/modules/<k>/updates/` only when no package owns them and the DKMS build worked. Check the path handling of that cleanup, and that a failed build never leaves a kernel without its drivers. |
| Fingerprint login from the GDM user list | `package/usr/lib/sb4edge/sb4edge-fp-identify`, `sb4edge-fp-token`, `sb4edge-gdm-fp-overlay`, `org.sb4edge.FingerprintIdentify.conf`, `package/usr/lib/sb4edge/sb4edge-gnome-persist` | A root D-Bus service (callable by group gdm only) verifies fingers while the greeter's user list is shown and writes a one-time token; `pam_exec sb4edge-fp-token` placed *before* the normal checks in gdm-password and gdm-fingerprint accepts it (`success=done`). Check: token location/permissions/expiry (root 0600, 20 s, whole seconds, consumed once), that only a real fprintd verify-match creates it, the PAM_USER/PAM_SERVICE validation, the D-Bus policy, and the greeter-only resource overlay. gdm-password also skips common-auth's first module (pam_fprintd) via `pam_permit success=1` - check the persist script only adds it while that module really is first. |
| Windows drive unlock / rename / delete | `package/usr/lib/sb4edge/sb4edge-windows-mount`, `org.sb4edge.windows-write.policy`, `package/usr/share/nautilus-python/extensions/sb4edge-unlock-folder.py` | Root helper run through pkexec (auth_admin). `delete-folder` runs `rm -rf` on the volume: check that only listed unlocked folders on the Windows volume (never its root) are accepted, path normalisation (realpath, relative to the volume), the rename name validation, and the mount handling (bindfs allow_other, alias binds under /run/sb4edge). |
| BitLocker | `INSTALL.md`, `patches/cryptsetup` | Users are told to suspend BitLocker protectors once (`-RebootCount 1`). The cryptsetup patch skips unknown VMK metadata entries; check that it cannot misparse key material. |
| Secure Boot | `README.md`, `INSTALL.md` | Must be off (unsigned kernel). Stated openly; alternatives welcome. |
| Wi-Fi helpers | `package/usr/lib/sb4edge/sb4edge-wifi-country`, `sb4edge-wifi-country.sleep`, `80-sb4edge-wifi-country.rules` | Run as root from udev and after resume; they source `/etc/default/sb4edge-wifi` (root-owned) and pass only a two-letter `COUNTRY` (checked with a `[A-Z][A-Z]` pattern) to `iw reg set`. |
| Root services | `overlay/**/*.service`, `extra/usbc/usbc.c` | Services that run as root and talk to I2C devices or the EC. |
| HDMI sleep guard | `package/usr/lib/sb4edge/sb4edge-hdmi-sleep-guard`, `.service` | Root service: holds a sleep block while an external monitor is connected, and after the last one is unplugged with the lid closed runs `systemctl suspend` if the kernel log shows the display failure (msm_dp link training / dpu timeouts). Inputs are only DRM connector status in sysfs, logind's `LidClosed` and the kernel log; check that nothing a user writes can trigger the suspend. |
| Suspend power helpers | `extra/icc-hold/icc_hold.c`, `package/usr/lib/modprobe.d/sb4edge-ufs-hold.conf`, `package/usr/lib/systemd/system/sb4edge-aoss-cxsd-only.service` | `icc_hold` (out-of-tree, from the Galaxy Book4 Edge 14" project) takes the UFS node's interconnect paths and `ref_clk` and holds them until unloaded; its node path comes only from the modprobe option. The oneshot root service writes `1` to the debugfs file `qcom_aoss/prevent_aoss_sleep` (a fixed AOSS QMP message). Check that neither takes input from users. |
| Third-party binaries | `fw/`, `windows-files/`, `sensors/qcom-root`, `fluence/` | Firmware and configuration extracted from Samsung/Qualcomm Windows driver packages. Not built here; listed by hash in the manifest. |

## What has been tested, and how

- Tested on one Samsung Galaxy Book4 Edge 16" (X1E-84-100, BIOS P00AKX.068) by its owner, with Windows 11 on the
  same disk. Not tested on the 14" or 15.6" models.
- Tests were physical and manual (touch, listen, plug, measure) and are recorded in `docs/DEVELOPMENT-NOTES.md`
  with the observations (logs, measured values). There is no automated hardware test suite. `hw-check.sh` gathers
  a status report on a running system.
- QEMU (`test/`) covers booting the ISO and installing next to a Windows-like partition layout only.
- GNOME extensions and the dock patch are also tested in a nested headless GNOME Shell (`gnome-shell --headless
  --wayland --no-x11 --virtual-monitor ...` in a private D-Bus session) with two virtual monitors, a virtual
  pointer, and a probe extension that counts timer wakeups and "already disposed" errors; the steps and results are
  in `docs/DEVELOPMENT-NOTES.md`.
- Wakeups and battery use are measured per process (context switches, CPU time, forks via perf, D-Bus traffic,
  disk writes) on the running laptop; kernel-side questions with ftrace/kprobes.

## Known gaps and honest caveats

- Several fixes are workarounds in userspace for things the firmware does on Windows (USB-C orientation, the charger
  input switch). They work on the tested firmware; a firmware update could change behaviour.
- `[partial]` and `[open]` items in `ai/KNOWLEDGE.md` are not working or not fully working.
- The development notes are a log written during the work. Earlier entries can be superseded by later ones; the
  knowledge base reflects the final state.
- Personal data was removed from published files (names, addresses, serials, host keys). Placeholders such as
  `<lan-ip>` and "the owner" mark the removals.

## Reporting

Open an issue at https://github.com/rafaelmnz/SB4-Edge-Linux/issues. Quote the `### FILE:` path and line, say what
is wrong, and how you would check it on hardware if a test is needed. AI-generated reviews are fine; please say which
model produced them.
