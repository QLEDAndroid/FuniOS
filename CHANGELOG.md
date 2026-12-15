# Changelog

All notable changes to the **OneiOS Vivo V27 5G (`V2231`, `MT6886`, Mali-G610 MC4)** port are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Fixed
- **`metal2vulkan-rt` (`0041`), `build-v27-metal.yml` ARM64 + `sccache`/`ccache`, & `v27-focus.sh` Notification Silence:**
  - Added `userland/metal/rt/patches/0041-library-function-strip-leading-underscore.patch` (`Library::function` in `crates/metal2vulkan/src/library/function.rs` and `canon::select` in `crates/metal2vulkan-air/src/canon/mod.rs`) to fall back to `strip_prefix('_')` when exact lookup misses, fixing `iconservicesagent` `EntryNotFound { requested: "_asgDownH" / "_asgDownV", available: 233 }` CPU spin.
  - Updated `.github/workflows/build-v27-metal.yml` to default to `macos-26` (ARM64) and added `sccache` (`RUSTC_WRAPPER=sccache`) + `ccache` (`PATH` prepended) with `actions/cache@v4` prefix restore-keys.
  - Updated `tools/v27/v27-focus.sh` `on` to set `mode_ringer 0` and silence streams `5` & `2` (`0`) with stream `3` at `15` (without touching `zen_mode`), and `off` to restore `mode_ringer 2`.

- **Mali-G610 `metal2vulkan-rt` + `NativeMetal` Fixes (`70b879c`, CI `49438923791`):**
  - Added `userland/metal/rt/patches/0039-arm-rasterization-order-attachment-access.patch` so `floor.rs` enables `VK_ARM_rasterization_order_attachment_access` alongside `VK_EXT_rasterization_order_attachment_access`.
  - Added `userland/metal/rt/patches/0040-mali-blob-module-bytes.patch` raising `MODULE_BYTES` from `64 KiB` to `512 KiB` for `MercuryPosterExtension`'s `196608` B Flocon ramp tables.
  - Added `supported_samples` (`2 -> 4` MSAA promotion on Mali `0x1d`) across `userland/metal/rt/bridge/src/abi/{mod.rs, texture.rs, shader.rs, command.rs}` while preserving `asked_samples` in `nmb_texture_describe`.
  - Updated `tools/oneios-tool/crates/oneios-ios/src/metal.rs` (`compileArgumentsWith` + `newLibraryWithSource:`) to check `m2v-msl` writability and retry cacheless / MSL `3.2` / `4.0` for `SBRendererService`.
  - Updated `tools/v27/v27-focus.sh` to suppress Android heads-up notifications (`heads_up_notifications_enabled 0/1`) without enabling DND (`STREAM_MUSIC` safe).

### Verified
- **Live `70b879c` (`49438923791`) Boot & 4s Swipe Check (`10DD6F0C9T0010U`):**
  - Booted at `792x1760 @2x`, `ram=1792M`, `ram-view=2304M`, `oneios-icons-generation=10`, `heads_up=0`, Mali `coarse_demand` + GED boost `36` (`MemAvailable ~1.19–1.75 GiB`), with zero `problem`, `HeapTexture`, `budget_exceeded`, `GPU_REFUSAL`, or `oneios-msl-fail` errors, refreshed Home Page 1/2 icons, and `7.8–9.9` guest frames/s during swipe.
