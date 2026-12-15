# SB4-Edge-Linux

**Samsung Galaxy Book4 Edge 16" – Linux.** Build scripts for a customised Ubuntu 27.04 (arm64) live/installer
ISO for the Samsung Galaxy Book4 Edge 16" (Snapdragon X Elite X1E-84-100), with the kernel, firmware and
userspace pieces this laptop needs.

[![Buy me a coffee](https://img.shields.io/badge/buy%20me%20a%20coffee-PayPal-ffdd00?logo=paypal&logoColor=white)](https://paypal.me/rafaelmnz)

## Download

Two kinds of [releases](https://github.com/rafaelmnz/SB4-Edge-Linux/releases):

- An **ISO release** has everything below. It stays up until the next ISO release replaces it; then the older
  releases are removed.
- An **update release**, between ISO releases, has only the new `.deb` packages (kernel and/or `sb4edge-tweaks`)
  and `SHA256SUMS`. Install it on top of the newest ISO release with `sudo apt install ./<package>.deb ...`.

An ISO release has these files:

| File | What it is |
|---|---|
| `ubuntu-27.04-sb4edge-desktop-arm64.iso.part1..3` | The installer/live ISO, split in parts |
| `sb4edge-tweaks_<version>_arm64.deb` | Every system tweak, fix, driver (DKMS) and GNOME extension of this project, as one package |
| `linux-image-…-sb4edge_…_arm64.deb`, `linux-headers-…` | The kernel; the headers are needed to build the drivers |
| `sb4edge-media_<date>_arm64.tar` | Newest video/graphics stack (FFmpeg, GStreamer, Mesa, qcom-va-driver from upstream git) |
| `sb4edge-update.sh` | Brings an existing install up to date in one step (embeds the package above) |
| `sb4edge-ai-bundle.md` | All docs and text sources in one file |
| `SHA256SUMS` | Checksums of every file |

The ISO is split in parts because GitHub limits each file to 2 GB. Download every `.part*` file plus `SHA256SUMS`, then join and check:

```sh
cat ubuntu-27.04-sb4edge-desktop-arm64.iso.part* > ubuntu-27.04-sb4edge-desktop-arm64.iso
shasum -a 256 -c SHA256SUMS      # Linux: sha256sum -c SHA256SUMS
```

(Windows: `copy /b ubuntu-27.04-sb4edge-desktop-arm64.iso.part1 + ...part2 + ...part3 ubuntu-27.04-sb4edge-desktop-arm64.iso`.)
Or build it yourself with `build.sh` (below).

**Already installed?** Install the packages of any newer update release, or run the ISO release's `sb4edge-update.sh` once with `sudo sh sb4edge-update.sh` (no reinstall),
or install just the package: `sudo apt install ./sb4edge-tweaks_<version>_arm64.deb`. It installs the system tweaks as one package, `sb4edge-tweaks` (see below; it
replaces the earlier second package `sb4edge-tweaks-standard`), keeps your settings in `/etc`, and removes the files
earlier versions placed by hand (changed ones are moved to `/var/lib/sb4edge/legacy/`). For a kernel update, download
the matching image and headers packages from the same release and put them next to the script (the drivers are built
against the headers); for the newest video/graphics stack
(FFmpeg, GStreamer, Mesa, qcom-va-driver from upstream git), put the release's `sb4edge-media_<date>_arm64.tar` there
too.

**Installing next to Windows** (shrink C: in Windows first, BitLocker recovery key, Secure Boot off): see
[INSTALL.md](INSTALL.md).

## Hardware status

| Part | Status | Notes |
|---|---|---|
| Display (2880x1800 OLED, 120 Hz) | works | brightness, VRR; brightness remembered across boots |
| Ambient light sensor | works | automatic screen brightness (GNOME, with two modes: around the slider or follow room light) and keyboard backlight (your level in normal light, one step dimmer below 10 lux, off above 40 lux as on Windows and while the display is off) |
| Keyboard, touchpad | works | keyboard backlight remembered across boots |
| Touchscreen | works | Goodix (I²C HID), 10 fingers at once |
| Wi-Fi 7 (WCN7850), Bluetooth | works | |
| Speakers (4x WSA883x), headphone jack | works | Quieter than Windows: no speaker protection on Linux, so the amplifiers stay at 0 dB; a limiter adds up to 6 dB for average sound (#17) |
| Microphones | works | Qualcomm Fluence noise suppression on the ADSP |
| Camera (OV02C10) | works | libcamera with an OV02C10 sensor helper |
| USB-C (both ports) | works | SuperSpeed in both orientations, DisplayPort alt mode, charging |
| USB-A | works | SuperSpeed |
| HDMI | works | external monitor brightness (DDC/CI) from a slider in the system menu |
| GPU (Adreno X1-85) | works | OpenGL 4.6, OpenGL ES 3.2, Vulkan 1.4 (Mesa; Mesa main with the media update) |
| NPU (Hexagon, 45 TOPS) | partial | firmware runs and is reachable (`/dev/fastrpc-cdsp`); load, temperature and firmware state in Resources (NPU page). Apps cannot use it yet: Qualcomm's runtime (QNN/FastRPC libraries) is not packaged for Ubuntu |
| Video decoding/encoding (Iris) | works | hardware H.264, HEVC, VP9, AV1 decode and H.264/HEVC encode; see [Hardware acceleration](#hardware-acceleration) |
| SD card reader | works | |
| Battery, charging, fan profiles | works | charge limit (GNOME "Preserve battery health"); the fan runs at full speed if the CPU temperature cannot be read |
| Windows (BitLocker) partitions | works | opened in Files with the BitLocker password or recovery key; the Windows drive is read-only, with *Unlock folder* / *Lock folder* in Files' right-click menu |
| Fingerprint reader | works | EgisTec 1c7a:05a1 in the power button: GNOME login and lock screen (one touch on the user list picks your account and logs in), sudo; prints stay on the sensor (SDCP) and can be shared with Windows Hello; relabel fingers in Settings |

Known issues: switching a USB-C port from DisplayPort back to USB 3 can fail until reboot; unplugging an external monitor while the lid is closed and the screens are blanked can make the built-in panel fail to come back on (the laptop is then put to sleep, see `docs/DEVELOPMENT-NOTES.md`); Secure Boot must be off
(the kernel is not signed); sleep with the lid closed uses about 1.9 W (3.7 % per hour): the CPUs and the memory
now sleep, but the chip's main power rail never collapses yet (under investigation, see `docs/DEVELOPMENT-NOTES.md`). The 14" model shares most of the devicetree but is untested.

## What the build includes

**What belongs here:** everything every Galaxy Book4 Edge owner can use: drivers, kernel and GNOME updates, firmware,
boot, fixes for Linux errors, hardware features, and GNOME improvements I would like to see in a future GNOME release.
Tweaks that exist only for my own apps and setup are not part of this repository.

- **Kernel**: mainline Linux v7.4-rc6 with Maxim Storetvedt's Galaxy Book4 Edge devicetree series and this
  project's changes (`patches/kernel`), packaged as `linux-image-7.4.0-rc6-sb4edge`, wrapped in the stubble EFI
  stub so the devicetree is chosen from the SMBIOS hardware IDs.
- **Out-of-tree drivers** (`extra/`): EC battery and keyboard, USB-C (retimers and PD controller helper), NPU load
  counter, UFS hold. They ship in `sb4edge-tweaks` as the DKMS module set `sb4edge-drivers`, built for every
  `-sb4edge` kernel whose headers are installed (`dkms status` shows them).
- **Firmware** from the Windows drivers (`fw/`, `windows-files/`): ADSP/CDSP, GPU, video codec, audio modules, and the Wi-Fi board data (only
  while Ubuntu's own `linux-firmware` lacks this board's entry; recent versions have it).
- **System tweaks as one Debian package** (`package/`, built by `build-tweaks.sh`): every script, service, udev rule,
  sleep hook, boot (GRUB, dracut, stubble) and sound/sensor setting the project installs comes as `sb4edge-tweaks`,
  together with the GNOME extensions, the drivers (DKMS), the light sensor and Fluence helpers, rEFInd, and the
  fingerprint and camera files (used where the rebuilt libfprint and libcamera of Ubuntu's extended install are;
  inert elsewhere). `dpkg -L sb4edge-tweaks` lists every file; apt updates and removes them cleanly. `tools/drift-check.sh` (read-only,
  no root) checks an installed system against the packages and the repo.
- **Audio** (`package/usr/share/alsa`, `package/usr/share/pipewire`, `package/usr/share/wireplumber`): topology, UCM
  for the four speakers, microphone setup, Fluence, and a look-ahead limiter in front of the speakers (+6 dB, peaks
  held at -1 dBFS; needs `swh-plugins`). To turn the limiter off, see the comment at the top of
  `/usr/share/pipewire/pipewire.conf.d/61-sb4edge-speaker-loudness.conf`.
- **Ambient light sensor** (`package/`: `sb4edge-sensors*`, `81-sb4edge-ssc-light.rules`): the VEML3328 sits behind the ADSP (Qualcomm Sensor Core); Qualcomm's
  `adsprpcd` serves the sensor registry, `libssc` + iio-sensor-proxy 3.9 read it, GNOME adjusts the screen,
  `sb4edge-kbd-ambient` keeps the keyboard backlight at your level in normal light, one step dimmer below 10 lux, off above 40 lux and while the display is off (`/etc/default/sb4edge-kbd-ambient`).
- **Boot**: rEFInd on the installed system (Linux and Windows), GRUB on the USB stick.
- **GNOME** (`patches/gnome-*`): Settings -> Power -> "Brightness Adjustment" chooses how the light sensor sets
  the brightness (up to 25 % around the slider, or a fixed room-light curve the slider shifts); Settings -> Power ->
  "When the Lid Is Closed" chooses Do Nothing / Sleep / Hibernate / Shut Down, on battery and plugged in; Settings ->
  Users -> Fingerprint can relabel which finger a print is. An apt hook rebuilds both packages with the patches when Ubuntu
  updates them.
- **GNOME extensions** (`overlay/gnome/extensions/*.zip`, in `sb4edge-tweaks`, enabled by default): the project's own
  `sb4edge-tweaks` (screenshot, OCR, overview, Caps/Num Lock status, dock and top bar kept hidden over chosen
  fullscreen apps), Brightness control using ddcutil (a slider
  per external monitor, with defaults tested over HDMI on a Samsung Odyssey G95NC), Hide Top Bar (Multi-Monitor,
  with fixes), SimpleWeather and Top Bar Organizer Plus. Installed system-wide only, never per user.
- Rebuilt Ubuntu packages: cryptsetup (BitLocker volumes from recent Windows 11), libcamera (OV02C10), Resources
  (Oryon CPU temperature and core count, Adreno GPU monitoring, Hexagon NPU page: compute DSP load, firmware state
  and temperature), libfprint with SDCP (`extra/libfprint`, fingerprint reader).
- **Video/graphics stack from upstream git** (`build-media.sh`, `./build.sh media`): FFmpeg master, GStreamer main
  (core, base, good, bad, ugly, libav, plus libnice 0.1.24, which its WebRTC needs), Mesa main and qcom-va-driver,
  each built with Ubuntu's own Debian packaging (Ubuntu's patches are kept where upstream does not have them yet) as
  `+sb4edge` versions in `out/media/`. Same library versions (sonames) as Ubuntu's, so the rest of Ubuntu keeps
  working on top of them; `/etc/apt/preferences.d/sb4edge-media` (in `sb4edge-tweaks`) keeps them installed when
  Ubuntu publishes its own builds. Mesa is built with GLES 1 on (Ubuntu turns it off): without it, Mesa main offers
  no EGL config to GTK3 apps that draw with GL (Flutter apps such as RustDesk opened empty windows). Rebuild any time for newer commits (`REF_FFMPEG=`, `REF_GSTREAMER=`, `REF_MESA=`,
  `REF_QCOM_VA=` pick other refs).
- **Windows programs: Wine from upstream git** (`build-wine.sh`, `./build.sh wine`, optional): Wine master (the
  nightly, ahead of the latest release) built with ARM64EC, with FEX as the emulator, as `sb4edge-wine` in
  `out/wine/`. ARM64 Windows programs run natively; x64 programs run through FEX inside an ARM64EC process (Wine's
  own DLLs stay native), and 32-bit x86 programs through WoW64. It replaces Ubuntu's `wine`, which on arm64 runs only
  ARM64 programs. Install with `sudo apt install ./out/wine/sb4edge-wine_*.deb`, then run `wine-windows-look` once
  per prefix. With the Windows partition mounted (read only), it copies Windows' own fonts into the prefix: Segoe UI,
  Tahoma, Calibri, Consolas, Segoe MDL2 icons... It also sets ClearType, Segoe UI 9 pt as the UI font, Windows' font
  substitutes, GNOME's display scale as the Windows DPI (`--dpi <n>` to change), the Wayland driver, and the
  Windows 11 look: a Windows 11 title bar (flat, 46 px caption buttons with Segoe Fluent Icons glyphs, red Close on
  hover, 1 px border; `patches/wine/0002`) and Wine's own theme redrawn like Win32 controls on Windows 11 (Windows 11
  colors, square buttons with blue hover, square checkboxes, green progress bars; `tools/wine-windows11-theme.py`).
  Per-monitor DPI as on Windows (`patches/wine/0003`, `0004`): each monitor gets the DPI of its own GNOME scale,
  Wine follows the monitor GNOME shows a window on, and per-monitor aware programs get `WM_DPICHANGED` and resize
  when moved between the laptop panel and an external monitor with another scale; the title bar and frame follow. Under GNOME
  the clipboard only syncs while a Wine window has focus (GNOME has no wlr data-control); `winecfg` -> Graphics, or
  `HKCU\Software\Wine\Drivers` `Graphics=x11`, switches to XWayland. Double-clicking an `.exe` or `.msi` opens it
  with Wine. `REF_WINE=wine-12.0` builds a release instead of master.
- **NPU load** (`extra/sb4-cdsp-stats`): a read-only module reads the Hexagon compute DSP's own load statistics from
  shared memory (never wakes the DSP) for Resources.
- **Fingerprint** (`extra/libfprint`): the EgisTec sensor only keeps enrolled prints over SDCP. libfprint MR !547
  adds SDCP to its egismoc driver; this sensor's model certificate arrives with one byte zeroed ("Microsoft
  Cor\\x00oration"), so the patch here restores exactly that byte and runs the normal full verification on the
  restored certificate (Microsoft's signature over those bytes, chain to the SDCP root). Fingerprint is enabled for sudo and login (password still works).
  Prints live on the chip and are shared with Windows: a finger enrolled in Windows Hello works for Linux login once
  its owner touches the sensor with it (`sudo sb4edge-fingerprint-import`; the chip does not record which Windows
  user enrolled a print); enrolling the same finger in both makes each system delete the other's copy (see
  [INSTALL.md](INSTALL.md)).

## Hardware acceleration

**Graphics (Adreno X1-85, Mesa 26.2 in the ISO; Mesa main, 27.0-devel, with the media update):** OpenGL 4.6,
OpenGL ES 3.2, Vulkan 1.4 (turnip, conformant). GNOME, browsers and games render on the GPU.

**Video (Iris video engine, kernel `iris` driver):** decoding and encoding are done by a dedicated block, not the GPU,
and are exposed as V4L2 devices (`qcom-iris-decoder`, `qcom-iris-encoder`). VA-API works on top of them through
`qcom-va-driver` (Ubuntu's 1.1.0: `sudo apt install qcom-va-driver`; the media update brings upstream's 1.2.0 with
HEVC Main 10 encoding and DMA-BUF import fixes), which needs the Iris patches in `patches/kernel/0006-0010` (in
kernels built from this repository; installed systems get them from the update script).

| Codec | Decode | Encode | Profiles |
|---|---|---|---|
| H.264 | yes | yes | baseline, main, high |
| HEVC (H.265) | yes | yes | main, main 10 |
| VP9 | yes | no | profile 0 (4:2:0 8-bit) |
| AV1 | yes | no | main |

- **GStreamer:** the hardware decoders are there (`v4l2h264dec`, `v4l2h265dec`, `v4l2vp9dec`, `v4l2av1dec`) but
  ranked below the software ones by `/usr/lib/environment.d/60-sb4edge-gst-decoders.conf`: GNOME's video player
  (Showtime) and the Files previewer deadlocked closing a V4L2-decoded stream with GTK's GPU video sink. The X Elite
  decodes these in software easily; delete that file to try hardware decoding again. The encoders (`v4l2h264enc`,
  `v4l2h265enc`) are used normally.
- **mpv / ffmpeg:** `mpv --hwdec=v4l2m2m-copy`, `ffmpeg -c:v h264_v4l2m2m` (also `hevc_`, `vp9_`), or VA-API:
  `ffmpeg -hwaccel vaapi -hwaccel_device /dev/dri/renderD128 -hwaccel_output_format vaapi` (4K H.264 at 40 Mbit/s:
  73 fps at 27 % of one core, output identical to software decoding).
- **Citrix Workspace** decodes in software: its bundled FFmpeg has no VA-API code.
- **Firefox** decodes H.264, VP9 and AV1 in hardware through `qcom-va-driver` (tested with Firefox Nightly 164 from
  Mozilla's apt repository: 4K H.264 holds the Iris decoder at about 11 % of one core, frames go to the compositor
  as DMA-BUFs without a copy). Nothing to set: Firefox uses VA-API on its own. Chromium is untested.

**Speed** (`tools/video-bench.sh`, on AC power, synthetic moving test pattern; CPU = % of one core, 12 cores = 1200 %):

| Task | Software | CPU | Hardware | CPU |
|---|---|---|---|---|
| Encode H.264 1080p | 183 fps (x264 veryfast) | 580 % | **411 fps** | 49 % |
| Encode H.264 4K | 58 fps (x264 veryfast) | 596 % | **152 fps** | 59 % |
| Encode HEVC 4K | 41 fps (x265 veryfast) | 966 % | **146 fps** | 54 % |
| Decode H.264 1080p | 968 fps | 496 % | 435 fps | **24 %** |
| Decode H.264 4K | 364 fps | 656 % | 167 fps | **29 %** |
| Decode HEVC 4K | 293 fps | 623 % | 245 fps | **41 %** |
| Decode VP9 1080p | 1035 fps | 329 % | 556 fps | **36 %** |
| Decode AV1 1080p | 185 fps (libaom) | 99 % | **429 fps** | 38 % |
| Transcode 4K HEVC → 4K H.264 | 53 fps | 624 % | **98 fps** | 27 % |
| Transcode 4K HEVC → 1080p H.264 | 136 fps | 642 % | **177 fps** | 72 % (scaling on CPU) |

Encoding and transcoding are 1.3-3.5x faster in hardware with a tenth of the CPU. For decoding, the 12-core CPU
can be faster on this easy test content, but hardware decodes every format well above real time (4K at 167-245 fps)
at 3-15 % of the CPU, which is what saves battery and keeps the fans quiet during playback.

## Review and reuse (people and AI models)

This project was developed with an AI coding agent (Claude Code) on real hardware. To review it, or to redo the work
another way (another distribution, upstream patches):

- [`ai/AUDIT.md`](ai/AUDIT.md): what to review, what was tested and how, the security-sensitive parts.
- [`ai/KNOWLEDGE.md`](ai/KNOWLEDGE.md): the hardware facts and how each part was solved, independent of Ubuntu.
- [`AGENTS.md`](AGENTS.md): repository layout, build and safety rules for coding agents.
- **`sb4edge-ai-bundle.md`** on each [release](https://github.com/rafaelmnz/SB4-Edge-Linux/releases): all of the
  above, the development notes and every text source in one file (~800 KB) with a SHA-256 manifest. Give it to an AI
  model as-is. Rebuild it with `scripts/make-ai-bundle.py`.

## Building

The git history was rewritten on 2026-12-06 (author identities only, same files): a clone made before that date
needs a fresh `git clone` (or `git fetch && git reset --hard origin/main`).

Needs an arm64 host with Docker (an Apple Silicon Mac works) and about 60 GB of disk.

```sh
./build.sh            # everything: container image, kernel, drivers, packages, ISO
./build.sh iso        # only the ISO step (after the others have run once)
```

Steps: `image kernel modules usbc tweaks ssc fastrpc cryptsetup resources libcamera libfprint gnome media iso`
(`tweaks` builds the two system-tweak packages; `./build-tweaks.sh` does the same without Docker; `media` builds the
video/graphics stack from upstream git, see above, and caches sources and compiler output in the `sb4media-cache`
Docker volume; `bash build-media.sh ffmpeg|gstreamer|mesa|qcom-va` inside `sb4build` builds one part). Ubuntu has no
27.04 arm64 desktop ISO, so the Ubuntu 26.10 desktop arm64 ISO is upgraded to 27.04 while remastering. It is downloaded to `iso/` on the first ISO build. The result is `out/ubuntu-27.04-sb4edge-desktop-arm64.iso`.

Write it to a USB drive (e.g. `dd if=out/ubuntu-27.04-sb4edge-desktop-arm64.iso of=/dev/rdiskN bs=4m` on macOS, or
copy it onto a Ventoy stick), turn Secure Boot off in the BIOS and boot from it.

To see exactly what a change did to the image, list the files of two builds and compare them:
`tools/image-files.sh out/a.iso > a.txt; tools/image-files.sh out/b.iso > b.txt; diff a.txt b.txt` (every file in the
three squashfs layers, without timestamps).

## Third-party files

`fw/`, `windows-files/` and `sensors/qcom-root` come from Samsung's and Qualcomm's Windows drivers for this laptop.
They are included so the image can be built, and remain the property of their owners. Upstream sources used:
Linux, quic/fastrpc, libssc, iio-sensor-proxy, libfprint, rEFInd, Ubuntu, and the GNOME extensions in
`overlay/gnome/extensions/` (each under its own license, e.g. daitj/gnome-display-brightness-ddcutil, GPL-3.0).

## Credits and references

This project builds on other people's work on this laptop and on the Snapdragon X platform:

- **Maxim Storetvedt** – Galaxy Book4 Edge devicetree series (v8, patchwork series 1177250), with Kirill A. Korinsky
  and Marcus Glocker: the base of `patches/kernel` (0001–0003).
- **hegjon – [omarchy-galaxy-book4-edge](https://github.com/hegjon/omarchy-galaxy-book4-edge)** (14"): ADSP audio
  topology, four-speaker UCM, WSA883x and PipeWire upmix rules (now in `package/`), the USB-C PD helper
  (`extra/usbc`), the Type-C retimer driver (`extra/gb4e-typec`), USB-C devicetree graph and fan curve.
- **Saddytech – [Galaxy-Book4-Edge-linux](https://github.com/Saddytech/Galaxy-Book4-Edge-linux)**: the EC battery
  driver (`extra/samsung-galaxybook-battery`), modified here.
- **ciscobugger – [book4-edge-linux](https://github.com/ciscobugger/book4-edge-linux)** (15.6"): OV02C10 libcamera
  sensor helper and tuning (`extra/libcamera`), EC command notes, DMIC clock reference.
- **Nicola Nicodemo ([n1c0la84](https://github.com/n1c0la84))** – fingerprint reader enablement on the 14" (EgisTec on usb_2)
  and the finding that it needs SDCP ([book4-edge-linux](https://github.com/n1c0la84/book4-edge-linux)).
- **libfprint – [MR !547](https://gitlab.freedesktop.org/libfprint/libfprint/-/merge_requests/547)** "Implement SDCP v2
  (including egismoc implementation)": the base of `extra/libfprint`.
- **jglathe – [linux_ms_dev_kit](https://github.com/jglathe/linux_ms_dev_kit)** and **[zensanp](https://github.com/zensanp)**'s 6.19 tree – X1E
  devkit Ubuntu images and kernel, idle-state notes
  ([Launchpad bug 2084591](https://bugs.launchpad.net/bugs/2084591)).
- **joshuagrisham – [samsung-galaxybook-extras](https://github.com/joshuagrisham/samsung-galaxybook-extras)**,
  **Maccraft123 – [it8987-qcom-tool](https://github.com/Maccraft123/it8987-qcom-tool)** and **icecream95**'s
  xle-ec-tool: Samsung/EC references.
- **Dylan Van Assche – [libssc](https://codeberg.org/DylanVanAssche/libssc)** and **Bastien Nocera –
  [iio-sensor-proxy](https://gitlab.freedesktop.org/hadess/iio-sensor-proxy)**: Qualcomm Sensor Core support
  (ambient light sensor).
- **Qualcomm – [fastrpc](https://github.com/quic/fastrpc)**; **linux-msm –
  [audioreach-topology](https://github.com/linux-msm/audioreach-topology)**,
  [hexagonrpc](https://github.com/linux-msm/hexagonrpc); **AudioReach –
  [audioreach-graphservices](https://github.com/AudioReach/audioreach-graphservices)**.
- **Xilin Wu / Radxa – [qcom-va-driver](https://github.com/radxa-pkg/qcom-va-driver)**: VA-API on the Iris V4L2
  codec (and the Iris kernel patches it needs); **[FFmpeg](https://ffmpeg.org)**,
  **[GStreamer](https://gstreamer.freedesktop.org)**, **[Mesa](https://mesa3d.org)** (freedreno/turnip) and Ubuntu's
  and Debian's packaging of them.
- **[rEFInd](https://www.rodsbooks.com/refind/)** (Rod Smith), **[stubble](https://github.com/ubuntu/stubble)**,
  **[alsa-ucm-conf](https://github.com/alsa-project/alsa-ucm-conf)**, and the mainline Linux Qualcomm maintainers.

## Buy me a coffee ☕

If this got Linux running on your Book4 Edge and saved you a few weekends of poking at device trees, you can buy me
a coffee at [paypal.me/rafaelmnz](https://paypal.me/rafaelmnz). Totally optional, but it keeps me going (and the
laptop on Linux)! Bug reports, test results from the 14" and 15.6" and pull requests are just as welcome.

## License

GPL-2.0 (see `LICENSE`), except the third-party files above.
