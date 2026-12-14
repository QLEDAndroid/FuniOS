# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Project Handoff

**Last updated:** `2026-12-14` (Vivo V27 AHB fullscreen scaling + `mtk_battery/charge_full` real FCC fix + `build-v27.yml` host tests; `metal2vulkan-rt` build in progress)  
**Latest Checkpoint:** Live `--ram 2048M` boot of `2ac7ed9` kept host `MemAvailable >= 310 MiB` with zero OOM/RAM valve unlocks, delivered physical touch (`112` HID reports, `0` dropped), scanned `273/273` `ahb` frames, played `117840` audio frames (`device 3`), and attached `2` cameras (`H9ISP`), but hit `launchd` recovery reboot after 3 `backboardd` crashes (`SIGSEGV far=0x8` in `vn_renderer_shmem_cache_get` `list_del` + `SIGABRT` `vn_ring_submit abort on fatal`). Root cause: `dw_shmem_create()` in `tools/v27/vn_renderer_darwin.c` returned cached shmem without resetting `cached->refcount = VN_REFCOUNT_INIT(1)`, causing UAF/list corruption; patched and rebuilt via `build-v27-metal.yml` (which also seeds `oneios-tool` + `metal-cache`).  
**Related:** [Status](vivo-v27.md) · [Architecture Audit](vivo-v27-audit.md) · [Changelog](../CHANGELOG.md)

---

## 1. Target Hardware, OS & Repository

- **Device:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM **Mali-G610 MC4** (`vendor=0x13b5`, `device=0xa8670000`, Vulkan `1.3.219`, driver `0x9801000`), `7422 MiB` RAM, `39-bit` VA.
- **Guest OS:** **iOS 27.0.1 (`24A446`, `iPhone18,2`)** via OneiOS.
- **Repo:** `QLEDAndroid/OneiOS-Vivo-V27` (Windows: `C:\Users\Habibul\Downloads\OneiOS-Vivo-V27`).
- **Verified Mali-G610 Capabilities (`mali-vk-probe` & `vkjson.txt`):**
  - `VK_EXT_external_memory_dma_buf=YES`, `VK_ANDROID_external_memory_android_hardware_buffer=YES`, `VK_KHR_external_memory_fd=YES`, `VK_KHR_external_semaphore_fd=YES`, `VK_KHR_external_fence_fd=YES`, `VK_EXT_image_drm_format_modifier=YES`, `VK_KHR_timeline_semaphore=YES`, `VK_KHR_synchronization2=YES`, `VK_KHR_dynamic_rendering=YES`.
  - `/dev/dma_heap/system` and `/dev/dma_heap/system-uncached` present (`/dev/udmabuf` and `/dev/ion` absent).

---

## 2. Hard Constraints & Workflow Rules

- **Locked bootloader + temporary root (`ReSukiSU`):** ZERO flash writes, ZERO bootloader unlock, ZERO data loss. All runtime files, configs, and logs stay under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`.
- **Keep `surfaceflinger` running:** `--display shm --gpu venus --hz 120 --scale 3` + `oneios-display`.
- **Low-end Windows laptop:** NEVER install Rust, Android NDK, LLVM, or Docker locally. All builds run on GitHub Actions:
  - `.github/workflows/build-v27-metal.yml` (macOS runner -> `vivo-v27-mali-metal.zip` with `vivo-v27-combined.gpuaddon` + `.cdhashes`).
  - `.github/workflows/build-v27.yml` (`ubuntu-24.04` runner -> `vivo-v27-runtime-arm64.zip` with `bin/xnuhost`, `bin/oneios-venus`, `bin/mali-vk-probe`, `lib/libvirglrenderer_venus.a`).
- **PowerShell + ADB rules:**
  - Always use `& 'C:\adb\adb.exe'`.
  - Never leave temporary `.sh` files in the repo root.
  - Never put `|` or `()` inside `adb shell su -c "..."`; pipe output to PowerShell `Select-String` instead.
  - Pipe single-quoted here-strings (`@' ... '@ | python -`) for inline Python in PowerShell.
  - Always deploy `gpuaddon` and `gpuaddon.cdhashes` **together** to `/data/local/tmp/oneios/runtime/kernel/24A446/`.

### Standard Two-Tab Deploy, Boot & Log Workflow
- **Tab A (Deploy & Boot):**
```powershell
$dst = "$env:TEMP\v27-runtime-deploy"
Remove-Item $dst -Recurse -Force -ErrorAction SilentlyContinue
Expand-Archive "$env:USERPROFILE\Downloads\vivo-v27-runtime-arm64.zip" $dst -Force