- **Live `fe95685` + `0038` (`18fbfe8`) + `ram-view=6144M` + `792x1760 @2x` Boot & 4s Swipe Check (`10DD6F0C9T0010U`):**
  - **Config & `boot-args` budget:** Verified `width=792`, `height=1760`, `scale=2` (`396x880 pt`, ~46% fewer pixels than `1080x2400`), `artwork-subtype=2556`, `corner-radius=39`, `ram=1792M`, `ram-view=6144M` (`kern.compressor_pool_multiplier=4`), `oneios-cpufreq-classes=0x188`, `thermal-cap-uclamp-max=576`, `hw-backend-backlight=treble`, `oneios-icons-generation=9`, `ONEIOS_AUDIO_TARGET_MS=50`, Mali `coarse_demand`, and GED boost `36`. Trimmed already-disabled `oneios-disable-jobs-add` entries and redundant `oneios-gpu-metal=1` from `/data/local/tmp/oneios/config/xnuhost-ios27.conf` so `ram-view`, `timebase`, `display`, `wifi`, `audio`, and `encoder` fit inside the 1023-byte `boot-args` limit (`cameracaptured` `owner-hide-vmm` still short on space).
  - **Zero Mali `0038` / Venus `fe95685` Refusals:** Across the full boot and swipe check (`~660 s`), confirmed `HeapTexture=0`, `budget_exceeded=0`, `GPU_REFUSAL=0`, `refusals +0`, and `fence timeouts +0` across 7 concurrent GPU clients (`backboardd 52+42 MiB`, `SpringBoard 12+0 MiB`, `WidgetRenderer_ 8+2 MiB`, `PosterBoard 8+0 MiB`, `iconservicesage 6+0 MiB`, `MercuryPosterEx 2+0 MiB`, `SBRendererServi 2+0 MiB`); non-fatal `SBRendererServic` `newLibraryWithSour...` shader log (`problem1..3`) and transient background daemon corpse restarts (`iconservicesagent`, `passd`, `lsd`) still occurred.
  - **Display, UI & 4s Swipe FPS:** `oneios-display` logged `setGeometry 792x1760 -> 1080x2400` (`0–6%` of 1 core, post `2.0–3.6 ms` mean). Lock Screen (`Mon Dec 14`, crisp `396 pt` status bar, flashlight/camera buttons; large `11:14` clock still faceted), Home Screen Page 1 & Page 2 (`oneios-icons-generation=9` refreshed most icons; `Mail`/`Games`/`Safari` placeholders and `Weather`/`Calendar` widgets blank), and Control Center (Liquid Glass blur/sliders) all rendered cleanly; 4s swipe benchmark switched Page 1 <-> Page 2 (`8.2–10.2 guest frames/s`, `0` dropped HID events, host `MemAvailable 704–1492 MiB`, `0–16 MiB` guest swapped, SoC `58.3–61.4 C`).

### Fixed
- **`metal2vulkan-rt` (`0038`) & Venus `vkr_image` MemReq + AHB Fit Scaling (`18fbfe8`, `fe95685`):**
  - Relaxed shader translation deadline to `120 s` in `userland/metal/rt/patches/0038-mali-relax-shader-budget.patch` (`pipeline.rs`, `render.rs`) for `MT6886`.
  - Updated `runtime/display/src/jni.rs` (`Ahb::post`) to scale child `ASurfaceControl` geometry to `xhd::fit(f.width, f.height, c.panel_w, c.panel_h)` and patched `tools/v27/build-venus-lib.sh` (`vkr_image.c`) to zero/fallback `vkGetImageMemoryRequirements2` and `vkGetDeviceImageMemoryRequirements` on Mali.
- **Vivo V27 AHB Fullscreen Scaling & Real MTK Battery Health (`runtime/display/src/jni.rs`, `runtime/bridges/battery/{mod,tests}.rs`, `.github/workflows/build-v27.yml`):**
  - Added `ANativeWindow_getWidth`/`Height` and `ASurfaceTransaction_setGeometry` inside `Ahb::post` (`first.is_some()`) so scaled AHB guest frames (`buf != dst`, e.g. `720x1600`) stretch fullscreen to the parent window (`1080x2400`) while keeping native `1:1` frames untouched.
  - Added `mtk_battery/charge_full` fallback in `read_raw_for` when `battery/charge_full_design` is missing (`battery/charge_full` becomes `design`, positive `mtk_battery/charge_full` becomes real `charge_full`), plus `mtk_battery_charge_full_fallback` unit tests and host `cargo test` checks in `build-v27.yml`.

