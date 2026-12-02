# Tidy-up plan

Status of the installed system against this repo (checked 2026-12-01), and the steps to get to the layout in
`CLAUDE.md`. Delete this file when every step is done.

## What the check found

118 installed `sb4edge-*` files were compared with the repo.

### Installed, but not in this repo

All of these are backed up in the private repo `system-tweaks` (snapshots, since 2026-12-01), so nothing is lost.
The generic ones still need to move here; the personal ones stay there.

| Installed file | Belongs in |
|---|---|
| `/usr/lib/sb4edge/sb4edge-wifi-band` + `/usr/lib/systemd/system/sb4edge-wifi-band.service` | here |
| `/usr/lib/sb4edge/sb4edge-fnkeys` + `/etc/systemd/system/sb4edge-fnkeys.service` | here |
| `/usr/lib/sb4edge/sb4edge-xwayland-scale` + its user unit (now in `~/.config/systemd/user`) | here |
| `/usr/lib/sb4edge/sb4edge-camera-wireplumber` + its user unit (now in `~/.config/systemd/user`) | here |
| `/usr/lib/systemd/system-sleep/sb4edge-battery-sleep` | here (done: `package/`) |
| `/etc/apt/apt.conf.d/80-sb4edge-retries`, `/etc/apt/preferences.d/sb4edge-libcamera`, `sb4edge-libfprint` | here |
| `/etc/systemd/system/geoclue.service.d/60-sb4edge-startup.conf` | here |
| `/etc/systemd/user/snap.prompting-client.daemon.service.d/80-sb4edge-notify.conf` | here |
| `/etc/systemd/user/wireplumber-wait-media.service.d/sb4edge-nonfatal.conf` | here |
| `/etc/tmpfiles.d/sb4edge-windows-media.conf` | here, as a template with the user filled in at install |
| `~/.config/environment.d/60-sb4edge-gst-decoders.conf` | here (as `/usr/lib/environment.d/`) |
| `/etc/systemd/user/openlogi-agent.service.d/sb4edge-fast-stop.conf` | system-tweaks (third-party app) |
| `/etc/systemd/system/sb4edge-citrix-direct.service`, `sb4edge-citrix-launchers` (+ user `.path`/`.service`) | system-tweaks |
| `sb4edge-update.service` (user unit, runs `sb4edge-apps.sh`) | system-tweaks |
| `/usr/local/libexec/sb4edge-geoclue-diag` | delete (temporary diagnostic) |
| GNOME extension changes in `~/.local/share/gnome-shell/extensions/sb4edge-tweaks-xr@sb4edge` (screenshot editor) | here (rebuild the `.zip`), then remove the user copy |

### Installed from heredocs in `remaster.sh` / `tools/make-update-script.sh`

These exist in the repo only as text inside a script. Each becomes a real file under `package/`:
`60-sb4edge.cfg` (GRUB), dracut `sb4edge-{edid,gpu,qrtr,slim}.conf`, plymouth `sb4edge-after-shell.conf` (x3),
`org.gnome.Shell@.service.d/sb4edge-stop-timeout.conf`, `org.gnome.Shell@gdm.service.d/sb4edge-fp.conf`,
`ssh.service.d/sb4edge-hostkeys.conf`, `tmpfiles.d/sb4edge-sensors.conf`,
`org.sb4edge.FingerprintIdentify.service`, the extension gschema, `sb4edge-windows-mount`/`-unlock`.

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

1. **Capture**: copy every generic "not in this repo" file above into `package/` and delete its copy from
   system-tweaks, so each file lives in exactly one repo. Nothing on the system changes yet.
2. **Restructure**: move `overlay/` files and the heredoc files into `package/` mirroring install paths; move scripts
   to `/usr/lib/sb4edge/` and units to `/usr/lib/systemd/`; split defaults from local values.
3. **Package**: `debian/` for `sb4edge-tweaks` (conffiles for `/etc`, `postinst` enabling units, `postrm` cleaning
   up); `remaster.sh` installs the `.deb` instead of copying files.
4. **Switch over**: on this machine, remove the hand-installed files, install the package, check every unit and hook
   runs, compare `dpkg -L` with the old file list.
5. **Guard**: `tools/drift-check.sh` compares installed files with the package and lists strays (`sb4edge-*` files
   no package owns). Run it after every change.
