# Samsung Galaxy Book4 Edge 16" on Linux: knowledge base

Distilled, distribution-independent facts from building SB4-Edge-Linux (Ubuntu 27.04 (26.04.1 before), kernel 7.4-rc6). Written
for people and AI agents who want to reproduce, verify or redo this work in another way (another distribution,
upstream patches, a different userspace). Each section: **hardware**, **what was wrong**, **the fix used here**,
**how it was verified**, **open points / alternatives**. File paths refer to this repository. The chronological log
with dead ends is `docs/DEVELOPMENT-NOTES.md`.

Confidence tags: **[verified]** tested on the 16" hardware; **[partial]** works with caveats; **[unverified]**
implemented but not tested on hardware; **[open]** not solved.

## Machine

- Samsung Galaxy Book4 Edge 16" (NP960XMB), Snapdragon X Elite **X1E-84-100** (SoC "hamoa" / x1e80100 family),
  BIOS P00AKX.068 (2026-04). The 14" (NP940XMA) shares most of the design; the 15.6" is similar.
- Internal storage is **UFS** (`/dev/sda`), not NVMe. Windows layout: ESP 260 MB (label SYSTEM), MSR, BitLocker C:,
  Recovery.
- Boots Linux with a **devicetree** (no usable ACPI for Linux). The DTB is selected at boot by the **stubble** EFI
  stub from SMBIOS CHIDs (`package/usr/share/sb4edge/hwids/*.json`, computed by `chid.py`), so one kernel image serves several models. A model whose CHIDs are in no hwids file gets no DTB: black screen,
  then a reset back to Windows (seen on the 14" until its DTB and CHIDs were added).
- **Secure Boot must be off** (the stubble-wrapped kernel is unsigned). With Secure Boot off, BitLocker measures the
  boot path: Windows asks for the recovery key once after the boot menu changes;
  `manage-bde -protectors -disable C: -RebootCount 1` then a boot via the new path reseals it.

## Kernel

- Base: mainline **v7.4-rc6** (292ac9b693fa; all 27 patches apply unchanged) + Maxim Storetvedt's Galaxy Book4 Edge devicetree series (v8,
  patchwork 1177250; `patches/kernel/0001-0003`) + local changes (`patches/kernel/0004-sb4edge-local-changes.patch`).
  `prepare-kernel.sh` applies them; `build-kernel.sh` builds Debian packages; config = Ubuntu's config ∪ arm64
  defconfig + `sb4edge.config`.
- Local changes (individually in `patches/sb4edge-local/` for the rc2 era): usb_2 for the fingerprint reader,
  i2c buses for the PD controllers / charger, ov02c10 at 26 MHz, WSA883x speaker nodes and volume cap, keyboard EC
  node, PS8830 retimers dtsi, DMIC 2.4 MHz, VA capture fixed at 4 ch + module config blobs, SD card, VRR (AVR) for
  msm eDP, platform_profile without ACPI, pmic_glink_altmode `inject` sysfs, DP data-lanes.
- **ASoC regression in 7.4-rc2** [verified, fixed upstream in rc3]: `soc_new_pcm_runtime()` allocated the rtd with
  `devm_kzalloc_flex()`, which set the `__counted_by` counter `rtd->num_components` to the array size;
  `snd_soc_rtd_add_component()` then appended after N NULL slots, so no component ever probed and the sound card
  never registered. Fix was `rtd->num_components = 0` after allocation. Not board-specific: any ASoC card on rc2.
