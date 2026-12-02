# Tidy-up plan

Status of the installed system against this repo (checked 2026-12-01), and the steps to get to the layout in
`CLAUDE.md`. Delete this file when every step is done.

## What the check found

118 installed `sb4edge-*` files were compared with the repo.

### Installed, but not in this repo

All of these are backed up in the private repo `system-tweaks` (snapshots, since 2026-12-01), so nothing is lost.
Step 1 (2026-12-01) moved the generic ones here into `package/` and deleted them from system-tweaks; the personal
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
| `/etc/systemd/user/openlogi-agent.service.d/sb4edge-fast-stop.conf` | system-tweaks (third-party app) |
| `/etc/systemd/system/sb4edge-citrix-direct.service`, `sb4edge-citrix-launchers` (+ user `.path`/`.service`) | system-tweaks |
| `sb4edge-update.service` (user unit, runs `sb4edge-apps.sh`) | system-tweaks |
| `/usr/local/libexec/sb4edge-geoclue-diag` | delete (temporary diagnostic) |
| GNOME extension changes in `~/.local/share/gnome-shell/extensions/sb4edge-tweaks-xr@sb4edge` (screenshot editor) | here (done: `.zip` rebuilt from it); remove the user copy at switch-over |

### Installed from `overlay/`, `windows/`, `display/g9/`, `refind/` and heredocs

Done in step 2 (2026-12-01): 104 files moved with `git mv` to `package/<install path>` (identical content), the
ssh host-key drop-in written by a `printf` in `remaster.sh` became a real file, and files installed at several
places are one file plus symlinks. `remaster.sh` (95 install lines) and the updater (42 embedded files) read from
`package/` and install to exactly the same places as before. Not moved on purpose: firmware and Windows-derived
files (`fw/`, `sensors/qcom-root`, `windows-files/`, `display/sb4edge-edid.bin`), build outputs (`out/`), the
rEFInd theme and EFI binaries (`refind/`), and the GNOME extension zips (unpacked at install).

### Installed copy differs from the repo

- **Machine has local values** (kept in system-tweaks, installed as `/etc/default` overrides): `/etc/default/sb4edge-wifi`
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

1. **Capture** (done 2026-12-01): generic files from system-tweaks moved into `package/`.
2. **Restructure** (done 2026-12-01): every installed file is a real file under `package/` at its current install
   path; the duplicate snapshots in system-tweaks were deleted (they matched, or differed only in comments, with
   this repo newer). Location changes were left for step 3 on purpose: they change what is installed, and only
   dpkg can remove the old copies cleanly on machines already installed.
3. **Package**: `debian/` for `sb4edge-tweaks` built from `package/` (conffiles for `/etc`, `postinst` enabling units,
   `postrm` cleaning up). In the same change: scripts from `/usr/libexec` and `/usr/sbin` to `/usr/lib/sb4edge/`
   (keep `/usr/sbin/sb4edge-fingerprint-import` as a symlink, people type it), shipped units from
   `/etc/systemd/system` to `/usr/lib/systemd/system`, drop-ins, udev, modules-load and modprobe files to `/usr/lib`,
   unit `ExecStart` paths updated; split `/etc/default` defaults (package) from local values (system-tweaks).
   `remaster.sh` installs the `.deb` instead of copying files; the updater installs it too.
4. **Switch over**: on this machine, remove the hand-installed files, install the package, check every unit and hook
   runs, compare `dpkg -L` with the old file list.
5. **Guard**: `tools/drift-check.sh` compares installed files with the package and lists strays (`sb4edge-*` files
   no package owns). Run it after every change.
