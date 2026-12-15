# Vivo V27 5G (`V2231`)  EiOSOnAnd Tracker Submission Sheet

Live area-by-area compatibility status of `QLEDAndroid/FuniOS` on **[iOSOnAnd](https://hackios.appaiproxy.com/)**: `https://hackios.appaiproxy.com/device/vivo-v27-5g`.

## Tracker Metadata

- **Phone:** Vivo V27 5G (`V2231`, `PD2269F_EX`)
- **SoC / GPU:** MediaTek Dimensity 7200 (`MT6886`) · ARM Mali-G610 MC4
- **Base Family:** OneiOS (fork: **FuniOS** / `QLEDAndroid/FuniOS`)
- **iOS Version Tested:** iOS 27.0.1 (`24A446`, `iPhone18,2`)
- **Host OS / Bootloader:** Android 15 (FuntouchOS 15), locked bootloader, temporary root (`ReSukiSU`), **no KVM**
- **Overall Status:** `in-progress`

## Area-by-Area Status (iOSOnAnd Honesty Rules)

> Rules followed: only claim `works` when proven on real hardware logs/captures; keep anything unproven as `unknown`.

| Area | Status | Evidence / Notes |
|---|---|---|
| **Boot to Home Screen** | `works` | Boots iOS 27.0.1 (`24A446`) to Lock Screen & Home Screen in `session-mode=takeover` (`docs/vivo-v27.md`) |
| **Return to Android in place** | `works` | Clean exit returns to stock FuntouchOS 15 with zero partition flashes |
| **Display** | `works` | `OneiOSDisplay` AHB (`792x1760@60`, `scale=2`), `~6 ms` copy latency |
| **Touch + buttons** | `works` | VirtIO touch input working |
| **GPU compositing / Metal (Venus)** | `in-progress` | Mali-G610 Vulkan 1.3 via `oneios-venus` (`<= 3.4 ms/submit`, `0` fence timeouts, `14.5 MB` private RSS), but small 16 E8 px glyphs show horizontal striping and some icons hit `_asgDownH`/`_asgDownV` |
| **Wi-Fi** | `works` | Connects and loads Safari/YouTube when `boot-args` stays `< 1024 B` so `owner-hide-vmm=` is not clipped |
| **Audio** | `works` | AAudio output working (`ONEIOS_AUDIO_TARGET_MS=75`) |
| **Video decode (VP9)** | `works` | MediaCodec VP9 hardware decode (`avg 10.4 ms/frame`, `0` dropped frames) |
| **Haptics / Vibrator** | `works` | Android Treble vibrator HAL bridged |
| **Memory stability (Jetsam)** | `works` | `ram=auto` (`2304 MiB`) + `ram-lock=1` + `ram-ondemand=1` yields `0` Jetsam kills and `~1,081 MiB` free guest RAM |
| **Interactive frame rate (non-KVM)** | `in-progress` | Bounded by non-KVM `mmap` trap overhead (`19 E5k traps/s`, `~380 us/fault`, `7 E0 FPS` under load, `SKIN 45.3°C` -> `1.8 GHz` clamp) |
| **Bluetooth** | `unknown` | `com.apple.bluetoothd` must remain enabled (to prevent `audiomxd` ↁE`launchd` 100% spin), end-to-end BT pairing untested |
| **Camera** | `broken` | `H9ISP.mediacapture` bridge not wired yet on MT6886 |
| **Sensors (Accel / Gyro / ALS / Prox)** | `broken` | MediaTek `ISensors` AIDL / `ASensorManager` bridge not wired yet |
| **Cellular / Calls / SMS** | `broken` | Not implemented |
| **Apple ID / App Store** | `broken` | Not supported |

## Submitting via iOSOnAnd

1. Repo is public as `QLEDAndroid/FuniOS`; the phone `vivo-v27-5g` is claimed by `@QLEDAndroid` (approved).
2. Either submit via **"Add a phone or repo"** on `https://hackios.appaiproxy.com/` or use the iOSOnAnd CLI (`~/.local/share/iosonand/cli.mjs`, signed in via `node cli.mjs login` gist proof  Enever commit tokens).