& 'C:\adb\adb.exe' push "$dst\bin\oneios-venus" /data/local/tmp/staging/oneios-venus
& 'C:\adb\adb.exe' shell su -c "cp /data/local/tmp/staging/oneios-venus /data/local/tmp/oneios/runtime/bin/oneios-venus && chmod 755 /data/local/tmp/oneios/runtime/bin/oneios-venus"
& 'C:\adb\adb.exe' shell su -c ": > /data/local/tmp/oneios/logs/xnuhost.log"
& 'C:\adb\adb.exe' shell su -c "VIRGL_LOG_LEVEL=info sh /data/local/tmp/oneios/run-ios27.sh"
```
- **Tab B (Log Analysis):**
```powershell
$log = & 'C:\adb\adb.exe' shell su -c "cat /data/local/tmp/oneios/logs/xnuhost.log"
$log | Select-String "vkQueueSubmit|vkWaitSemaphores|vkWaitForFences|vkGetSemaphoreCounterValue|vkSignalSemaphore|SUBMIT_FENCE|RETIRE_FENCE|SLOW op=|oneios-gpu-text|oneios-gpu-report|oneios-venus\[vkr" | Select-Object -Last 80
```
- To exit iOS mode: unplug/replug USB and run `pkill -x xnuhost; pkill -x oneios-display`, or hold **Power + Volume Down** (~10s).

---

## 3. Completed & Verified Fixes (Do Not Revert)

1. **`0111-icd-entry.patch` & `--no-metal-rt` (`build-v27-metal.yml`, `metal2vulkan` `624bab3`):** Rebased onto `trace-metal-vulkan-init.patch`; `NativeAdrenoMetal` + `libvulkan_freedreno.dylib` (`vn_renderer_darwin.c`) load cleanly (`code signature ... error 0`, `library validation ... error 0`).
2. **Venus `dma_buf` Allocation (`tools/v27/build-venus-lib.sh`, `5b07b0e`):** Patched `vkr_device_memory.c` with `#elif defined(__ANDROID__)` using `/dev/dma_heap/system` (`ONEIOS_DMA_HEAP_IOCTL_ALLOC`). Verified `CREATE_RES blob_id=9 ok=true fd_type=0`.
3. **Venus GPU Pool Expansion (`runtime/xnuhost/src/session/board.rs`, `2dc7bf1`):** `MEDIA_POOL_BYTES = 16 << 20`, Venus `pool_bytes = (64 << 20) - media_bytes` (`48 MiB`, or `64 MiB` with `--encoder off`).
4. **`VENUS_POOL_FD` & `map_blob` Offset (`gpu3d_venus.rs`, `0273fc1`, `41e7374`):** Shared `xnuhost-ram` mapping (`fd_type == 2`) + pool-relative `map_blob` offsets.
5. **Venus IPC & `vkr_queue.c` Diagnostics (`oneios_venus.rs` `fa44eb1`, `build-venus-lib.sh` `9cd47db`):** Logs `RETIRE_FENCE` (`ring > 0`), `SUBMIT_FENCE`, `SLOW op=` (`>= 50 ms`), plus `vkQueueSubmit` / `vkWaitSemaphores` / `vkWaitForFences` / `vkGetSemaphoreCounterValue` / `vkSignalSemaphore` details.
6. **`VK_TIMEOUT` Resolved (`522c929`, verified on Vivo V27):** 3-way page-diff shadow sync, single `vkr_shm_pool` ownership, and `vn_renderer_darwin.c` sync/wait/capset fixes unblocked `backboardd[63]`, `cameracaptured[61]`, and `SpringBoard[30]` (`submits +563`, `frames +3`, `RP enc +24`, `fence timeouts +0`).

---

## 4. Current Active Fix Batch (Built via CI, Pending Device Test)