- Out-of-tree modules (`extra/`): `samsung-galaxybook-battery` (EC battery, mailbox), `samsung-galaxybook-kbd`
  (keyboard light, Fn key, fan hwmon, platform_profile), `gb4e-typec` (retimer/orientation glue), `sb4-cdsp-stats`
  (NPU load), `icc-hold` (UFS interconnect hold across suspend), plus `usbc` (userspace PD helper). Since 2026-12-06
  the five modules ship as one DKMS module set, `sb4edge-drivers`, inside `sb4edge-tweaks`: one kbuild tree with a
  top-level Kbuild (`debian-tweaks/dkms/Kbuild`), so modpost resolves the keyboard driver's use of the battery
  driver's exported `sgb_ec_excmd()`; `BUILD_EXCLUSIVE_KERNEL="-sb4edge$"` (only the project's kernels have the DT
  nodes). They build natively against the installed headers (gcc 15.3 vs the kernel's 15.2 only warns). DKMS signs
  them with its own key, which the kernel does not trust; signatures are not enforced (no MODULE_SIG_FORCE, Secure
  Boot off), so they load with the "E" taint. Earlier releases copied signed prebuilt `.ko` files into `updates/`;
  `postinst` removes those once the DKMS build for that kernel worked.
- Idle: a third-party 6.19 tree drops CL5 + SS3 idle states to avoid idle crashes; prepared as an optional dtsi,
  **not needed so far** on 7.4.

## Embedded controller (EC)

- ENE KB9058-class EC on I2C. Two ports: **0x62** (on the bus Linux calls i2c-6 side, "simple" commands) and
  **0x64** (mailbox; Linux i2c-5 5-0064 here). ACPI ECTC `_CRS` names both.
- **Mailbox protocol** (from Windows EC2.sys `SecEne9058KbcSendExCmdFull`, IOCTL 0x30800) [verified]:
  EC RAM write `{0x40, 0, hi, lo, data}`; read = write `{0x30, 0, hi, lo}` then read 2 bytes, reply `{0x50, data}`.
  Slot byte 0xF49F (dirty mirror 0xF49E). Wait until 0xFF10 == 0, write inputs at 0xF480.., command at 0xFF10,
  wait again, outputs at 0xF480... Command length table in EC2.sys `.data` 0x14000C5A0 as `{cmd, nIn, nOut, flags}`.
  Implemented as `sgb_ec_excmd()` exported by the battery module (shared lock).
- Commands used: **0xE9** battery life extender (`{0x90,pct}` set, `{0x91,0}` get, `{0x92}` capability);
  **0xFD/0xFC** keyboard light set/get (1 byte level 0-3); **0xEE** `{0x80, mode}` performance mode
  (0x00 Optimized, 0x0A Quiet, 0x15 Performance); fan target via port 0x62 `{0x17, rpm BE32}`.
- The 0x62 command `{0x10, timeout, level}` (OpenBSD samsabi, EC2 IOCTL 0x3003C) cannot hold keyboard levels 1-2:
  the EC fades them. Use the mailbox 0xFD instead.

## Battery and charging

- Battery: EC driver from Saddytech (modified). Bug fixed: design/full capacity words were swapped ("stuck at
  82%" was really 82% health) [verified]. `qcom_battmgr` must not load (blacklist, also in the initramfs).
- Charge limit: `charge_control_end_threshold` 1-100 via mailbox 0xE9 (100 = off, written as 0). UPower accepts
  end-only, so GNOME "Preserve battery health" drives it [verified].
- Status: EC B1ST bit 3 is the ACPI _BST "charge limiting" bit. At the limit the EC sets it without the
  charge/discharge bits; the driver used to report "Charging" (GNOME showed the charging icon with Preserve battery
  health on). Fix: discharge/charge bits first, then bit 3 = "Not charging" on AC (else "Discharging") [verified].
- Torn EC reads [verified 2026-11-22]: the EC is read one byte per mailbox transaction, so a multi-byte field can
  be torn (the EC updates it between byte reads, or the keyboard/USB-C code uses the mailbox in between): the
  percentage briefly showed 4 %, 7 % or 100 % (UPower history: 61 -> 56 -> 100 -> 56). The driver now reads each
  field twice and accepts it only when both agree, and holds a jump of more than 5 % until the next 5 s poll
  confirms it. Also: energy_* (charge x design voltage) and power_now are exported, so tools that only read
  energy values (Resources showed "Design Capacity N/A") work; UPower then takes the rate from power_now.
  No EC register for the cycle count is known (Resources: "Charge Cycles N/A").
  Battery metadata (design voltage and design/full charge capacity) refreshes every minute, after wake, and when
  battery presence or AC power changes. Live charge, current, voltage and status still refresh every five seconds.
  Between metadata refreshes a typical poll reads 18 EC bytes, down from 34.
- Charging hardware: two **S2MM006** PD controllers (Samsung PDIC) at 0x33 on two I2C buses; **ISL9241** charger
  (0x09) and SBS gauge (0x0b) on i2c20. The PD controller waits for the host to close the **charger input switch**
  (cmd 0x12) after attach, as Windows EmuEc.sys does; without it a charger plugged after boot is ignored.
  `extra/usbc/usbc.c` (sb4edge-usbc service) does this [verified: 20 V / 3 A contract after replug].

## USB-C

- Per port: S2MM006 PD controller + **Parade PS8830 retimer** at 0x08 (port 0 on i2c3, port 1 on i2c7) + QMP combo
  PHY. Devicetree graph: pmic_glink -> retimer -> QMP PHY (`patches/sb4edge-local/x1-samsung-galaxy-book4-edge-retimers.dtsi`).
- The ADSP does **not** send altmode/orientation notifications on this machine, so userspace (`sb4edge-usbc`) reads
  the PD controller and pushes orientation/mode (gb4e_typec module, pmic_glink_altmode `inject` sysfs patch).
- A charger already connected when `sb4edge-usbc` starts can leave an attachment timestamp without a saved
  retimer orientation. After confirmed detach, clear the timestamp and pending PD check before polling alternate
  modes. The fix passed simulated detach and reattach tests. After installation, the stale messages stopped.
  The original port still reported no attachment until a full reboot. After that the SSD mounted on this port
  at 10 Gb/s on boot and after a hot-plug.
- **SuperSpeed** [verified, both ports, both orientations]: works on hot-plug. A device already plugged at boot
  stayed at 480M because no orientation was ever set; fix: at service start, cycle VBUS once on powered ports
  (skipped if a mounted filesystem lives behind that port, so a live USB keeps power). Note: many USB-C cables are
  USB 2.0-only; early "no SuperSpeed" results came from such cables.
- Windows programs the PS8830 from qcusbcucsi8380.sys: reset GPIO low 15 ms, high 60 ms, then regs 0x00/0x01/0x02
  (init 01/00/00, USB3 21/00/00, DP4 01|03/85/00, DP+USB 21|23/85/00) - same as Linux ps883x.
- **DisplayPort alt mode** [partial]: the S2MM006 runs Discover/Enter/Configure itself once allowed: reg 0x50 bit0
  StartAlt, bit1 ContinueAlt; pin assignment in 0x51 bits 0-2 (1 A, 2 C, 3 D, 4 E, 5 B, 6 F); progress in
  0x1A|0x57<<8. Negotiation reaches pin C + Configure ACK + HPD; msm then fails the EDID read behind a USB-C->HDMI
  adapter. [open] Switching a port from DP back to USB3 times out in `qmp_combo_reconfigure_phy` (clk imbalance in
  `qmp_combo_com_exit`), USB3 dead until reboot.
- usbcore is built in; hub autosuspend disabled (udev rule + `usbcore.autosuspend=-1`).

## USB-A, SD card, HDMI

- USB-A (a400000.usb) SuperSpeed [verified].
- SD card: sdhc_2, card detect GPIO 71 [verified, SDR104]. One bad-contact episode on insert (reseat fixed it).
- HDMI: Realtek **RTD2171** DP->HDMI bridge on DP3 (simple-bridge). Its DPCD offers only HBR2 x4 and the HDMI side is
  TMDS-only (<= 600 MHz): e.g. 5120x1440 max 75 Hz with a custom EDID override (`display/g9`).

## Display (internal OLED)

- 2880x1800 OLED, eDP, 120 Hz. EDID gets an extra 60 Hz timing (`display/make-edid.py`, loaded with
  `drm.edid_firmware` from the initramfs).
- **VRR** [verified]: msm had no VRR on X1E; the patch drives the DPU INTF **AVR** registers (downstream "Qsync"
  avr_setup/ctrl/trigger), sets `DP_MSA_TIMING_PAR_IGNORE_EN`, exposes `vrr_capable` (DPCD 0x007 bit 6 + EDID
  48-120 Hz). `msm.vrr=3` keeps AVR always on because GNOME 50 only enables VRR for fullscreen windows. Measured
  48.6 Hz idle, 120 Hz moving.
- msm PSR (`msm.psr_enabled=1`) flickers/blanks on X1E: not used.
- Brightness memory: GDM's greeter idle-dim (30%) leaked into the saved value; fixed with greeter dconf
  `idle-dim=false` + a saver service (`sb4edge-backlight` in `package/`).

## Keyboard, Fn keys, fan, performance modes

- Touchscreen: Goodix **27C6:0123**, HID over I2C on **i2c8** at 0x5d (`hid-descr-addr` 1), from the devicetree
  series; hid-multitouch, 10 contacts, 28800 x 18000 at 84 units/mm (343 x 214 mm) [verified 2026-11-16: 10 fingers
  at once]. Touchpad: 4D49:4150, 5 contacts.

- Keyboard: i2c-hid 0CF2:9050. The Fn+F9 (keyboard light) key sends **vendor report 7, usage page 0xFF00**:
  `07 65 6e 65 00 bf` ("ene", 0xBF), press only; hid-generic maps nothing. The kbd module adds a HID driver that
  catches it and steps the light 0-1-2-3. It must set `HID_QUIRK_INPUT_PER_APP` (as hid-generic does) or all
  collections merge into one input device and normal keys break [verified].
- GNOME OSD for the keyboard light comes from UPower `BrightnessChangedWithSource("internal")`.
- Fan: EC port 0x62 `{0x17, rpm BE32}`; no tachometer readable. Curve service `sb4edge-fan` (per performance mode).
- Performance modes (Windows Samsung Settings -> SABI -> ACPI SCAI PRF3 -> EC 0xEE) mapped to Linux
  `platform_profile` (quiet/balanced/performance) so power-profiles-daemon/GNOME drive it [verified echo].
- CPU: `cpufreq/boost` defaults to 0 (cap 3.8 GHz); boost OPP 4.2 GHz exists on two clusters but **schedutil never
  selects it**; the performance governor does. Geekbench 6 with boost + performance: ~2840-3010 single /
  ~14850-15100 multi (Windows class).

## Video decoding and encoding

- **Iris** video codec (`qcom,x1e80100-iris`, falls back to sm8550; node in hamoa.dtsi, disabled because the
  firmware is signed per vendor). Enabled in the board dtsi with `qcvss8380.mbn` from Samsung's Windows graphics
  driver (qcdx8380 31.0.178.0, the same package as the GPU zap shader) [verified 2026-11-16].
- Exposed as V4L2 stateful devices `qcom-iris-decoder` / `qcom-iris-encoder` (the Adreno GPU has no video engine;
  Mesa has no VAAPI driver for it). VA-API on top: Ubuntu's qcom-va-driver (`qcom_drv_video.so`, msm alias) needs
  the five Iris patches 0006-0010 (decode-order output = DEC_DISPLAY_DELAY controls, else every picture fails with
  "S_CTRL DISPLAY_DELAY ... Invalid argument"). With them [verified 2026-11-19]: ffmpeg -hwaccel vaapi 4K H.264
  40 Mbit/s 73 fps at 27 % of one core (software 380 %), output bit-identical to software for H.264 and HEVC; the
  qcom-va-driver-tests suite passes (AV1 7 cases, error recovery, encoder, VPP scaling/tone mapping as root;
  /dev/dma_heap/system is root-only). VPP overlay needs CDSP VPP, disabled in Ubuntu's build. Citrix Workspace
  (26.08 arm64) cannot use VA-API: its bundled FFmpeg libraries have the vaapi hwaccels configured but no libva code. GStreamer `v4l2h264dec`/`v4l2h265dec`/`v4l2vp9dec`/`v4l2av1dec` (rank
  primary+1, so GNOME players use them by default) and `v4l2h264enc`/`v4l2h265enc`; ffmpeg/mpv `*_v4l2m2m`
  (h264, hevc, vp9). Measured: 1080p H.264 650 fps at 32 % of one core (software: 398 %), 4K HEVC 240 fps at 43 %.
  VP9 1080p and AV1 720p decode verified (~500 fps, ~40 %). Only 4:2:0 8-bit main profiles: a VP9 profile 1 / AV1
  high (4:4:4) stream stalls or fails to negotiate (test clips from videotestsrc need format=I420).
  Works after a cold boot with the codec in the board DT (kernel 7.4rc3-2).
- Encoders: H.264 (baseline..high) and HEVC (main, main 10), NV12 input; no VP9/AV1 encode. Decoder profiles: H.264
  baseline..high, HEVC main/main 10, VP9 profile 0, AV1 main.
- Benchmark (`tools/video-bench.sh`, AC): encode 1080p H.264 411 fps / 49 % CPU (x264 veryfast 183 fps / 580 %),
  4K HEVC 146 fps / 54 % (x265 veryfast 41 fps / 966 %); decode 4K HEVC 245 fps / 41 % (avdec 293 fps / 623 %),
  AV1 1080p 429 fps (libaom 185); transcode 4K HEVC -> 4K H.264 hw->hw 98 fps / 27 % (sw 53 fps / 624 %). On easy
  synthetic content the 12-core CPU decodes faster but uses 10-20x the CPU time.
- GPU: Adreno X1-85 with Mesa 26.2.6: OpenGL 4.6, OpenGL ES 3.2, Vulkan 1.4 (turnip, conformant) [verified].
  Mesa 26.3.0 benchmarked against it (glmark2/vkmark): not faster (equal at native resolution, lower at 800x600),
  same API versions; the ISO keeps Ubuntu's 26.2.6.
- **Mesa main needs `-Dgles1=enabled`** [verified 2026-12-04, Mesa main `88cac0c`]: built with Ubuntu's
  `-Dgles1=disabled`, Mesa main leaves `EGL_OPENGL_ES_BIT` off every EGL config (26.2.6 with the same flag still set
  it). `eglChooseConfig` without `EGL_RENDERABLE_TYPE` (default: that bit) then returns 0 configs, which is how GTK3's
  GtkGLArea asks on Wayland: Flutter apps (RustDesk) opened transparent windows ("Failed to initialize GLArea: No
  available configurations for the given pixel format"). `build-media.sh` switches GLES 1 on; GTK3's request then
  gets 45 configs (15 with alpha).
- Browsers: Firefox can use V4L2-M2M through the system libavcodec (Mozilla bug 1833354) - untested here; the
  Nightly build tested lacks its v4l2test probe helper.

## Audio

- ADSP AudioReach. Four speakers: **WSA883x** (not WSA884x as in early DTs) at SoundWire addr 1/2 on two masters
  (tweeters / woofers). Topology `X1E80100-GalaxyBook4Edge-tplg.bin`, four-speaker UCM (`overlay/audio`), PipeWire
  upmix. Volume cap raised (mainline -3 dB ~ half of Windows loudness). ALSA finds the UCM through a link named
  after the card's long name (`conf.d/x1e80100/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook4Edge-2.1-<board>.conf`); a
  board without a link (each region/keyboard SKU has its own, e.g. NP960XMA_KB1US) falls back to the stock
  Qualcomm profile and only shows Dummy Output.
- **Loudness vs Windows** (issue #17) [verified 2026-12-14]: every gain is at its cap: the four PA Volume controls
  at 17 (TLV 0 dB; the amplifier's range goes to +18 dB at 29-31), WSA/WSA2 RX digital at 84 (0 dB of 124). Mainline
  caps PA at 6 (-3 dB) "until we have active speaker protection". Windows runs Qualcomm speaker protection on the
  ADSP (VI sense: the VISENSE and WSA_SPKR_VI controls exist, unused on Linux), which lets it drive the amplifiers
  harder; without speaker resistance/thermal parameters (in Samsung's Windows audio calibration) Linux can't do
  the same safely. What ships instead: a PipeWire smart filter (WirePlumber inserts it in front of the Speaker
  sink only) with swh's fast look-ahead limiter per speaker pair, input gain +6 dB, limit -1 dBFS, release 0.1 s,
  5 ms latency. Measured offline: -20 dBFS sine -> -14 dBFS; 0 dBFS -> -1 dBFS with no overshoot. Peak level at the
  amplifiers is unchanged, average level up to +6 dB (more heat in the coils than before, far less than raising
  the PA cap). PipeWire's builtin filter-graph has no limiter (biquads, gain, convolver, clamp only).
- A DSP-rejected graph open on resume led to repeated format errors because the driver cached the rejected
  graph. Patch 0013 returns the open error to ALSA and drops the failed graph so a later open can retry.
- Headphone jack (wcd938x) [verified]. A UCM include missing from Ubuntu's alsa-ucm-conf made alsaucm reject the
  whole profile: ship a local copy.
- Microphones [verified]: DMIC0 + DMIC1 only. The VA capture graph only starts with **4 channels** (patched BE fixed
  at 4 ch so 2-ch works); WirePlumber maps 4 ch to FL FR AUX0 AUX1. DMIC clock **2.4 MHz** (4.8 MHz gave
  broadband noise). Gain via UCM (VA_DEC0/1 volume 116). Noise suppression: either PipeWire WebRTC echo-cancel or
  Qualcomm **Fluence** on the ADSP with Samsung's calibration (`fluence/`, needs Qualcomm's adsprpcd; see
  `fluence/NOTES.md`).

## Camera

- OmniVision **OV02C10** on CCI0 + CAMSS (csiphy register size must be 0x2000; 0x1000 oopses in csiphy_reset),
  26 MHz clock [verified ~32 fps 1080p].
- libcamera needs an OV02C10 sensor helper (black level 4096, analogue gain linear) and a tuning file
  (`extra/libcamera`). libcamera 0.7 soft-ISP bug: black level subtracted after AWB gains -> magenta image in dim
  light; patched to subtract before gains.
- Keep distribution updates from replacing the rebuilt libcamera (hold + pin).

## Wireless

- Slow first connection after boot: ath12k (WCN7850, self-managed regulatory) starts a firmware 11d scan to learn the
  country; while it runs every scan request fails as busy, and NetworkManager backs off (boot of 2026-11-22: Wi-Fi
  ready 12.7 s, country from beacons 19.9 s, first connect attempt 28.9 s). `iw reg set XX` would stop the 11d scan
  (ath12k_reg_notifier, regdom_set_by_user) but needs CONFIG_ATH_REG_DYNAMIC_USER_REG_HINTS (depends on
  CFG80211_CERTIFICATION_ONUS), off in Ubuntu's config. Now on in sb4edge.config; out/ath12k.ko built with it. A udev
  rule (80-sb4edge-wifi-country.rules) runs `iw reg set $COUNTRY` from /etc/default/sb4edge-wifi when the radio
  appears (also in the initramfs). The cfg80211 ieee80211_regdom option does not reach self-managed radios (they are
  notified only of user hints made after they register).
- Scans are slow on WCN7850 (measured while connected: full 13.7 s, 5 GHz only 5.7 s; 6 GHz and DFS channels are
  passive). NetworkManager's bgscan for multi-AP networks (simple:30:-65:300) scans every 30 s while the signal is
  below -65 dBm, which shows as 100-170 ms latency spikes. For a 5 GHz network, `nmcli con modify <name>
  802-11-wireless.band a` shortens both the connect scan and the background scans.
- After s2idle the firmware restarts with regdomain WORLD (wpa_supplicant: REGDOM-CHANGE init=DRIVER type=WORLD) and
  its 11d scan; the udev rule does not fire (no new phy), and every auth then timed out ("send auth ... try 3/3",
  CONN_FAILED) for 5+ minutes (2026-11-24). /usr/lib/systemd/system-sleep/sb4edge-wifi-country re-sends COUNTRY on
  resume; it first sets another country because cfg80211 drops a user hint equal to the current one, which would
  never reach ath12k_reg_notifier. Tested while connected: the driver applied CA then US, no disconnect. The
  resume hook waits for both requests in the foreground so they complete before systemd ends the sleep service.
- Patch 0014 creates the device-level debugfs files once per SoC directory so firmware restart can reuse them.
- MAC: the board data has no MAC, so the firmware picks a new 00:03:7f:12:xx:xx each boot (ethtool -P changes too).
  Captive portals then ask to log in after every restart. zz-sb4edge-wifi-mac.conf sets
  wifi.cloned-mac-address=stable (per network, from /var/lib/NetworkManager/secret_key).
- Power save: Ubuntu's /etc/NetworkManager/conf.d/default-wifi-powersave-on.conf (wifi.powersave=3) sorts after any
  "99-..." file, so ours must be named zz-sb4edge-wifi-powersave.conf (=2). With power save on, ath12k loses beacons.

- Wi-Fi WCN7850 (17cb:1107, board-id 255): linux-firmware lacks the board entry; reuse the shared board-id 255
  data in a board-2.bin entry (`ath12k-board2-add.py`). Samsung's Windows bdwlan.elf crashes the firmware.
- Bluetooth: needs a stable public address set at boot (`package/usr/lib/sb4edge/sb4edge-bt-addr`, mgmt socket).

## Ambient light sensor

- **Vishay VEML3328** on the ADSP **sensor island** (SSC I2C 7, addr 0x10), powered by LDO15_B. Not visible to
  Linux I2C: read through the Qualcomm Sensor Core (QMI over QRTR) [verified: 3.24 lux = Windows].
- The ADSP sensors domain needs userspace to serve its filesystem: `/vendor/etc/sensors/sns_reg_config` (fixed
  path) and a **writable** registry. With the read-only hexagonrpcd it asserts in `sns_registry_sensor.c:279`, the
  ADSP crashes and **TrustZone resets the whole laptop**. Use Qualcomm's `adsprpcd sensorspd adsp` (full apps_std).
  Config from the Windows driver package (`sensors/qcom-root`), CRLF stripped, config mtimes set to 1719256666.
  Must start at boot, before the sensor drivers probe.
- Location: **centre of the top bezel** (a torch there reads 250-320 lux against 6-9 lux room light) [verified
  2026-11-16].
- SSC data type is **"color"** (not "ambient_light" or "rgb"). Event floats: lux, CCT, x, y, raw.
- Userspace: libssc 0.4.4 (patched data-type override) + iio-sensor-proxy 3.9 (first with SSC). GNOME auto
  brightness works. Keyboard rule (Samsung's): light off above 100 lux, on below 50 lux, 3 s debounce.
  gsd-power bug: after an iio-sensor-proxy restart it never re-claims the sensor until re-login.
  iio-sensor-proxy patched (patches/iio-sensor-proxy): client_vanished_cb no longer aborts on a missing client table
  (crashed twice on the installed laptop); the drop-in restarts it on failure (gsd still needs a re-login after that).
- Stock GNOME auto brightness: gsd sets the light at the last slider change as 2/3 of full scale and scales
  linearly with lux, unbounded (6 -> 25 lux took the screen from 16 % to 93 %). gnome-shell applies
  `target + slider - 50 %`. Patches here (`patches/gnome-settings-daemon`, `patches/gnome-control-center`) add
  `ambient-mode` to `org.gnome.settings-daemon.plugins.power`: **adjust** (default; at most +-`ambient-adjust-range`
  = 25 % around the slider, limit reached at 8x brighter/darker, log scale) and **curve** (fixed log lux ->
  brightness curve 1:8, 5:20, 20:35, 80:50, 300:65, 1000:80, 5000:100 %). Settings -> Power shows "Brightness
  Adjustment" (Around the Slider / Follow Room Light) under Automatic Screen Brightness [verified: slider 47 %,
  25 lux -> 963 vs 705 raw]. Proposed upstream to GNOME.
- Lid close: stock GNOME Settings has no lid option (GNOME removed it); the gsd keys lid-close-battery-action /
  lid-close-ac-action still work. `patches/gnome-control-center/sb4edge-lid-close.patch` adds "When the Lid Is
  Closed" (On Battery Power / When Plugged In: Do Nothing, Sleep, Hibernate, Shut Down; the last two only when
  possible unattended) to Settings -> Power [verified on the laptop since 2026-11-18; in the ISO since 2026-11-23].
  With an external monitor connected logind treats the laptop as docked and ignores the lid.

## Fingerprint reader

- **EgisTec ETU905A80-E**, USB **1c7a:05a1**, firmware 9050.1.2.32, in the power button, on **usb_2** (enable
  usb_2 + its HS PHY behind the eUSB repeater in the DT). libfprint driver `egismoc`, match-on-chip, 10 touches.
- Without **SDCP** the chip keeps no print: enrollment completes but the next open lists 0 prints and fprintd
  deletes the enrollment [verified]. libfprint **MR !547** (SDCP v2 for egismoc, unmerged) fixes it.
- This sensor's SDCP model certificate arrives with **one byte zeroed** in the issuer ("Microsoft Cor\x00oration"),
  so OpenSSL cannot build the chain and the CA signature fails on the received bytes. Fix (`extra/libfprint` patch):
  only on "unable to get local issuer certificate", and only when that byte sequence occurs once, restore the byte
  and run the same X509_verify_cert (X509_STRICT, no time check, same truststore) on the restored certificate
  [verified 2026-11-18: "model certificate verified once its zeroed issuer byte was restored", prints listed].
  (Until 2026-11-18 the fallback checked the signature by key identifier and then verified only the CA's chain.)
  Plus a double free on the verification error path in the MR.
  The device MAC check passes on the received bytes, so the damage is in the sensor's stored certificate.
- **Prints are stored on the chip and shared with Windows.** fprintd's enroll duplicate check deletes on-chip prints
  it does not know, so enrolling the same finger in Linux deletes the Windows Hello copy; Windows then drops the
  Linux one. A Linux-enrolled print is not usable by Windows (Windows Hello keeps its own database). Solution here:
  enroll in Windows Hello; `sb4edge-fingerprint-import` records an unknown chip print (SDCP enrollment ID) as an
  fprintd print of a Linux user [verified: unlock in Linux, Windows Hello still works, both ways after reboots].
  Chip prints carry no owner (list_prints: username/description empty, finger UNKNOWN), so since 2026-11-18 a print
  is bound only after the user touches the sensor (identify_sync over the new prints; egismoc supports IDENTIFY).
  Boot service and pam_exec only report new prints, unless AUTO_IMPORT=yes in /etc/default/sb4edge-fingerprint
  (the old touch-free import: every new print -> the only regular user; a shared Windows Hello would give another
  person's finger this account, sudo included - independent review, 2026-11-18).
- Rest the finger; pressing is a power-button press.
- Windows Hello names prints 1, 2, 3, not by finger, so imported prints get a guessed finger. Relabel with
  `sb4edge-fingerprint-import --rename FROM TO USER` or the pencil button per print in Settings -> Users ->
  Fingerprint (GNOME Settings patch; polkit action `org.sb4edge.fingerprint-rename`, admin) [verified].
- Power: USB autosuspend for the reader (udev, 2 s delay) saves about 0.5 W at idle with no extra unlock delay
  [verified: 3.3-3.6 W vs 4.0-4.4 W, battery, screen at 30 %].
- **Login from the GDM user list with one touch** [verified 2026-11-21]: GDM runs PAM only after a user is chosen.
  `sb4edge-fp-identify` (root, D-Bus `org.sb4edge.FingerprintIdentify`, callable by group gdm) verifies the finger
  against each user with prints while the greeter's list is shown (only while that session is active); a match
  releases the reader, writes a one-time token (`/run/sb4edge/fp-token/USER`, root 0600, valid 20 s, whole seconds
  since boot) and emits Identified; a greeter-only `loginDialog.js` overlay selects that user and
  `pam_exec sb4edge-fp-token` (in gdm-password and gdm-fingerprint, before the normal checks) accepts the token once.
  With several users, a finger that does not match the user being tried moves on to the next: touch again.
- **Ubuntu PAM quirk:** `common-auth` starts with `pam_fprintd` (timeout 10, one try), and GDM's gdm-password includes
  it while GDM also runs its background gdm-fingerprint service: both claim the reader when a prompt starts
  (fprintd "Device was already claimed"). The password one usually wins and stops listening once text is typed, so
  the lock screen ignored the finger with text in the field. gdm-password now skips exactly that module
  (`auth [success=1 default=ignore] pam_permit.so` before `@include common-auth`, only while it is the first auth
  line); the background service then always has the reader [verified]. sudo/polkit keep fingerprint.
  `package/usr/lib/sb4edge/sb4edge-gnome-persist` maintains these PAM lines across upgrades.

## Boot

- Live ISO: Ubuntu's ISO remastered (`remaster.sh`): own GRUB (`refind/build-grub.sh`, silent) as the ESP boot
  program; casper; ISO9660 partition offset 16 so the ISO partition is mountable (persistence).
- Installed: **rEFInd** on the internal ESP, kept first in BootOrder by a service; GRUB hidden; Windows tile points at
  `\EFI\Microsoft\Boot\bootmgfw.efi`. rEFInd starts on the last OS booted (no `default_selection`; `use_nvram false`
  keeps that in `EFI/refind/vars` on the ESP); `default_selection Ubuntu` had made it always pick Ubuntu. Never leave a `vmlinuz-*` copy in /boot during kernel installs (update-grub
  picks it up as the default).
- Installer: "Install alongside Windows" works once C: is shrunk in Windows (the installer cannot resize BitLocker).
  A leftover `/cdrom` directory in the squashfs crashed the installer (configure_apt) - remove it after remastering.
- Kernel parameters `clk_ignore_unused pd_ignore_unused` are NOT needed since kernel 7.4rc5-2 (2026-12-03; removed in
  `zz-sb4edge-kernel.cfg`): the board left USB MP port 1's PHY unused, so the xHCI reset timed out once its boot clocks
  were gated (patch 0027 gives it the PHY); and gcc/gpucc/interconnects now reach sync_state (GMU driver, crypto node
  off). Before that they were required: without them xhci-hcd.4.auto fails to probe
  (-110) and idle power does not improve (5.12 vs 4.99 W) [verified]. `mem_sleep_default=s2idle` (7.4-rc4 also offers deep, which returns immediately on
  this machine). `sb4edge-hdmi-sleep-guard` keeps the laptop from suspending with an HDMI adapter attached, since
  unplugging it during/after sleep crashed the machine.
- Lid closed + last external monitor unplugged while the screens were blanked (idle): mutter lights the eDP panel again
  with the lid shut and the modeset fails (msm_dp `Failed link training` rc=-104, then dpu `vblank timeout` /
  `frame done timeout`); gnome-shell stays frozen, so gsd never suspends and the power key does nothing (one case,
  2026-12-05). The same unplug with the screens on worked. `sb4edge-hdmi-sleep-guard` checks the kernel log 6 s after
  such an unplug and runs `systemctl suspend` if those errors appear and the lid is still closed. Whether the panel
  really cannot train with the lid shut (EC cutting panel power?) is not verified; whether the resume recovers the
  display is untested.
- On battery, two completed s2idle cycles on 7.4-rc4 used about 11 percentage points per hour combined. The Wi-Fi
  PCIe L2 acknowledgement timed out in both. The host driver continues link shutdown after that timeout. The EC
  battery driver now drains its five-second poll before suspend and queues a fresh read on resume. To check actual
  platform sleep, compare pre/post entries and ticks in `journalctl -t sb4edge-sleep-stats` with UPower charge
  history after the first two post-resume polls. On this X1E the counter runs at 19.2 MHz. Divide the tick delta by
  19,200,000 for seconds in each firmware state. Overlapping states should be interpreted separately.
- A 7.4-rc5 closed-lid cycle on 2026-11-30 used about 37 percentage points in 2 h 57 min. The firmware AOSD,
  CXSD, and DDR counters stayed at zero. The cause of the stalled platform sleep states is still open.
- Closed-lid sleep draws ~2.5 W (5 %/h; 2026-12-02 overnight: 95->86 % in 106 min) because AOSD/CXSD/DDR never
  increment. Ruled out with 1-3 min s2idle rounds (`echo freeze > /sys/power/state`, counters read before/after)
  [verified 2026-12-02]: Wi-Fi PCI device removed, Bluetooth rfkill-blocked, both; USB autosuspend on; no audio PCM
  open; one boot without `clk_ignore_unused pd_ignore_unused`; one boot without the light-sensor services; one boot
  without any sb4edge ADSP userspace (Fluence + sensors); one boot with ADSP and CDSP never started
  (`module_blacklist=qcom_q6v5_pas`). Linux does enter the system domain's idle state: `pm_genpd`
  `power-domain-system` S0 usage +1, rejected +0 per sleep. So a vote on the application-processor side (a driver's
  power-domain, interconnect or regulator vote, or GDSCs left on with no consumer, e.g. gcc_usb30_tert_gdsc,
  gcc_usb3_mp_ss1_phy_gdsc, gcc_ufs_mem_phy_gdsc) or the AOP/TZ firmware keeps RPMh from CX collapse. The ADSP wakes
  ~106/s in every case with it running, even with no sb4edge daemon on it: firmware or kernel clients, not the cause.
  The PCIe "Timeout waiting for L2 entry" is a warning only: `dw_pcie_suspend_noirq` still stops the link and powers
  the host off.
- **Deep sleep, state of 2026-12-03** [verified overnight]: kernel 7.4rc5-2 = 7.4-rc5 + patches 0016-0018 (genpd
  `system-sleep-only`, SS1 for runtime idle + DRIPS for suspend only, far virtual-timer deadline on idle CPUs under
  Gunyah) and 0019-0027 (GMU driver v2 series so gcc/gpucc reach sync_state, crypto node off because CRYPTO_DEV_QCE is
  BROKEN, USB MP port-1 PHY). No `fw_devlink.sync_state=timeout` and no ignore_unused needed: every `state_synced` is 1.
  `icc_hold` on the UFS node (tag 3, `ref_clk`) is required once providers sync, or the UFS PHY fails on resume (hard
  reset); AOSS sleep is blocked (`sb4edge-aoss-cxsd-only`). Result: `apss` ~96 %, `ddr` ~97 % of a 372 min closed-lid
  sleep, 1.90 W (was 2.53 W). `cxsd`/`aosd` still 0; the ADSP wakes ~11/s in suspend (110/s before), even with no
  sb4edge daemon on it. Unloading pmic_glink live hard-resets the laptop; unloading audio piecemeal leaves the LPASS
  macros loaded and makes things worse (ADSP 107/s, no apss/ddr sleep). Windows' ADSP firmware is the same build as
  ours (ADSP.HT.5.9-00806); Windows has a newer CDSP (CDSP.HT.2.9.c1-00087, ours 00078), not tried.
- `modprobe.blacklist=qcom_q6v5_pas` does not keep the ADSP off (the module loads from the initramfs);
  `module_blacklist=` does. The PMIC RTC has no alarm, so `rtcwake` cannot end a test sleep: wake it by hand.
- Without `pd_ignore_unused`, xhci-hcd.4 (a400000.usb) fails to probe and the next suspend oopses in
  `dwc3_qcom_suspend` (NULL pointer, 2026-12-02): the glue suspends a controller whose xHCI never came up.
- The Galaxy Book4 Edge eDP hot-plug pin uses a pull-down. Patch 0015 removes the inherited `bias-disable`
  from the shared Hamoa state to resolve the pin configuration conflict at probe.
- The PMIC RTC (rtc-pm8xxx) is read-only on this laptop and keeps no time across boots (it reads 2024-07-05):
  install fake-hwclock (or anything that restores a saved time early), otherwise NTS time sync fails its certificate
  checks until the clock is stepped, and early logs carry wrong dates.
- Ubuntu 27.04 has no arm64 desktop ISO yet: the image is Ubuntu 26.10's ISO with every squashfs layer
  dist-upgraded to 27.04 (ports.ubuntu.com) in `remaster.sh`.
- Boot splash: plymouth must not use simpledrm (`UseSimpledrm=0` in /usr/share/sb4edge/plymouthd.conf). Otherwise the
  logo shows on the firmware framebuffer, the screen blanks when msm takes over, and the logo shows a second time.
  The setting is read from the initramfs, so run update-initramfs after changing it.
- Kernel crash logs: makedumpfile rejects this kernel ("VA Bits 52 not supported"), so kdump saved nothing.
  sb4edge-gnome-persist patches kdump-config's dump_dmesg() to fall back to vmcore-dmesg.
- Out-of-tree modules loaded early (samsung_galaxybook_battery) are copied into the initramfs: after rebuilding one,
  run update-initramfs -u, or the next boot keeps the old module. `sb4edge-tweaks`' postinst does that for a kernel
  whose DKMS drivers changed; for a new kernel, dkms' own kernel hook runs before dracut's.
- Initramfs size: ubuntu-x1e-settings' dracut module copies all of qcom/x1e80100 (every vendor's ADSP/CDSP firmware),
  113 MB in all. GRUB reads the whole image before the kernel starts, while the screen is black after rEFInd.
  /etc/dracut.conf.d/sb4edge-slim.conf (remove_items) drops the other vendors' dirs and other ath12k chips: 76 MB.
  On installed systems sb4edge-hostonly.conf (hostonly strict) cuts it to 52 MB / 184 modules (the 4 loaded modules it
  lacks - exfat, uas, binfmt_misc, snd_seq_device - load from the root disk). UFS, ext4 and the phys are built in.
  Not in the ISO (a chroot build would be host-only for the build machine). Rescue: <initrd>.full and the GRUB entry
  from /etc/grub.d/42_sb4edge_rescue (hidden menu: hold Esc after rEFInd).

## Windows partitions from Linux

- cryptsetup 2.8.4 rejected recent Windows 11 BitLocker volumes ("Unexpected metadata entry value '36'": a new
  12-byte entry in the clear-key VMK); patched to skip unknown VMK entries (`patches/cryptsetup`).
- Mount NTFS with ntfs-3g only: ntfs3 mounts a hibernated (Fast Startup) volume read-write.
- **Read-only Windows drive with per-folder unlock** (`package/usr/lib/sb4edge/sb4edge-windows-mount`, Files menu
  `package/usr/share/nautilus-python/extensions/sb4edge-unlock-folder.py`) [verified 2026-11-21]: ntfs-3g read-write at a root-only path, the /run/media
  view a read-only bind, unlocked folders writable mounts on top (x-gvfs-hide), remembered in
  /var/lib/sb4edge/windows-unlocked. Pitfalls met: GIO judges `filesystem::readonly` by device number, so a plain
  bind mount of the same filesystem looks read-only to GNOME Files (refuses New Folder, then Nautilus crashes in its
  error path) - use bindfs (own device); bindfs with a space in its source records its source as "bindfs" and loses
  x-gvfs-hide (Files shows an "Unmount" it cannot do) - read through a spaceless alias bind; `findmnt -l` escapes
  spaces as `\x20` - parse /proc/self/mountinfo; `os.path.ismount` misses same-filesystem binds; a lock/unlock
  changes only the mount, so touch the folder (same inode, through the read-write mount) for Files to re-read it; an
  unlocked folder's own entry is in its locked parent (rename/delete need the helper).

## NPU (Hexagon compute DSP)

- The 45 TOPS NPU is the Hexagon **CDSP** (`remoteproc` with `qcom,x1e80100-cdsp-pas`, firmware `qccdsp8380.mbn`),
  reached through FastRPC (`/dev/fastrpc-cdsp`). There is no DRM accel device (`/dev/accel*`) on X1E; that is
  expected, not a missing driver. Running work on it needs Qualcomm's userspace (libcdsprpc, `fastrpc_shell_3`,
  QNN HTP libraries) or an onnxruntime build with the QNN provider; none of these are in Ubuntu.
- Load: the DSP firmware keeps SysMon statistics in SMEM (host 5, item 634): records with a header
  `feature << 28 | length << 16`. Feature 1 = Q6 load (thousands of cycles/s + a 64-bit arch-timer timestamp),
  feature 2 = event stats (first word: Q6 clock vote in kHz), feature 3 = power stats. Load / clock vote = compute
  DSP load. Reading it never wakes the DSP. `extra/sb4-cdsp-stats` exposes it as
  `/sys/module/sb4_cdsp_stats/parameters/load_permille` (layout from Qualcomm's downstream
  `sysmon_subsystem_stats.c`). The timestamp stays 0 until the DSP first runs something after boot: report that as
  idle (0), like the downstream driver, not as missing data [verified: one FastRPC capability query fills it].
  This is Q6 core load, not HTP tensor-engine utilisation, which the firmware does not report.
- Resources (`patches/resources/snapdragon-monitoring.patch`) shows the load, firmware state and the hottest `nsp*`
  thermal zone. Its graphs autoscale; a steady temperature then fills the graph and reads as full load, so the
  Hexagon temperature graph is pinned to 0-100 °C.

## GNOME desktop (Ubuntu Dock, overview)

- **Ubuntu Dock over maximized windows at fractional scaling** [verified 2026-11-21]: with the top bar (hidetopbar)
  and the dock hidden, a maximized window covers the monitor and mutter unredirects it; the dock only inhibited
  unredirection for fullscreen windows, so it flickered and lost hover over maximized Firefox (it behaved while a
  notification was up - the message tray disables unredirection). Fix: inhibit whenever the dock is on screen.
  Also: at 166 % the pointer at the bottom sits in the last physical pixel row, outside the dock's whole-pixel area
  (edge watch), and a resting touchpad finger jumps the pointer 15-50 px when it lifts (tolerance zone above the
  dock). All in `package/usr/lib/sb4edge/sb4edge-dock-fix`, re-applied by an apt hook.
- **Xwayland scale must not change while Citrix is open** [verified 2026-12-01]: Xwayland has one scale for all
  monitors, so with the 166 % panel and a 100 % external monitor one of them shows X11 apps soft. Following the
  Citrix window (switching the scale by the monitor it is on) was tried and dropped: Citrix Workspace 26.08 resizes
  the session on each change, re-places seamless windows from the server side (a window dropped on the external
  monitor came back on the panel), re-creates them, and wfica crashed once. `sb4edge-xwayland-scale` keeps the fixed
  rule: 100 % with an external 100 % monitor (sharp there), automatic otherwise.
- **Fullscreen windows on the fractionally scaled panel jump when the top bar appears** [verified 2026-11-21]: direct
  scanout lets the display hardware do the 1.667x scaling, a few pixels off GNOME's own; the picture shifts when GNOME
  composites again (top bar/dock shown). Fix: no unredirection for fullscreen windows on fractionally scaled monitors
  (dock-fix patch 5); integer-scaled monitors keep direct scanout. Citrix's seamless "fullscreen" is a normal window
  exactly the monitor's size (not fullscreen to GNOME) and is scanned out too: patch 7 also blocks unredirection
  while any window covers a whole fractionally scaled monitor [verified 2026-12-02].
- **Page flips failing after login with two monitors** [verified 2026-11-21]: the login screen's default layout
  leaves hardware planes on other CRTCs than the user's session expects; mutter then moves a plane between CRTCs in
  one commit, the DRM core refuses ("switching CRTC directly", EINVAL), and frames drop until a full modeset. Giving
  the login screen the user's monitors.xml (/etc/xdg/monitors.xml) avoids it; `sb4edge-gnome-persist` keeps it in sync.
- **Dark bar next to GTK popup menus at 150 %** [verified 2026-11-22]: with an opaque background GTK reports the
  popup's opaque region slightly larger than what it paints; mutter then culls the window behind that strip and the
  wallpaper shows through. A 99.5 % opaque menu background (user gtk.css, kept by sb4edge-gnome-persist) avoids it.
  A box-shadow spread used as a hairline made GTK cut off the menu's last item; an inside `outline` does not.
- **External monitor brightness (DDC/CI)** [verified 2026-11-15, Odyssey G95NC over HDMI]: ddcutil plus the extension
  `display-brightness-ddcutil@themightydeity.github.com` (v60, GPL-3.0), shipped in `sb4edge-tweaks` from
  `overlay/gnome/extensions/` with two schema defaults changed in the zip: `disable-display-state-check=true` (the
  G95NC reports D6=x00 and stayed on "initializing") and `ddcutil-additional-args='--noverify'` (verify read back
  too early; the retries made the slider jump). A per-user copy in `~/.local/share` would override it: none.
- **Overview Esc:** `snapd-search-provider@canonical.com` (declares GNOME 48-49) breaks Esc on GNOME 51; disabled.
  The `overview` feature of `sb4edge-tweaks` adds Esc / empty-click close and workspace-preview click to switch [verified].
- **sb4edge-tweaks@sb4edge** [verified 2026-11-21, nested shell]: the project's own GNOME extensions in one (features
  `screenshot`, `ocr`, `overview`, each a `feature-<name>` key, switchable at runtime; a feature that fails
  to start is logged and skipped). Replaces no-screenshot-box-xr, tesseract-ocr-xr, sb4edge-overview-close and
  rustdesk-window (its `rustdesk` feature, a window locator for one personal remote-desktop setup, left the
  extension on 2026-12-04: not something every Galaxy Book4 Edge needs); settings schema
  org.gnome.shell.extensions.sb4edge-tweaks (same key names as the old ones).
  Also `panels`, `accessibility` (below), `keyboard` and `fullscreen-panels` (2026-12-03: while a fullscreen window of
  an app in `fullscreen-panels-apps` has focus, turns off dash-to-dock `autohide-in-fullscreen` and hidetopbar
  `mouse-sensitive-fullscreen-window`, both read live by those extensions; restored on focus change, leaving fullscreen
  or disable; what it turned off is kept in `fullscreen-panels-restore` so a shell crash is undone at next start; the
  hidetopbar fork's extra top bars honour `mouse-sensitive-fullscreen-window` for their own monitor since 2026-12-04,
  before that only the primary bar did). Must be listed before hidetopbar in enabled-extensions.
  Shown as "Book 4 Edge Tweaks" (2026-11-22; uuid and schema keep the old -xr name so settings carry over).
  The screenshot feature adds an **Edit screenshot** toggle beside **Show Pointer**. It opens the saved image
  in Gradia and is disabled during screen recording.
- **Lock-key popup stole focus** [verified 2026-11-22]: the Caps/Num Lock popup was OpenLogi's (MX Master 3S tool),
  not GNOME's; it asks for a layer-shell overlay GNOME does not support, so it opens as a normal window and takes
  keyboard focus (typing lost while shown). Fix: `lock_key_notifications = false` in OpenLogi's config. The `keyboard`
  feature (from Keyboard Informer, kbd-informer@digitalspace.name, GPL-3.0) shows GNOME's own OSD on the keymap's
  caps/num lock change signal (never takes focus) and "Caps"/"Num" in every top bar; the original polled 5×/s, here
  only the optional held-modifier display polls. GNOME 51 removed Clutter.get_default_backend(): the keymap comes
  from global.stage.context.get_backend() [fix untested until the next login].
- **Extra top bars leak** [verified 2026-11-21, nested 2-monitor shell]: hidetopbar-multimonitor builds a full
  Panel.Panel per extra monitor and rebuilds it on every monitor change and lock. GNOME's top bar items (date menu,
  Bluetooth, Thunderbolt, background apps, menus) connect to session-wide objects and never disconnect, so every
  rebuild left handlers that later ran on destroyed items ("already disposed" at unlock; 50 errors after 3 rebuilds
  and one session update). `panels` records GNOME's connections to outliving objects while an extra panel is built
  (Panel._init and QuickSettings._setupIndicators) and removes them after it is destroyed (connectObject ones via
  disconnectObject(owner)): 0 errors. Accessibility icon: GNOME shows it whenever Large Text etc. is on, ignoring
  always-show-universal-access-status; each extra top bar has its own; the primary panel's _updatePanel re-shows it
  on session updates. `accessibility` handles all panels (replaced hideaccessibilitymenu@boni.scot, which only hid
  the primary panel's icon and lost it on a session update).
  `panels` also keeps session-wide actors (global.stage, window groups, actors exported by main.js and layoutManager,
  e.g. Main.messageTray: the extra date menus' leak) and skips actors destroyed at shell shutdown.
- **ath12k station dumps 3 s after a channel switch** [fixed 2026-11-22, module in updates/ from next boot]:
  ath12k_mac_vdev_start_restart() counted a vdev restart (channel switch, e.g. DFS) as another started vdev, so
  WMI_REQUEST_VDEV_STAT waited for a second vdev reply that never comes: "time out while waiting for fw stats done"
  every NetworkManager poll. patches/kernel/0012 (on top of 0011).
- **sb4edge daemons without forks** [verified 2026-11-22]: sb4edge-fan and sb4edge-backlight use bash builtins only
  in their loops (backlight asks loginctl only when a level changed); sb4edge-usbc reads 3-4 registers per empty
  port per poll instead of 7 (alt state only with a partner, capabilities only with a sink) [plug tests pending].
- **Extension idle wakeups** [verified 2026-11-22, nested 2-monitor shell]: from ~20/s to 4 per 30 s with the pointer
  still. hidetopbar fork: pointer poll (75 ms per extra bar) replaced by the cursor tracker's 'position-invalidated'
  (GNOME 51: fires once per move, none while still); extra bars kept when their monitor's geometry is unchanged.
  sb4edge-dock-fix 3b (`sb4edge-dock-edge-event`): the dock edge watch (150 ms) runs only while needed, woken by
  pointer motion, 'hiding' and hover changes. Probe: wrap GLib.timeout_add/idle_add in an extension loaded first.
- Extensions declare GNOME versions; `sb4edge-gnome-persist` adds the running major to the project's own extensions
  after upgrades so they are not silently disabled.

## Windows programs (Wine)

- Ubuntu's arm64 `wine` runs only ARM64 PE files. Running x86 and x64 programs needs an ARM64EC build of Wine plus
  an emulator DLL. `build-wine.sh` builds Wine master with `--enable-archs=arm64ec,aarch64,i386
  --with-mingw=clang`. The PE side needs llvm-mingw, the only ARM64EC toolchain (release 20261202, aarch64 host).
  FEX main supplies the two emulator DLLs: `libarm64ecfex.dll` (x64 code in ARM64EC processes, target
  `arm64ecfex`, triple `arm64ec-w64-mingw32`) and `libwow64fex.dll` (32-bit x86 via WoW64, target `wow64fex`,
  triple `aarch64-w64-mingw32`). Both go in `lib/wine/aarch64-windows`. FEX's CMake needs `nasm` even with tests off.
- Wine finds the emulator through `HKLM\Software\Microsoft\Wow64\{amd64,x86}`. Upstream's `wine.inf` defaults
  are Windows' `xtajit64.dll`/`xtajit.dll` (NOCLOBBER). `patches/wine/0001` points new prefixes at the FEX DLLs.
  Older prefixes need the two values set by hand.
- Checked on the laptop (Wine 12.0-rc2+git 7a89cb8, FEX main of 2026-12-14): a test x64 program reports
  `IsWow64Process2` process machine 0 on native 0xAA64 and `PROCESSOR_ARCHITECTURE_AMD64`. A test i686 program
  reports process machine 0x14C (i386, WoW64).
- Windows look (`wine-windows-look`): Windows' own fonts come from the Windows partition (read only). Wine picks up
  any font in `C:\windows\Fonts`. UI fonts are `HKCU\Control Panel\Desktop\WindowMetrics` `*Font` values: a
  LOGFONTW of exactly 92 bytes. Any other size is silently ignored, and Wine falls back to `DEFAULT_GUI_FONT`
  ("MS Shell Dlg"). DPI is `HKCU\Control Panel\Desktop\LogPixels`. Without it, programs render at 96 DPI and look
  tiny on the 166 % panel, so the helper sets 96 x GNOME scale x text-scaling, rounded to 25 % steps.
- Windows 11 look: Wine's uxtheme reads only msstyles format 3. Windows 11's own `aero.msstyles` is format 4
  ("Version of theme file is unsupported: 0x0004"), so it cannot be borrowed. Wine never themes the title bar: the
  caption uses system colors and Marlett glyphs on 3D push buttons (win32u `defwnd.c`). `patches/wine/0002` adds an
  opt-in Windows 11 caption there (`HKCU\Software\Wine\Caption` `Style=Windows11`), with hover tracking via
  `TME_NONCLIENT`. `defwnd.c` is Unix-side code: `L""` literals are 4-byte there, so it uses `WCHAR` arrays.
  Win32 programs on Windows 11 get Windows 10-style controls, not WinUI. `tools/wine-windows11-theme.py` redraws
  Wine's Aero theme that way, and `tools/buildimage` (rsvg-convert + ImageMagick) renders the SVGs at build time.
  A theme's colors and metrics reach the registry only when a theme is picked (winecfg/SetSystemVisualStyle), so
  `windows-look.reg` writes them itself: `Control Panel\Colors` uses Windows' value names (`ActiveTitle`,
  `Hilight`...), not the theme ini's. A test program without a comctl32 v6 manifest shows classic controls, as on
  Windows.
- Mixed scales (175% panel + 100% external monitor): upstream Wine had no working per-monitor DPI on Wayland.
  1. winewayland reported the system DPI for every output, and Win32 never learned which output a window is on
     (Wayland has no window positions): a window GNOME shows on the external monitor stayed on the primary monitor
     in Win32 coordinates. `patches/wine/0003` gives each output system DPI x (its scale / primary scale), scale =
     mode size / `xdg_output` logical size (measured: eDP-1 168, HDMI-1 101), and tracks `wl_surface` enter/leave.
     A toplevel's main output is the entered one whose scale equals the preferred fractional scale (GNOME prefers
     the output with most of the window). When it changes, the window is moved there in raw Win32 coordinates.
  2. win32u never sent `WM_DPICHANGED` (the name existed only in the spy table). `patches/wine/0004` sends it, with
     the suggested rect, when a top-level per-monitor aware window lands on a monitor with another DPI. The server
     already recomputes a window's monitor DPI on every move. `WM_DPICHANGED` needs `RECT *` packing like `WM_MOVING`.
  3. GNOME lists one mode per output. `add_modes` then took the mode-list entry (no position) as the physical mode, so
     every secondary monitor was at 0,0. And `monitor_from_rect` matched per-monitor aware callers against
     system-DPI-scaled monitor rects. Both are fixed in 0004.
  4. Wine drew and measured the non-client area at the system DPI, so the title bar stayed large on the lower-DPI
     monitor. `patches/wine/0005`: while DefWindowProc handles a per-monitor aware window, `get_system_dpi()`
     returns the window DPI (per-thread `nc_dpi`), so non-client metrics, `WM_NCCALCSIZE` and the caption font
     follow it (Windows' automatic non-client scaling). Test window: frame + caption 64 px at 168 DPI, 41 px at 101.
  Checked with a per-monitor v2 test window: opened by GNOME on the external monitor, it was moved to it in Win32,
  got `WM_DPICHANGED` and shrank 700x400 -> 423x242 (96 -> 58 DPI test prefix). An application move does not move
  the Wayland window, so it is corrected only at the next output change GNOME reports.
- PDF-XChange Editor run from the Windows partition needs `Program Files\Common Files\PDF-XChange` (ICU data). Linking
  that folder into the prefix is enough. At start it opens `ms-settings:defaultapps`, which Wine cannot handle ("no
  Windows program configured" box, harmless). Before the link, its ICU error box was created but never showed on
  screen.
- winewayland under GNOME 51: no `zwlr_data_control_manager_v1` (clipboard syncs only while focused) and no
  `xdg_toplevel_icon_manager_v1` (no window icons). Fractional scaling works (`wp_fractional_scale_v1`).

## Open problems (good places to contribute)

1. USB-C DP -> USB3 reconfigure timeout (qmp-combo clk imbalance); DP alt mode EDID read behind adapters.
2. Upstream: libfprint MR !547 + the certificate fix; the msm VRR (AVR) patch; the WSA883x volume cap; DT bits.
3. Secure Boot (signing the stubble-wrapped kernel, or a shim/MOK flow).
4. Fan tachometer; whether EC mode 0xEE changes the fan by itself.
5. A safe way to give fingerprints to multiple Linux users (map Windows Hello prints to accounts, e.g. by reading
   the Windows WinBio database).
6. Browser hardware video decoding (Firefox V4L2-M2M, Chromium).
7. GNOME: upstream the automatic brightness modes; gsd re-claiming the light sensor after iio-sensor-proxy restarts.
8. 14" and 15.6" models: most of this applies; DT differences (USB-A port uses eusb6 on the 16").
9. NPU userspace: an open way to run models on the Hexagon NPU (FastRPC + QNN HTP, or an onnxruntime QNN build).

## Sources and prior work

Maxim Storetvedt (DT series), hegjon/omarchy-galaxy-book4-edge (14": audio, usbc helper, retimer driver, fan),
Saddytech/Galaxy-Book4-Edge-linux (EC battery), ciscobugger/book4-edge-linux (15.6": camera helper, EC notes),
n1c0la84/book4-edge-linux (14": fingerprint, SDCP finding), jglathe/linux_ms_dev_kit and zensanp (X1E images, idle),
joshuagrisham/samsung-galaxybook-extras, OpenBSD samsabi, libfprint MR !547, libssc, iio-sensor-proxy, quic/fastrpc,
linux-msm audioreach-topology. Windows drivers analysed (EC2.sys, EmuEC.sys, qcusbcucsi8380.sys, qcdxkm8380.sys,
Samsung.Firmware.dll) for protocols only; no Windows code is included here.
