# Tidy-up plan

Status of the installed system against this repo (checked 2026-12-01), and the steps to get to the layout in
`CLAUDE.md`. Delete this file when every step is done.

## What the check found

118 installed `sb4edge-*` files were compared with the repo.

### Installed, but not in this repo

All of these are backed up privately (snapshots, since 2026-12-01), so nothing is lost.
Step 1 (2026-12-01) moved the generic ones here into `package/` and deleted the private copies; the personal
ones stay there. Nothing installed on the laptop changed: `package/` is not installed by anything yet (step 3).

| Installed file | Belongs in |
|---|---|
| `/usr/lib/sb4edge/sb4edge-wifi-band` + `/usr/lib/systemd/system/sb4edge-wifi-band.service` | here (done) |
| `/usr/lib/sb4edge/sb4edge-fnkeys` + `/etc/systemd/system/sb4edge-fnkeys.service` | here (done; the hard-coded user is now looked up from the active session) |
| `/usr/lib/sb4edge/sb4edge-xwayland-scale` + its user unit (now in `~/.config/systemd/user`) | here (done) |
| `/usr/lib/sb4edge/sb4edge-camera-wireplumber` + its user unit (now in `~/.config/systemd/user`) | here (done) |
| `/usr/lib/systemd/system-sleep/sb4edge-battery-sleep` | here (done: `package/`) |
| `/etc/apt/apt.conf.d/80-sb4edge-retries`, `/etc/apt/preferences.d/sb4edge-libcamera`, `sb4edge-libfprint` | here (done) |
| `/etc/systemd/system/geoclue.service.d/60-sb4edge-startup.conf` | here (done, as `/usr/lib/systemd/system/geoclue.service.d/`) |
| `/etc/systemd/user/snap.prompting-client.daemon.service.d/80-sb4edge-notify.conf` | here (done, as `/usr/lib/systemd/user/...`) |
| `/etc/systemd/user/wireplumber-wait-media.service.d/sb4edge-nonfatal.conf` | here (done, as `/usr/lib/systemd/user/...`) |
| `/etc/tmpfiles.d/sb4edge-windows-media.conf` | here (done: `package/usr/share/sb4edge/templates/`, `@USER@` to fill in at install) |
| `~/.config/environment.d/60-sb4edge-gst-decoders.conf` | here (done, as `/usr/lib/environment.d/`) |
| `/etc/systemd/user/openlogi-agent.service.d/sb4edge-fast-stop.conf` | personal, not in this repository (third-party app) |
| `/etc/systemd/system/sb4edge-citrix-direct.service`, `sb4edge-citrix-launchers` (+ user `.path`/`.service`) | personal, not in this repository |
| `sb4edge-update.service` (user unit, runs `sb4edge-apps.sh`) | personal, not in this repository |
| `/usr/local/libexec/sb4edge-geoclue-diag` | delete (temporary diagnostic) |
| GNOME extension changes in `~/.local/share/gnome-shell/extensions/sb4edge-tweaks@sb4edge` (screenshot editor) | here (done: `.zip` rebuilt from it); remove the user copy at switch-over |

### Installed from `overlay/`, `windows/`, `display/g9/`, `refind/` and heredocs

Done in step 2 (2026-12-01): 104 files moved with `git mv` to `package/<install path>` (identical content), the
ssh host-key drop-in written by a `printf` in `remaster.sh` became a real file, and files installed at several
places are one file plus symlinks. `remaster.sh` (95 install lines) and the updater (42 embedded files) read from
`package/` and install to exactly the same places as before. Not moved on purpose: firmware and Windows-derived
files (`fw/`, `sensors/qcom-root`, `windows-files/`, `display/sb4edge-edid.bin`), build outputs (`out/`), the
rEFInd theme and EFI binaries (`refind/`), and the GNOME extension zips (unpacked at install).

### Installed copy differs from the repo

- **Machine has local values** (kept privately, installed as `/etc/default` overrides): `/etc/default/sb4edge-wifi`
  (country, band thresholds), `/etc/NetworkManager/conf.d/zz-sb4edge-wifi-mac.conf` (pinned MAC).
- **Machine is older than the repo** (reinstall from repo): `51-sb4edge-mic.conf`, `/usr/libexec/sb4edge-usbc`
  (built before the Dec 1 USB-C detach fix), `sb4edge-battery.conf` (dracut).

### Scripts outside `/usr/lib/sb4edge/`