### Changed
- **`metal2vulkan-rt` CI + `vivo-v27` 6+2 MT6886 profile (`.github/workflows/build-v27-metal.yml`, `runtime/bridges/hw/host_device.rs`, `runtime/xnuhost/src/{config,session/bridges}.rs`):**
  - Switched `build-v27-metal.yml` from legacy `--no-metal-rt` to `metal2vulkan-rt` (`out/metal-rt/root`), added `build guest metal-rt source` + `python3 tools/v27/patch-mali-metal-floor.py` in stage, and added `.github/workflows/build-v27-metal.yml` to the `metal-cache` key.
  - Updated `vivo-v27` host defaults in `host_device.rs` (`ram-session-reserve=512M`, `task-trim-idle=60`, `thermal-cap-uclamp-max=576`, `thermal-cap-dwell-ms=120000`, `ONEIOS_CPU_PIN_CORE_CTL=1`, stock `0x188` P-mask, and `boot-args-add` with `oneios-reusable-keep=1`, `oneios-fault-around=8`, `oneios-malloc-reclaim`, `oneios-icons-generation=8`, `oneios-gpu-role=1`, `oneios-airfair-deadline=1`) while omitting unverified `width`/`height`/`scale`.
  - Logged `loge!` if `droidvm-vt-paravirt=1` runs out of `boot-args` room in `bridges.rs` and warned when `boot_args.len() > BOOT_ARGS_SIZE - 192` in `config.rs`.
- **Faster Mali Metal CI & ICD-only fast repack (`.github/workflows/build-v27-metal.yml`):**
  - Added `actions/cache@v4` for `oneios-tool`, `~/.cargo/{registry,git}`, and the prebuilt `NativeAdrenoMetal.bundle` + `out/userland/camera` (`metal-cache`), plus a `force_full_metal` boolean dispatch input (`default: false`).
  - On `metal-cache` hits (`!force_full_metal`), skips `brew install llvm ...`, `rustup`, `UniXNU`/unused reference clones, and Metal/Camera rebuilds; rebuilds `libvulkan_virtio.dylib` (`mesa-droidvm`), injects it as `libvulkan_freedreno.dylib`, and repacks `vivo-v27-combined.gpuaddon` + `.cdhashes` via `oneios-tool ios addon`.

### Verified
- **Live `--ram 2048M` run crash triage & subsystem checks (`2ac7ed9` on `10DD6F0C9T0010U`):**
  - Host stability: zero Android LMK/OOM kills (`dmesg`), zero `oneios-venus` crashes, and zero RAM valve unlocks (lowest host `MemAvailable 310 MiB` at `287 s`).
  - Display & touch: `vivo_ts` physical swipe delivered `112` HID reports (`0` dropped) and `display-present=ahb` completed `273/273` frames (`124 frames / 26 s`).
  - Audio & camera: `oneios-audio` opened a `48000 Hz` 2-ch mixer track (`device 3`, `mmap 0`) and played `117840` of `153360` guest frames (`guest PCM peak 3243/32768`); `oneios-camera` detected `2` cameras and mounted `H9ISP.mediacapture` (`stage 5, status 0`) with `cameracaptured[61]` drawing `1` `4 MiB` surface.
- **iOS 27 Lock Screen live on Vivo V27 (`2ac7ed9`, trimmed 300s boot on `10DD6F0C9T0010U`):**
  - Safe Android trim (`am kill-all` + `drop_caches`) raised host `free` from `78 MiB` to `1391 MiB` (`MemAvailable 3098 MiB`); reached Apple boot logo (`boot_trim_240s.png`, `22616` B) and full **iOS 27 Lock Screen** (`boot_trim_300s.png`, `50445` B: `Sun Dec 13`, `100%` green battery, dim `6:44` clock, flashlight/camera buttons, home bar).
  - Host `MemAvailable` still dipped to `297 MiB` around `270s`, triggering `unlocked by the valve` and `+211,666` swap-ins / `+614,891` swap-outs (`zram0` swap used `2461 -> 4008 MiB`); testing `--mem 2048` next is recommended.

