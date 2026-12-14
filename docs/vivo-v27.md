# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Port Status

**Updated:** `2026-12-14` (`metal2vulkan-rt` CI + `oneios-venus` FD/shadow-sync hardening + `vivo-v27` 6+2 profile + `0116` `max_mem/8` scaling)  
**Current Status:** Live `--ram 2048M` run of `2ac7ed9` avoided host OOM/valve unlocks (`MemAvailable` min `310 MiB`), delivered touch swipes (`112` HID reports, `0` dropped), completed `273/273` `ahb` display frames, played `117840` audio frames (`device 3` mixer), and initialized `2` cameras (`H9ISP` stage 5), before `launchd` triggered recovery reboot after 3 `backboardd` crashes (`SIGSEGV far=0x8` in `vn_renderer_shmem_cache_get` + `vn_ring_submit abort on fatal`) caused by missing `cached->refcount = VN_REFCOUNT_INIT(1)` in `dw_shmem_create()`. Fixed in [vn_renderer_darwin.c](../tools/v27/vn_renderer_darwin.c); rebuilding via [build-v27-metal.yml](../.github/workflows/build-v27-metal.yml).  
**Docs:** [Handoff](vivo_v27_context_handoff.md) · [Architecture Audit](vivo-v27-audit.md) · [Changelog](../CHANGELOG.md)

- **Target:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM **Mali-G610 MC4** (`vendor=0x13b5`, `device=0xa8670000`, Vulkan `1.3.219`, driver `0x9801000`), `7422 MiB` RAM, `39-bit` VA, locked bootloader + `ReSukiSU` temporary root.
- **Constraints:** Everything stays under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`; keep `surfaceflinger` running (`--display shm --gpu venus --hz 120 --scale 3`); all builds run on GitHub Actions (`QLEDAndroid/OneiOS-Vivo-V27`).

## Verified on Live Hardware (`522c929`)
- **`VK_TIMEOUT` Resolved:** `backboardd[63]` (`ctx=16`), `cameracaptured[61]` (`ctx=18`), and `SpringBoard[30]` (`ctx=20`) all created Mali-G610 Metal devices, built `m2v` shader caches, and submitted GPU work (`submits +563 (fenced +6)`, `frames +3`, `RP enc +24 inst +16`, `vkWaitSemaphores ret=0 want0=1 cur0=1`, `fence timeouts +0`).

## Built / Queued for Next Live Boot Test
- **Perf & Stability Batch (`build-v27.yml` + `build-v27-metal.yml`):** `0116` `MIN(1024 MiB, max_mem / 8)` guest floor; `oneios-venus` `SIGPIPE`/`RLIMIT_NOFILE`/`oom_score_adj=-900`, single-FD BOs, `HOST_VISIBLE`/external filtering, 4 KiB `page_hashes` + `submit_gen` dedup; `build-v27-metal.yml` switched to `metal2vulkan-rt` + `patch-mali-metal-floor.py`; `vivo-v27` tuned for 6+2 `MT6886` (`ram-session-reserve=512M`, `task-trim-idle=60`, `thermal-cap-uclamp-max=576`, `ONEIOS_CPU_PIN_CORE_CTL=1`, stock `0x188`) + `boot-args` headroom warning.
- **Mali-G610 32-bit float color-attachment blend fallback (`userland/metal/rt/bridge/src/abi/{device,shader}.rs`):** Clears `blending_enabled` when `R32Float`/`RG32Float`/`RGBA32Float` lacks `COLOR_ATTACHMENT_BLEND`, fixing `backboardd` `VK_FORMAT_R32_SFLOAT` render-pipeline abort (`abi::stored()` unchanged).
- **`VK_EXT_external_memory_host` + `IOSurface` Import (`build-venus-icd.sh`, `vn_renderer_darwin.c`):** Native Darwin implementation wiring `VkImportMemoryHostPointerInfoEXT` through `DW_CREATE_BLOB_USER` (`BLOB_HOST3D_GUEST`), eliminating `SpringBoard[30] problem surface import refused ... symbol: None` (`frame 1..33 blank`).
- **Zero-Pool `BLOB_HOST3D_GUEST` Shadow Sync + Shrunk Venus Shmem (`gpu3d_venus.rs`, `oneios_venus.rs`, `build-venus-lib.sh`, `build-venus-icd.sh`):** Moves `VkDeviceMemory` and `IOSurface` allocations onto `2560 MiB` guest RAM via `OP_CREATE_GUEST_RES` + `VENUS_RAM_HOST_VA` and shrinks per-context Venus transport shmem (`8 MiB -> 1 MiB` CS, `1 MiB -> 256 KiB` reply), fixing `venus_host pool: exhausted (8388608 wanted)` on 4th+ contexts.
- **`op 5 0xe00002c2` Fix (`vn_renderer_darwin.c`, `gpu3d_venus.rs`):** 4-byte `VENUS_NOP_CMD` for fence-only `dw_submit`.
- **`build-v27-metal.yml`:** Default runner switched from `macos-15-intel` to `macos-26`.

## Active Next Steps
1. **Verify `dw_shmem_create` Fix Live (`--ram 2048M`):** Deploy rebuilt `vivo-v27-combined.gpuaddon` + `.cdhashes` and test sustained Home Screen stability, touch, speaker audio, and Camera viewfinder.
2. **Stage B Audio & Camera:** Debug speaker routing (`oneios-audio` mixer track `device 3`, `117840` frames played) and Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture`).
3. **Stage C Roadmap:** Safe RAM/background trim (`7422 MiB` host, `2048–2560 MiB` guest), Dynamic Island + `Vivo V27 5G` identity, FlashCharge wattage bridge, Android ↔ iOS shared storage, App Store sign-in + download/install (`tools/sapd` + `denialofgravity/ios-redfin` `libmescal.m` / `sapd-wrap` / fresh-vnode re-sign), and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
