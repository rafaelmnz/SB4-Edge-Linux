@AGENTS.md

# Keeping the system tidy

How changes to this laptop's system are made. These rules apply to every session (Claude or Codex) that adds,
changes or removes a tweak. If a rule gets in the way, stop and ask; do not work around it.

## 1. One source of truth

- **This repository** (`~/Claude/Ubuntu/Projects/SB4-Edge-Linux`, GitHub `rafaelmnz/SB4-Edge-Linux`, public) holds what everybody with
  a Galaxy Book4 Edge can use: drivers, kernel and GNOME updates, firmware, boot, fixes for Linux errors, hardware
  features (fingerprint renaming, the Lock/Unlock Windows folder) and GNOME improvements the owner would like to see
  in a future GNOME release (the features of Book 4 Edge Tweaks, Hide Top Bar multi-monitor, Top Bar Organizer,
  SimpleWeather, external monitor brightness): scripts, units, rules, config defaults, patches.
- **The owner's personal touch** never goes in this repo: what exists only for his own apps, accounts and way of
  working (RustDesk, Citrix, Syncthing, OneDrive, his app updater), his dotfiles, shortcuts and settings values
  (Wi-Fi country, a pinned MAC address, Windows partition UUIDs), and anything with personal data. It lives in the
  private repo `rafaelmnz/system-tweaks` (`~/Claude/Ubuntu/Projects/system-tweaks`, see its `CLAUDE.md`), installed by its own package
  `system-tweaks` or as local overrides under `/etc`.
- **The test** (rule of 2026-12-04): "would this be wanted in GNOME or Ubuntu for everyone?" goes here; "this is for
  my apps or my setup" goes to system-tweaks. A file belongs in one of the two repos, never both; something found
  in the wrong one is moved, not copied. If it is not clear, ask.
- **Few branches:** commit on `main`; no extra branches or pull requests unless asked.
- **Never edit an installed file in place** (`/usr/lib/sb4edge/*`, units, rules, `/etc/...`). Edit the repo, rebuild,
  reinstall. A quick on-machine test edit is fine only if the same change lands in the repo in the same session, and
  the installed file is then reinstalled from the repo.
- **No file generated from inside a script.** Anything installed on the system is a real file in the repo, not a
  heredoc in `remaster.sh`, `tools/make-update-script.sh` or an install script.

## 2. How things get installed

- One Debian package, `sb4edge-tweaks`, built by `./build-tweaks.sh` (natively, or `./build.sh tweaks` in the
  container; scripts in `debian-tweaks/`): `package/`, the GNOME extensions in `overlay/gnome/extensions/`, the
  out-of-tree drivers of `extra/` as the DKMS module set `sb4edge-drivers` (`debian-tweaks/dkms/`), and build
  outputs copied in by `build-tweaks.sh` (USB-C helper, libssc + iio-sensor-proxy, fastrpc, rEFInd, GNOME patches).
  The fingerprint and camera files are in it too: they only act where the rebuilt libfprint/libcamera of Ubuntu's
  extended install are (it replaced the second package `sb4edge-tweaks-standard` on 2026-12-06).
  `dpkg -L` lists every installed file, upgrades replace files, removal leaves nothing behind, and rollback means
  reinstalling the previous version.
- Install or upgrade: `sudo apt install ./out/sb4edge-tweaks_<version>_arm64.deb` (apt keeps your edits to `/etc`
  files). Never copy single files from `package/` onto the system.
- A new unit to enable goes in `debian-tweaks/units`. A file that moves or is renamed: add its old path to
  `debian-tweaks/legacy-paths`, so installed machines lose the old copy.
- Patched Ubuntu packages keep their `+sb4edge<N>` version suffix and are pinned in
  `/etc/apt/preferences.d/sb4edge-*`. The pins come from the repo too.

## 3. Where installed files go

Everything is named `sb4edge-*` (or `NN-sb4edge-*` where the order matters). Use only these places:

