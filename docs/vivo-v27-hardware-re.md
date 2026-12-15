# Vivo V27 5G (`V2231` / `MT6886`) — Complete Hardware RE & Tuning Manual

**Verified on live device (`10DD6F0C9T0010U`) — 2026-12-14**

## 1. Execution & CPU Architecture
- **No `/dev/kvm`:** `xnuhost` runs iOS ARM64 code natively at EL0 on ARMv9-A (`paca`, `pacg`, `bti`, `sve2`). Zero VM-exit overhead; performance is governed by big-core scheduling, thermal clock caps, Mali DVFS, and memory bandwidth.
- **Asymmetric `6+2` Topology:**
  - `policy0` (`cpu0–5`): 6× Cortex-A510 (`0xd46`, `cap=236`, `480–2000 MHz`).
  - `policy6` (`cpu6–7`): 2× Cortex-A715 (`0xd4d`, `cap=1024`, `400–2800 MHz`).
- **EAS Big-Core Wake Trap:** `sched_energy_aware=1` with `/dev/cpuctl/top-app/cpu.uclamp.min=0.00` and `latency_sensitive=0` dumps waking `xnuhost`/`oneios-venus` threads onto `cap=236` A510 cores. Setting `uclamp.min=35` + `latency_sensitive=1` wakes them directly onto A715 (`cpu6–7`).
- **IRQ Pinning:** Mali IRQs (`151, 152, 153`, 2.55M+ interrupts) are pinned to **`CPU0`**; UFS (`160`) is on **`CPU3`**. Keep Android background cpusets on **`1–2`** so `CPU0` and `CPU3` stay clean.

## 2. Mali-G610 MC4 (`13000000.mali`) & GED/FPSGO
- **OPP Table (`/proc/gpufreqv2/gpu_working_opp_table`):**
  - `OPP 00`: `1010 MHz` (`712.5 mV`, `639 mW`) — peak working clock.
  - `OPP 13`: `800 MHz` (`643.75 mV`, `418 mW`) — high-perf sustained floor.
  - `OPP 20`: `675 MHz` (`600.0 mV`, `314 mW`) — cool sustained floor (default in `v27-focus.sh`).
  - `OPP 36`: `360 MHz` (`575.0 mV`, `162 mW`) — stock idle floor.
- **Stock Stutter Causes:** `power_policy=coarse_demand`, `dvfs_period=100 ms` (10 Hz), `fastdvfs=off`, `custom_boost_gpu_freq=36`, `fpsgo/fbt/boost_ta=0`.
- **Safe Lock (`v27-focus.sh`):** `power_policy=always_on`, `dvfs_period=20`, `custom_boost_gpu_freq=20` (`675 MHz` floor; still boosts to `1010 MHz` and keeps `THERMAL_AP` priority 6 active), `boost_ta=1`.

## 3. Memory, zram & LPDDR5 Bus (`mtk-dvfsrc-devfreq`)
- **RAM:** `7422 MiB` total + `6 GiB` `lz4` zram (`vm.page-cluster=3` stock → set to `0` for low-latency random zram access).
- **LPDDR5 Bus (`/sys/class/devfreq/mtk-dvfsrc-devfreq`):** Steps `800 / 1600 / 1866 / 2133 / 3200 / 4266 MHz`. Idles at **`800 MHz`** (5.3× below peak). `v27-focus.sh` raises `min_freq` to **`3200 MHz`** (`OPP 9`, `600 mV`).
- **Kernel `cgroup2` Freezer:** Every `/sys/fs/cgroup/uid_*/cgroup.freeze` is writable. Freezing non-critical user UIDs (`>=10000`, skipping `systemui`, `inputmethod`, `launcher3`, `oneios`) + `dumpsys deviceidle force-idle` + `drop_caches=3` + `compact_memory=1` reclaims `~1.5–2.2 GiB` clean RAM with zero app respawns.

