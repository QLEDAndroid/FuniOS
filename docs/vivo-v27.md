# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Port Status

**Updated:** `2026-12-13` (`9cd47db`)  
**Docs:** [Handoff](vivo_v27_context_handoff.md) · [Architecture Audit](vivo-v27-audit.md) · [Changelog](../CHANGELOG.md)

- **Target:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM **Mali-G610 MC4** (`vendor=0x13b5`, `device=0xa8670000`, Vulkan `1.3.219`, driver `0x9801000`), `7422 MiB` RAM, `39-bit` VA, locked bootloader + `ReSukiSU` temporary root.
- **Constraints:** Everything stays under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`; keep `surfaceflinger` running (`--display shm --gpu venus --hz 120 --scale 3`); all builds run on GitHub Actions (`QLEDAndroid/OneiOS-Vivo-V27`).

## Completed & Verified
- **Metal + Venus ICD Addon (`build-v27-metal.yml`):** `--no-metal-rt` (`metal2vulkan` `624bab3`), rebased `0111-icd-entry.patch`, weak RT symbol stubs, `vk_icdGetInstanceProcAddr` loader fix, Darwin IOKit `libvulkan_virtio.dylib` (`vn_renderer_darwin.c`), and `H9ISP.mediacapture` packed in `vivo-v27-combined.gpuaddon` (`code signature ... error 0`, `library validation ... error 0`).
- **Host Venus IPC & `dma_heap` (`build-v27.yml`):**
  - `/dev/dma_heap/system` allocator in `vkr_device_memory.c` (`5b07b0e`, `CREATE_RES blob_id=9 ok=true fd_type=0`).
  - Expanded Venus GPU pool (`2dc7bf1`, `48 MiB` with encoder / `64 MiB` with `--encoder off`); zero `venus_host pool: exhausted` errors.
  - `VENUS_POOL_FD` shared `xnuhost-ram` mapping (`fd_type == 2`) + `map_blob` pool-relative offset (`0273fc1`).
  - `oneios-venus` fence/slow-op tracing (`fa44eb1`) and `vkr_queue.c` queue/semaphore diagnostics (`9cd47db`, CI run `49097217816`).
- **iOS 27.0.1 (`24A446`, `iPhone18,2`) Boot:** Boots to SpringBoard (CPU/2D fallback) with Lock/Home Screen, Control Center, Wi-Fi, Touch, Haptics, and `oneios-display` (`120 Hz`).

## Active Blockers & Next Steps
1. **`VK_TIMEOUT` in `prime.rs` (`no-device device: Vulkan(VkResultCode(2))`):**
   - `ring=1` fences retire immediately and `SLOW op=` is 0, but `vkWaitSemaphores` times out over 10 s.
   - Audit ([docs/vivo-v27-audit.md](vivo-v27-audit.md)) identified three root causes:
     1. `ram_fd` vs `dma_buf` split-brain memory (`gpu3d_venus.rs:728-745` vs `task.rs:77-81`).
     2. `vkr_shm_pool` (`0..48 MiB`) vs `IpcConn.pool` (`2..48 MiB`) overlap + `munmap` VA hole (`gpu3d_venus.rs:761`).
     3. `vn_renderer_darwin.c` premature `dw_submit` sync value, `dw_wait` ignoring `wait_any`/`sync_values`, no-op flush/invalidate, and truncated capset copy.
   - **Next:** Deploy `9cd47db` (`vivo-v27-runtime-arm64`) once to read `vkr_queue.c` logs, then fix the memory/sync contract above.
2. **After `frames > 0` renders:** Debug silent speaker (`oneios-audio` / `AAudio` routing) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture`).
3. **Stage C Wishlist:** Safe RAM/background trim (`7422 MiB` host, `2560 MiB` guest), Dynamic Island + `Vivo V27 5G` identity, FlashCharge wattage bridge, Android ↔ iOS shared storage, and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