- **Issues found in `522c929` boot log (`xnuhost.log`):**
  1. **Blank display (`frame 1..33 blank`):** `SpringBoard[30] problem surface import refused ... symbol: None` — `metal2vulkan`'s `import_host_memory()` needed `VK_EXT_external_memory_host` for `IOSurface` imports, which Mali-G610 and Mesa Venus did not expose.
  2. **`48 MiB` `venus_host pool` exhaustion on 4th context:** `iconservicesagen[200]` and `MercuryPosterExt[261]` failed with `venus_host pool: exhausted (8388608 wanted)` because 3 contexts consumed `~44 MiB` (`8 MiB` CS shmem + `1 MiB` reply + `4 MiB` `m2v` slab each).
  3. **`refusals +2 (op 5 0xe00002c2)`:** Fence-only `dw_submit` with `cs_size == 0` hit `CMD_SUBMIT_3D`'s `size == 0` guard.
- **Fixes implemented:**
  1. **`VK_EXT_external_memory_host` in Mesa Venus (`build-venus-icd.sh`, `vn_renderer_darwin.c`):** Native Darwin extension (`minImportedHostPointerAlignment = 4096`), `vn_GetMemoryHostPointerPropertiesEXT`, `vkCreateDevice` extension filtering, and `VkImportMemoryHostPointerInfoEXT` wired over `DW_CREATE_BLOB_USER` (`BLOB_HOST3D_GUEST`).
  2. **Unified Guest-RAM Shadow Sync (`gpu3d_venus.rs`, `oneios_venus.rs`, `build-venus-lib.sh`, `vn_renderer_darwin.c`):** Moves `VkDeviceMemory` and `IOSurface` imports onto guest RAM (`OP_CREATE_GUEST_RES` + `VENUS_RAM_HOST_VA` + refcounted `oneios_dma_bo`) so only transport rings/shmem use `drm-host-pool`.
  3. **Shrunk Shmem Pools (`build-venus-icd.sh`):** `cs_shmem_pool` `8 MiB -> 1 MiB`, `reply_shmem_pool` `1 MiB -> 256 KiB` (`~9.13 MiB -> ~1.38 MiB` per context).
  4. **Fence-only `dw_submit` NOP (`vn_renderer_darwin.c`, `gpu3d_venus.rs`) & `build-v27-metal.yml` `macos-26` default runner.**

---

## 5. Immediate Next Steps & Stage C Roadmap

1. **Deploy & test CI perf/stability batch (`build-v27.yml` + `build-v27-metal.yml`):** `0116` `MIN(1024 MiB, max_mem / 8)` guest threshold, `oneios-venus` hardening (`RLIMIT_NOFILE`, `SIGPIPE`, `oom_score_adj=-900`) + 1-FD BOs + `HOST_VISIBLE`/external shadow sync + 4 KiB `page_hashes` + `submit_gen` dedup, `metal2vulkan-rt` + `patch-mali-metal-floor.py`, and `vivo-v27` 6+2 `MT6886` host defaults (`ram-session-reserve=512M`, `task-trim-idle=60`, `thermal-cap-uclamp-max=576`, `ONEIOS_CPU_PIN_CORE_CTL=1`, stock `0x188`) + `boot-args` headroom warning.
2. **Test `--mem 2048` & Lock Screen -> Home Screen transition:** Check `host MemAvailable > 300 MiB` without `zram0` unlock/thrash, inspect why Lock Screen `6:44` clock rendered dim while `Sun Dec 13`/icons/status bar rendered crisp white (`MercuryPosterExtension` / `tiann/iDroid@948f5bd` patches `0022`/`0028`/`0034` / `boot-gpu.sh` flags), and verify touch swipe to Home Screen.
2. **Stage B Audio & Camera:** Debug silent speaker (`oneios-audio` / `AAudio` routing) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture` / `oneios-camera`).
3. **Stage C Wishlist:** RAM tuning (`7422 MiB` host, `2048–2560 MiB` guest) + safe Android trim, Dynamic Island + `Vivo V27 5G` identity, Vivo FlashCharge wattage bridge, Android ↔ iOS shared storage, App Store sign-in + download/install (`tools/sapd` + `denialofgravity/ios-redfin` `libmescal.m` / `sapd-wrap` / fresh-vnode re-sign), and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