## 4. Vivo Thermal / `power_app_cfg.xml` & Display
- **Thermal Clamping:** Stock daily-use thermal policy clips `policy6` (`2.8 → 2.2 → 1.8 GHz`) starting around `38–40°C` skin temp. Heavy games in `/vendor/etc/power_app_cfg.xml` (e.g. Genshin Impact) get `PERF_RES_THERMAL_POLICY=3` + `PERF_RES_FRS_TARGET_TEMP=52000` (52°C).
- **Display Heat Cut:** Panel runs at `peak_refresh_rate=120.0` while OneiOS targets `60 Hz`. `v27-focus.sh` drops `peak_refresh_rate` to `60.0` during iOS sessions and restores `120.0` on exit.
- **Hard Safety Rule:** **NEVER** kill `hwservicemanager` (triggers immediate `thermal@2.0-service.mtk` SIGABRT → `sysrq` panic reboot).

## 5. Usage (`tools/v27/v27-focus.sh`)
- Before boot: `su -c 'sh /data/local/tmp/v27-focus.sh on'`
- After `xnuhost` starts: `su -c 'sh /data/local/tmp/v27-focus.sh pin'`
- On exit: `su -c 'sh /data/local/tmp/v27-focus.sh off'`
## 6. Vital Peripherals (Verified Layer 5)
- **Battery & Real Health (`mt6375` + `cms_v2`):**
  - `cycle_count`: `/sys/class/power_supply/battery/cycle_count` (verified live: `1508`).
  - `Design Capacity`: `/sys/class/power_supply/battery/charge_full` (`4500000` uAh).
  - `Real FCC`: `/sys/class/power_supply/mtk_battery/charge_full` (`2946000` uAh -> `Real Health % = mtk_battery.charge_full / battery.charge_full`).
  - `current_now`: negative while charging (invert sign for iOS `IOPMPowerSource`).
  - `FlashCharge / Bypass`: `/sys/class/cms_class/{chg_voltage,fastchg_current_now,fastchg_is_ok,adapter_power,disable_charge,keep_soc}`.
- **Audio (`mt6886-mt6368`, Card 0, 72 PCMs):**
  - Primary Speaker (`AudioOut_D`, `0x2`): `48000 Hz`, `AUDIO_FORMAT_PCM_32_BIT`, stereo, `1024` frames.
  - AAudio MMAP: `aaudio.mmap_policy=2`, `aaudio.mmap_exclusive_policy=2` (`Hostless_HW_Gain_AAudio` / `Hostless_SRC_AAudio`).
  - Mic Capture: `DSP_Capture_Ul1` (`00-63`) / `Capture_1..9`.
- **Camera (`camerahalserver`, 7 IDs):**
  - `0` Back Main: `4096x3072`, `5.56 mm`, `90°` (OIS, RAW, 10-bit HDR).
  - `1` Front: `4080x3060`, `3.64 mm`, `270°`.
  - `2` Back Macro: `1600x1200`, `2.02 mm`, `90°`.
  - `3` Back Ultrawide: `3264x2448`, `1.65 mm`, `90°`.
  - `4/5` Logical SAT: `4096x3072`, `5.56 / 5.50 mm`, `90°`.
- **Sensors / Haptics / Radios:**
  - IMU: `icm42631` (accel + gyro) | Compass: `mmc5603` | ALS+Prox: `stk33737`.
  - Haptics: `/sys/class/leds/vibrator` (`odm:regulator_vibrator`).
  - Wi-Fi: MediaTek Connac2 `gen4m_6886` (`wlan0`) | 5G Modem: `MOLY.NR16.R1` (`ccmni0..20`).

## 7. Display Geometry, Codecs, Storage & Biometrics (Verified Layer 7)
- **Display Cutout & Corners:** `1080x2400` (`409.27 x 408.91 dpi`), native modes `60/90/120 Hz`, HDR `[2,3,4]` (`500 nits`). Punch-hole `Rect(510, 0 - 570, 87)` (`60x87 px`, top safe inset `87 px` = `29 pt @3x`); rounded corner radius `74 px` (`~25 pt @3x`).
- **Video Codecs (`c2.mtk.*`):** HW `AVC` dec/enc, `HEVC` dec, `HEIF` dec/enc, `VP9` dec, `ALAC` dec.
- **Storage (`/data`):** `221G` `f2fs` (`inlinecrypt`, `background_gc=on`, `mode=adaptive`). Keep `< 90%` full (`> 20G` free) to prevent F2FS GC write stalls.
- **Biometrics & TEE:** Goodix optical UDFPS (`/dev/goodix_fp`, Class 3 Strong), Trusty TEE (`/dev/trusty-ipc-dev0`, `/dev/rpmb0`).
