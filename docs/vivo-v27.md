# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Port Status

**Updated:** `2026-12-13` (pending device test of shadow-sync + Darwin sync/capset fixes)  
**Docs:** [Handoff](vivo_v27_context_handoff.md) · [Architecture Audit](vivo-v27-audit.md) · [Changelog](../CHANGELOG.md)

- **Target:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM **Mali-G610 MC4** (`vendor=0x13b5`, `device=0xa8670000`, Vulkan `1.3.219`, driver `0x9801000`), `7422 MiB` RAM, `39-bit` VA, locked bootloader + `ReSukiSU` temporary root.
- **Constraints:** Everything stays under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`; keep `surfaceflinger` running (`--display shm --gpu venus --hz 120 --scale 3`); all builds run on GitHub Actions (`QLEDAndroid/OneiOS-Vivo-V27`).

## Completed & Built (Pending Device Verification)
- **Metal + Venus ICD Addon (`build-v27-metal.yml`):** `--no-metal-rt` (`metal2vulkan` `624bab3`), rebased `0111-icd-entry.patch`, weak RT symbol stubs, `vk_icdGetInstanceProcAddr` loader fix, Darwin IOKit `libvulkan_virtio.dylib` (`vn_renderer_darwin.c`), and `H9ISP.mediacapture` packed in `vivo-v27-combined.gpuaddon`.
- **Host Venus IPC & `dma_heap` (`build-v27.yml`):**
  - `/dev/dma_heap/system` allocator + 3-way page-diff shadow sync (`oneios_shadow_sync_to_gpu` / `from_gpu` in `vkr_device_memory.c` / `vkr_context.c` / `vkr_queue.c`).
  - Expanded Venus GPU pool (`2dc7bf1`, `48 MiB` with encoder / `64 MiB` with `--encoder off`) owned solely by `vkr_shm_pool`; removed `gpu3d_venus.rs` `IpcConn.pool` collision and `MAP_FIXED` / `munmap` hole.
  - `vn_renderer_darwin.c` & `build-venus-icd.sh`: fixed `dw_submit` / `dw_sync_read` / `dw_wait` (`wait_any`, `sync_values`, deadline) and capset propagation.
  - `oneios-venus` fence/slow-op tracing (`fa44eb1`) and `vkr_queue.c` queue/semaphore diagnostics (`9cd47db`).
- **iOS 27.0.1 (`24A446`, `iPhone18,2`) Boot:** Boots to SpringBoard (CPU/2D fallback) with Lock/Home Screen, Control Center, Wi-Fi, Touch, Haptics, and `oneios-display` (`120 Hz`).

## Active Blockers & Next Steps
1. **Verify `VK_TIMEOUT` resolution on Vivo V27:** Deploy BOTH `vivo-v27-runtime-arm64.zip` (`xnuhost` + `oneios-venus`) and `vivo-v27-mali-metal.zip` (`vivo-v27-combined.gpuaddon` + `.cdhashes`) and inspect `xnuhost.log` for `oneios: shadow_export`, `shadow_sync`, `vkQueueSubmit`, `vkWaitSemaphores`, and `frames > 0`.
2. **After `frames > 0` renders:** Debug silent speaker (`oneios-audio` / `AAudio` routing) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture`).
3. **Stage C Wishlist:** Safe RAM/background trim (`7422 MiB` host, `2560 MiB` guest), Dynamic Island + `Vivo V27 5G` identity, FlashCharge wattage bridge, Android ↔ iOS shared storage, and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
