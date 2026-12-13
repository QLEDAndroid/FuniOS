# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Project Handoff

**Last updated:** `2026-12-13` (commit `9cd47db` on `main`)  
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
3. **Venus GPU Pool Expansion (`runtime/xnuhost/src/session/board.rs`, `2dc7bf1`):** `MEDIA_POOL_BYTES = 16 << 20`, Venus `pool_bytes = (64 << 20) - media_bytes` (`48 MiB`, or `64 MiB` with `--encoder off`). Fixed `venus_host pool: exhausted` / `OutOfMemory(Host)`.
4. **`VENUS_POOL_FD` & `map_blob` Offset (`gpu3d_venus.rs`, `0273fc1`, `41e7374`):** Shared `xnuhost-ram` mapping (`fd_type == 2`) + pool-relative `map_blob` offsets.
5. **Venus IPC & `vkr_queue.c` Diagnostics (`oneios_venus.rs` `fa44eb1`, `build-venus-lib.sh` `9cd47db`):** Logs `RETIRE_FENCE` (`ring > 0`), `SUBMIT_FENCE`, `SLOW op=` (`>= 50 ms`), plus `vkQueueSubmit` / `vkWaitSemaphores` / `vkWaitForFences` / `vkGetSemaphoreCounterValue` / `vkSignalSemaphore` details.

---

## 4. Current Active Blocker & Implemented Fixes (Pending Device Test)

- **Symptom being resolved:** Guest processes (`backboardd[63]`, `cameracaptured[61]`, `iconservicesagen[202]`, `SpringBoard[30]`, etc.) failed Metal init after 10 s with `no-device device: Vulkan(VkResultCode(2))` (`VK_TIMEOUT` in `prime.rs::batch()`).
- **Root-cause fixes implemented from [docs/vivo-v27-audit.md](vivo-v27-audit.md) (built in CI, pending on-device test):**
  1. **Shadow-synced `ram_fd` <-> `dma_buf` (`tools/v27/build-venus-lib.sh`):** Mappable `VkDeviceMemory` blobs export a `vkr_shm_pool` (`ram_fd`) slice (`fd_type == 2`) synced via 3-way page-diff + `DMA_BUF_IOCTL_SYNC` on `vkQueueSubmit` / `vkQueueSubmit2` / `vkr_queue_sync_retire` / `vkWaitSemaphores` / `vkGetSemaphoreCounterValue` / `vkWaitForFences` / `vkGetFenceStatus`.
  2. **Single `drm-host-pool` allocator (`runtime/xnuhost/src/gpu3d_venus.rs`):** Removed `IpcConn.pool`, `mmap(MAP_FIXED)`, and `munmap` over `pool_host` so `vkr_shm_pool` solely owns `drm-host-pool`.
  3. **`vn_renderer_darwin.c` & `build-venus-icd.sh`:** Fixed `dw_submit` premature `s->value` assignment & cross-ring overwrite, `dw_sync_read` fence polling, `dw_wait` `wait_any`/`sync_values`/deadline handling, and Venus capset field forwarding.

---

## 5. Immediate Next Steps & Stage C Roadmap

1. **Test fresh CI builds on Vivo V27** (deploy BOTH `xnuhost` + `oneios-venus` from `vivo-v27-runtime-arm64.zip` AND `vivo-v27-combined.gpuaddon` + `.cdhashes` from `vivo-v27-mali-metal.zip`) and inspect `xnuhost.log` (`shadow_export`, `shadow_sync`, `vkQueueSubmit`, `vkWaitSemaphores`, `oneios-gpu-report`).
2. **Once `frames > 0` renders:** Debug silent speaker (`oneios-audio` / `AAudio` routing) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture` / `oneios-camera`).
3. **Stage C Wishlist:** RAM tuning (`7422 MiB` host, `2560 MiB` guest) + safe Android trim, Dynamic Island + `Vivo V27 5G` identity, Vivo FlashCharge wattage bridge, Android ↔ iOS shared storage, and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