`/usr/libexec/sb4edge-{backlight,bt-addr,fan,kbd-ambient,usbc}`, `/usr/sbin/sb4edge-fingerprint-import`,
`/usr/local/libexec/sb4edge-geoclue-diag`. Move to `/usr/lib/sb4edge/` and update the units that call them.

### Units shipped in `/etc/systemd/system/`

`sb4edge-{backlight,bt-addr,fan,fnkeys,hdmi-sleep-guard,sensors,usbc,windows-mount,windows-unlock,citrix-direct}`,
`sb4edge-gnome-rebuild@`. Move to `/usr/lib/systemd/system/` (the package ships them there).

## Steps

1. **Capture** (done 2026-12-01): generic files moved into `package/`.
2. **Restructure** (done 2026-12-01): every installed file is a real file under `package/` at its current install
   path; the duplicate private snapshots were deleted (they matched, or differed only in comments, with
   this repo newer). Location changes were left for step 3 on purpose: they change what is installed, and only
   dpkg can remove the old copies cleanly on machines already installed.
3. **Package** (done 2026-12-01): `./build-tweaks.sh` builds `out/sb4edge-tweaks_<version>_arm64.deb` from
   `package/` and `debian-tweaks/`. Locations moved: scripts from `/usr/libexec` to `/usr/lib/sb4edge/` (the USB-C
   helper too), shipped units and drop-ins from `/etc/systemd` to `/usr/lib/systemd`, udev, modules-load, modprobe,
   sleep.conf and NetworkManager files to `/usr/lib`. `/usr/sbin/sb4edge-fingerprint-import` stays (GNOME Settings,
   polkit and PAM call it by that path). `/etc/plymouth/plymouthd.conf` belongs to plymouth: shipped as
   `/usr/share/sb4edge/plymouthd.conf`, copied in by `postinst`. `/etc/default` files stay as conffiles. `postinst`
   removes the old hand-installed copies listed in `debian-tweaks/legacy-paths` (or moves changed ones to
   `/var/lib/sb4edge/legacy/`), enables the units in `debian-tweaks/units` on first install (a unit that was off
   stays off), reloads systemd/udev/D-Bus, and on upgrades rebuilds GRUB and the initramfs when their inputs
   changed. The updater installs the package instead of single files.
   Follow-up (2026-12-01): the fingerprint and camera files moved to a second package, `sb4edge-tweaks-standard`
   (`package-standard/`), installed in the image's standard layer next to the rebuilt libfprint/libcamera; the
   GNOME extensions are now in `sb4edge-tweaks`; `remaster.sh` installs both packages (`./build.sh tweaks` builds
   them in the container) instead of copying files.
   Follow-up (2026-12-06): one package again. `sb4edge-tweaks` holds the fingerprint and camera files (inert without
   the rebuilt libfprint; it Provides/Conflicts/Replaces `sb4edge-tweaks-standard`, which apt removes), the drivers of
   `extra/` as the DKMS module set `sb4edge-drivers` (instead of signed `.ko` files copied into `updates/`), and the
   build outputs remaster.sh and the updater used to place by hand: libssc + iio-sensor-proxy, fastrpc with the
   Windows ADSP files, rEFInd and the GNOME patches. `tools/drift-allow` lost those entries.
4. **Switch over** (done 2026-12-01 on the reference laptop): installed `sb4edge-tweaks` 0.20261201.1948. All 24
   old hand-installed copies are gone (23 removed, the old USB-C build moved aside, then deleted); unit states are as
   before (Windows mount/unlock stayed off); no failed units; 117 of 122 files identical to `package/`. The other
   five are conffiles dpkg kept: three hold this machine's values (kept privately), two only had older paths or
   comments, and `/etc/dracut.conf.d/sb4edge-battery.conf` still named `/etc/modprobe.d/`, which the next initramfs
   would have missed. `postinst` now adopts the packaged version when only moved paths or comments differ.
   Still on the laptop by hand: the per-user copies in `~/.config/systemd/user` (`sb4edge-xwayland-scale`,
   `sb4edge-camera-wireplumber`, which shadow the packaged units) and the per-user GNOME extension copy.
5. **Guard** (done 2026-12-01): `tools/drift-check.sh` (read-only, no root) checks that the installed package is as
   new as `package/`, `dpkg --verify` (your `/etc` edits listed, not counted), copies in `/etc` or the home folder
   that override packaged files, dpkg leftovers, and `sb4edge` files no package owns, except those in
   `tools/drift-allow` (state, generated files, builds not packaged yet, this machine's own settings), each with its
   reason. Its first run found six hand-installed copies the migration list missed, two retired files and a home
   folder duplicate; the list now covers them.