### Fixed
- **Venus FD/shadow-sync churn & `0116` 2 GiB guest threshold (`runtime/xnuhost/tools/oneios_venus.rs`, `tools/v27/build-venus-lib.sh`, `kernel/patches/oneios-hosted/0116-madvise-reusable-skip.patch`):**
  - Raised `RLIMIT_NOFILE` up to `rlim_max.min(32768)`, ignored `SIGPIPE`, and set best-effort `/proc/self/oom_score_adj = -900` in `oneios_venus::serve()`.
  - Reused `bo->base_fd` (cutting BO FDs from 3 to 1), filtered shadow sync to `HOST_VISIBLE`/external BOs, replaced full-VRAM `last_ptr` heap copies with 4 KiB `page_hashes`, and deduped per-device `submit_gen` syncs in `build-venus-lib.sh`.
  - Scaled `0116-madvise-reusable-skip.patch` `memorystatus_available_pages` floor to `MIN(1024 MiB, max_mem / 8)` (`256 MiB` on `2048M` guests).
- **Mali-G610 32-bit float color-attachment blend fallback (`userland/metal/rt/bridge/src/abi/{device,shader}.rs`):** Exposed `format_has()` as `pub(crate)` and cleared `a.blending_enabled` when `R32Float`/`RG32Float`/`RGBA32Float` lacks `COLOR_ATTACHMENT_BLEND`, fixing the `backboardd` `VK_FORMAT_R32_SFLOAT` render-pipeline abort while keeping `abi::stored()` unchanged.
- **Venus shmem cache refcount-0 UAF / `backboardd` crash (`tools/v27/vn_renderer_darwin.c`):** Reset `cached->refcount = VN_REFCOUNT_INIT(1)` on `vn_renderer_shmem_cache_get()` hits in `dw_shmem_create()` (matching Mesa's `virtgpu_shmem_create` / `vtest_shmem_create`), fixing `backboardd` `SIGSEGV far=0x8` in `vn_renderer_shmem_cache_get` (`list_del`) and `SIGABRT` `vn_ring_submit abort on fatal` that caused `launchd` recovery reboot after 3 `backboardd` crashes on the `--ram 2048M` live run.
- **Guest-RAM BO creation barrier & Venus feedback/shadow-sync fix (`tools/v27/vn_renderer_darwin.c`, `tools/v27/build-venus-icd.sh`, `tools/v27/build-venus-lib.sh`):**
  - Confirmed on `db17cb8` live Vivo V27 boot (`10DD6F0C9T0010U`): `NotRepresentable` dropped to `0`, `1080x2400` `IOSurface` imports (`10584064` / `10444800` B) succeeded (`wired IOSurface 2 (20 MiB)`), `backboardd` submitted `frames +6` (`4.58 ms` mean, `refusals +0`), and `oneios-display` accepted `swap 1..4`; identified two remaining bugs causing `invalid res_id 26/29` and `zero 2, drawn 0`.
  - Added synchronous `dw_sync_controlq()` (`DW_EXECBUFFER` 4-byte `0x4E4F5030` barrier) after `dw_create_and_map` and `DW_CREATE_BLOB_USER` in `tools/v27/vn_renderer_darwin.c` so `postDetached(CmdCreateBlob)` finishes `OP_CREATE_GUEST_RES` before `vkAllocateMemory` / Venus ring commands reference the `res_id`.
  - Forced `VN_PERF_NO_SEMAPHORE_FEEDBACK | VN_PERF_NO_EVENT_FEEDBACK | VN_PERF_NO_QUERY_FEEDBACK` under `#ifdef __APPLE__` in Mesa `vn_common.c` (`tools/v27/build-venus-icd.sh`) so `vkWaitSemaphores` / `vkGetSemaphoreCounterValue` query `oneios-venus` on the host instead of polling stale guest-RAM feedback slots and skipping `oneios_shadow_sync_from_gpu()`.
  - Tracked per-semaphore `oneios_last_synced` in `vkr_queue.h` / `vkr_queue.c` (`tools/v27/build-venus-lib.sh`) so `vkGetSemaphoreCounterValue` only runs `oneios_shadow_sync_from_gpu(dev)` when `*args->pValue` advances past `sem->oneios_last_synced`.
- **Venus ICD `HOST_ALLOCATION_BIT_EXT` external buffer properties & device extension routing (`tools/v27/build-venus-icd.sh`, `.gitignore`):**
  - Confirmed on `526247d` live Vivo V27 boot (`10DD6F0C9T0010U`): `CREATE_GUEST_RES` `24/24 ok=true`, zero `venus_host pool: exhausted`, zero `OutOfMemory`, zero `op 5 0xe00002c2`, and `refusals +0`; isolated the remaining `IOSurface` import blocker (`Unsupported { feature: HostMemory, needs: NotRepresentable }`) to `vn_GetPhysicalDeviceExternalBufferProperties` returning `externalMemoryFeatures = 0` for `VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT`.
  - Patched `vn_GetPhysicalDeviceExternalBufferProperties` (`src/virtio/vulkan/vn_physical_device.c`, guarded by `#ifdef __APPLE__`) to report `VK_EXTERNAL_MEMORY_FEATURE_IMPORTABLE_BIT` and `compatibleHandleTypes = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT`.
  - Patched `vn_device_fix_create_info` (`src/virtio/vulkan/vn_device.c`) to include `app_exts->EXT_external_memory_host` so host `oneios-venus` / Mali-G610 always gets `VK_KHR_external_memory_fd` + `VK_EXT_external_memory_dma_buf` enabled even when the guest app only requests `VK_EXT_external_memory_host`.
  - Added `.agents/` to `.gitignore` so local skills/plugins (`rtk`, `caveman`, `rea-*`) stay untracked.
- **Guest `VK_EXT_external_memory_host` & `IOSurface` imports (`tools/v27/build-venus-icd.sh`, `tools/v27/vn_renderer_darwin.c`):** Advertised `VK_EXT_external_memory_host` (`minImportedHostPointerAlignment = 4096`) natively in Mesa Venus on Darwin, implemented `vn_GetMemoryHostPointerPropertiesEXT`, filtered the extension before forwarding `vkCreateDevice`, and wired `VkImportMemoryHostPointerInfoEXT` through `DW_CREATE_BLOB_USER` (`BLOB_HOST3D_GUEST`), eliminating `SpringBoard[30] problem surface import refused ... symbol: None` blank frames.
- **Unified Guest-RAM Shadow Sync & Pool Exhaustion Fix (`runtime/xnuhost/src/gpu3d_venus.rs`, `runtime/xnuhost/tools/oneios_venus.rs`, `tools/v27/build-venus-lib.sh`, `tools/v27/vn_renderer_darwin.c`, `tools/v27/build-venus-icd.sh`):**
  - Switched `dw_bo_create_from_device_memory` to `DW_BLOB_MEM_HOST3D_GUEST` and added `OP_CREATE_GUEST_RES` + `vkr_renderer_create_guest_resource` / `oneios_guest_bo_*` refcounted segment-walking shadow sync over `VENUS_RAM_HOST_VA` so neither `IOSurface`s nor `VkDeviceMemory` blobs consume the `48 MiB` `drm-host-pool`.
  - Shrunk Mesa Venus `cs_shmem_pool` (`8 MiB -> 1 MiB`) and `reply_shmem_pool` (`1 MiB -> 256 KiB`), cutting per-context transport pool footprint from `~9.13 MiB` to `~1.38 MiB` and resolving 4th-context `venus_host pool: exhausted (8388608 wanted)`.
- **Zero-size `DW_EXECBUFFER` (`op 5 0xe00002c2`) fix (`tools/v27/vn_renderer_darwin.c`, `runtime/xnuhost/src/gpu3d_venus.rs`):** Sent a 4-byte `VENUS_NOP_CMD` (`0x4E4F5030`) for fence-only `dw_submit` calls (ignored cleanly by `IpcRenderer::submit`) so XNU `CMD_SUBMIT_3D` never rejects `size == 0`.
- **`.github/workflows/build-v27-metal.yml`:** Changed default runner from broken `macos-15-intel` to `macos-26` (Apple Silicon ARM64).

## [2026-12-13] — `VK_TIMEOUT` Resolved via `ram_fd` Shadow Sync (`522c929`)

### Fixed
- `tools/v27/build-venus-lib.sh` (`vkr_context.c`, `vkr_device_memory.c`, `vkr_queue.c`): added 3-way page-diff shadow sync (`oneios_shadow_sync_to_gpu` / `oneios_shadow_sync_from_gpu`) between `xnuhost-ram` (`vkr_shm_pool`) and `/dev/dma_heap/system` `dma_buf`s so iOS guest tasks and Mali-G610 share coherent memory through `ram_fd`.
- `runtime/xnuhost/src/gpu3d_venus.rs`: removed split-brain `mmap(MAP_FIXED)` / `munmap` over `pool_host` and removed `IpcConn.pool` so `vkr_shm_pool` is the single allocator for `drm-host-pool`.
- `tools/v27/vn_renderer_darwin.c` & `tools/v27/build-venus-icd.sh`: fixed premature `dw_submit` sync value updates, cross-ring fence overwrites, `dw_wait` `wait_any` / `sync_values` handling, `dw_sync_read` fence polling, and capset fields (`allow_vk_wait_syncs`, `supports_multiple_timelines`, `supports_blob_id_0`, `has_guest_vram`).

### Added
- Full project architecture and workflow audit in `docs/vivo-v27-audit.md` identifying root causes of repeated debugging loops (`ram_fd` vs `dma_buf` split-brain memory, `drm-host-pool` allocator collision + `munmap` VA hole, and `vn_renderer_darwin.c` sync/capset bugs).
- `CHANGELOG.md` tracking all Vivo V27 port commits and milestones.
- `vkr_queue.c` queue/semaphore diagnostic logging in `tools/v27/build-venus-lib.sh` (`9cd47db`) covering `vkQueueSubmit`, `vkQueueSubmit2`, `vkWaitForFences`, `vkGetSemaphoreCounterValue`, `vkWaitSemaphores`, and `vkSignalSemaphore`.

### Changed
- Synchronized `docs/vivo-v27.md`, `docs/vivo_v27_context_handoff.md`, `AGENTS.md`, `CLAUDE.md`, and `README.md` to reflect current `2026-12-13` state.

## [2026-12-10] — Venus Pool Expansion, `dma_heap` Allocation & Fence Tracing

### Added
- `runtime/xnuhost/tools/oneios_venus.rs` (`fa44eb1`): logged `RETIRE_FENCE` (`ring > 0`), `SUBMIT_FENCE`, and `SLOW op=` (`>= 50 ms`) IPC operations while suppressing fast `SUBMIT_CMD` spam.
- `tools/v27/build-venus-lib.sh` (`5b07b0e`): patched `external/virglrenderer/src/venus/vkr_device_memory.c` with `#elif defined(__ANDROID__)` allocator using `/dev/dma_heap/system` (`ONEIOS_DMA_HEAP_IOCTL_ALLOC`) in place of the disabled `minigbm` stub.

### Changed
- `runtime/xnuhost/src/session/board.rs` (`2dc7bf1`): expanded Venus GPU pool within the 64 MiB kernel window (`MEDIA_POOL_BYTES = 16 << 20`, Venus `pool_bytes = (64 << 20) - media_bytes` for 48 MiB with encoder or 64 MiB with `--encoder off`).

## [2026-12-09] — `metal2vulkan` `624bab3` (`--no-metal-rt`) & ICD Loader Fixes

### Changed
- `.github/workflows/build-v27-metal.yml` (`7bfc497`): switched Mali-G610 Metal build to `--no-metal-rt` (`metal2vulkan` `624bab3` `vk12-floor`).
- Stubbed RT-only weak symbols to `nullptr` when linking `624bab3` (`845c490`) and added `vk_icdGetInstanceProcAddr` support in `open_loader` (`9228333`).
- Rebased `0111-icd-entry.patch` onto `trace-metal-vulkan-init.patch` with LF line endings and trailing newline (`e2a831c`, `66dceed`, `879c936`).
- Added and refined `tools/v27/patch-mali-metal-floor.py` for Mali-G610 unsupported Vulkan features (`8499a49`, `955aec8`, `ab2ec05`, prior to the `--no-metal-rt` switch).

## [2026-12-08] — `VENUS_POOL_FD`, `map_blob` Offset Fix & iOS 27.0.1 Image Build

### Added
- `docs/vivo-v27.md` (`0273fc1`) and `docs/vivo_v27_context_handoff.md` documenting Vivo V27 5G status and handoff context.
- Cloud workflow to build iOS 27.0.1 (`24A446`, `iPhone18,2`) image set with `--no-fairplay --no-sapd --no-camera --scale 3` (`0a81ccb`, `6ee4842`).
- `oneios_venus.rs`: enabled `virglrenderer` `debug_logger` (`58295e7`) and `CREATE_RES` / `SUBMIT_CMD` tracing (`6301e39`).

### Fixed
- `runtime/xnuhost/src/gpu3d_venus.rs` (`0273fc1`): returned pool-relative `off` / `b.off` in `map_blob` instead of `pool_pa + off` (`> 4 GiB`), eliminating `CMD_RESOURCE_MAP_BLOB` (`0x208`) `0x1205` / `e00002ca` failures.
- `runtime/xnuhost/src/gpu3d_venus.rs` (`9c5e798`, `83b152f`, `41e7374`): fixed `blob_flags` mask, logged ring rejects, initialized `IpcBlob` `ctx` / `in_ram_pool`, and matched `fd_type == 2` (`VIRGL_RESOURCE_FD_SHM`) for `VENUS_POOL_FD` shared `xnuhost-ram` mapping.

### Changed
- Archived upstream S24 Ultra/Xclipse docs into `docs/archive/` and added fast-context rules (`ecf4051`).

## [2026-12-07] — Darwin Mesa Venus ICD & Combined Mali Metal/Camera `gpuaddon`

### Added
- `.github/workflows/build-v27-metal.yml` (`f263f56`, `451a375`, `0d6bba5`): macOS workflow building `libvulkan_virtio.dylib` (substituted as `libvulkan_freedreno.dylib`), `NativeAdrenoMetal.bundle`, `H9ISP.mediacapture`, and `vivo-v27-combined.gpuaddon`.
- `tools/v27/vn_renderer_darwin.c` & `tools/v27/build-venus-icd.sh` (`f91d2a6`, `e04029b`, `b86131e`, `c3af3ec`, `f2a448c`): Darwin IOKit VirtIO-GPU Venus renderer backend (`IOAcceleratorES` type `0x4149`, `'NTNL'` `0x7200` tunnel) and Mesa iOS cross-build with `weak_import` and `dynamic_lookup`.
- macOS guest workflow foundation for `H9ISP` camera and Mesa Venus ICD (`785056f`, `80ca6f1`).
