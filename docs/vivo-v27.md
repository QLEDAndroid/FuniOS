# Vivo V27 5G (`V2231` / `MT6886`) Port Record

First hardware-verified Vivo device in **FuniOS**.

## Hardware Profile

| Property | Value |
|---|---|
| Model / Codename | Vivo V27 5G (`V2231`, `PD2269F_EX`) |
| OS | Android 15 / FuntouchOS 15 |
| SoC | MediaTek Dimensity 7200 (`MT6886`: 2x Cortex-A715 @ 2.8 GHz + 6x Cortex-A510 @ 2.0 GHz) |
| GPU | ARM Mali-G610 MC4 (Vulkan 1.3 via VirtIO-GPU Venus) |
| RAM | 7,422 MiB usable (`39-bit` VA) |
| Bootloader / Root | Locked bootloader + temporary root (`ReSukiSU`), **no KVM** |
| Guest Build Tested | iOS 27.0.1 (`24A446`, `iPhone18,2`), zero partition flashes (`/data/local/tmp/oneios/`) |

## What Works vs. Known Limits

| Subsystem | Status | Notes |
|---|---|---|
| Boot to Home Screen / Lock Screen | **Working** | Takeover mode (`session-mode=takeover`), clean return to FuntouchOS |
| GPU (Mali-G610 Vulkan / Venus) | **Working** | `oneios-venus` `<= 3.4 ms/submit`, `0` fence timeouts, `14.5 MB` private RSS |
| Display (`OneiOSDisplay` AHB) | **Working** | `792x1760@60` (`scale=2`), `~6 ms` copy latency |
| Touch & Haptics | **Working** | VirtIO input + Android Treble vibrator HAL |
| Wi-Fi & Safari | **Working** | Keep `boot-args` under 1024 B so `owner-hide-vmm=` is never clipped |
| Audio & VP9 Video Decode | **Working** | AAudio (`ONEIOS_AUDIO_TARGET_MS=75`) + MediaCodec VP9 (`avg 10.4 ms/frame`, `0` drops) |
| UI Performance (Non-KVM) | **Limited** | Hard non-KVM ceiling (~7-10 FPS under load, `19-25k traps/s`, `SKIN` reaches `45C` -> `1.8 GHz` clamp) |
| Small Glyphs & Some Icons | **Buggy** | Horizontal striping on small 16-58 px glyphs; wireframe placeholders on icons hitting `_asgDownH`/`_asgDownV` |
| Camera & Sensors | **Not wired yet** | `owner-hide-vmm=cameracaptured` present; `H9ISP` + MTK `ISensors` pending |

## Recommended Working Config (`tools/v27/saved/`)

Verified on `runtime 0.1.57` + `gpuaddon` built on `macos-26` CI (`.github/workflows/build-v27-metal.yml` with `0041-library-function-strip-leading-underscore.patch`):

- **Memory:** `ram=auto` (`2304 MiB` locked on demand via `mlock2 MLOCK_ONFAULT`), `ram-lock=1`, `ram-ondemand=1`, `ram-giveback=1`, `ram-prefault=0`. Achieves **`0` Jetsam kills** and `~1,081 MiB` free inside iOS. Avoid `ram-lock=0` (causes >10k host major faults / 30 s) and avoid `ram-prefault=1` (evicts Android page cache).
- **CPU / Shader Prewarm:** `oneios-cpufreq-classes=0x3c8`, `oneios-prewarm=1 oneios-prewarm-archive=1`, `ONEIOS_CPU_FAST_FIRST=1`, `ONEIOS_AUDIO_TARGET_MS=75`.
- **Critical Daemon Rule:** **NEVER disable `com.apple.bluetoothd`.** With it disabled, `audiomxd`'s `BTAudioHALPlugin` polls launchd 500-1,900x/sec, pinning `launchd[1]` at `100%` CPU permanently.
- **Safety Rules for FuntouchOS 15:** Never kill `hwservicemanager`, never use `cgroup.freeze` on FuntouchOS UIDs, and always restore `thermal_policy_03` to `0` on exit.

## Honest Performance Findings (Why Non-KVM Hits a Ceiling)

Even with `0` Jetsam kills, `1+ GB` free guest RAM, healthy GPU (`3.4 ms`), healthy VP9 decode (`10.4 ms`), and healthy display (`6 ms`), locked-bootloader non-KVM `xnuhost` must service every 16 KiB guest page fault via `futex` + XNU `vm_fault` + Linux `mmap()` (`~380 us/fault` vs `<2 us` on KVM). Under active Safari/SpringBoard workloads, `19,000-25,000 traps/s` saturate all 8 cores, push `SKIN` past `44C` (`Thermal Status: 3`, clamping Cortex-A715 cores from `2.8 GHz` to `1.8 GHz`), and cap interactive UI at ~7-10 FPS. For genuinely smooth daily-driver speeds, an unlocked-bootloader device with **KVM** is required.