| What | Installed to | Notes |
|---|---|---|
| Scripts and helper binaries | `/usr/lib/sb4edge/` | The only folder for executables. Not `/usr/libexec` or `/usr/local`. A command people type gets a symlink in `/usr/bin`. One exception: `/usr/sbin/sb4edge-fingerprint-import`, called by that path from the patched GNOME Settings, polkit and PAM. |
| System services, timers, paths | `/usr/lib/systemd/system/` | `/etc/systemd/system/` is for local overrides only, never shipped files. |
| User services | `/usr/lib/systemd/user/` | Not `~/.config/systemd/user/`, except purely personal units. |
| Drop-ins for other packages' units | `/usr/lib/systemd/{system,user}/<unit>.d/sb4edge-*.conf` | |
| Sleep hooks | `/usr/lib/systemd/system-sleep/` | |
| udev rules | `/usr/lib/udev/rules.d/` | |
| tmpfiles, modules-load, modprobe | `/usr/lib/tmpfiles.d/`, `/usr/lib/modules-load.d/`, `/usr/lib/modprobe.d/` | |
| Settings read by our scripts | `/etc/default/sb4edge-<name>` | Shipped as a dpkg conffile with the defaults; your values stay across upgrades. Values for this machine are kept in system-tweaks. |
| Data, patches, firmware helpers | `/usr/share/sb4edge/` | |
| Out-of-tree drivers | `/usr/src/sb4edge-drivers-<version>/` (DKMS) | Sources from `extra/`, copied by the build; never prebuilt `.ko` files in `updates/`. |
| GNOME extension | `/usr/share/gnome-shell/extensions/` | Zipped in `overlay/gnome/extensions/`, unpacked into `sb4edge-tweaks` by the build. No per-user copy in `~/.local/share`: it silently overrides the system one. |
| Boot (GRUB, dracut, kernel hooks) | `/etc/default/grub.d/`, `/etc/dracut.conf.d/`, `/etc/kernel/postinst.d/`, `/etc/grub.d/` | These tools only read `/etc`; conffiles. |
| Files of other packages (e.g. `/etc/plymouth/plymouthd.conf`) | never shipped | Ship our version under `/usr/share/sb4edge/` and let `postinst` copy it in when needed. |

In the repo, every installed file lives under `package/` at its install path (`package/etc/default/grub.d/...` is
installed as `/etc/default/grub.d/...`), at the locations in the table above. Everything under `package/etc/` is a
conffile.
`overlay/` keeps only inputs that are not installed as-is (GNOME extension zips, the live ISO's `grub.cfg`).
`remaster.sh` installs the package into the image and `tools/make-update-script.sh` embeds it; neither copies
single repo files or build outputs any more (only firmware). When you
move or rename a file, add its old path to `debian-tweaks/legacy-paths`.

## 4. No leftovers

- No `.prev`, `.bak`, `.orig` or `mktemp` folders left in system folders or `/var/backups`. To keep a fallback,
  rely on the previous package version.
- Scratch work lives in `dev/scratch/` (git-ignored) or the session's temp folder and is deleted when the task ends.
  No work folders under `~/Documents`.
- Experiments go on a git branch, not in a copy of the repo.
- Kernels: keep the running `sb4edge` kernel, one previous `sb4edge` kernel, and Ubuntu's generic kernel as a fallback.
  Purge older ones with `apt purge`, never by deleting files in `/boot`.

## 5. Every change, in order

1. Check what is there now: `tools/drift-check.sh` (read-only, no root), `dpkg -S <path>` (who owns it), and the
   repo file it should come from.
2. Change the repo first, on `main` (a branch only for an experiment; delete it once merged).
3. Install, then verify the installed file matches the repo and the service, rule or hook actually runs (journal).
4. Remove whatever the change replaced: old script names, units, `.wants` links, drop-ins (add their old paths to
   `debian-tweaks/legacy-paths`, `-` for a retired file). `tools/drift-check.sh` must end with "No drift."
   A file that is on the system on purpose but not packaged goes in `tools/drift-allow`, with the reason.
5. Run `scripts/check-secrets.sh` before any commit meant for GitHub.
6. Tell the user what was installed or removed, by full path.

Before deleting anything outside the repo, list it and get the user's OK.
