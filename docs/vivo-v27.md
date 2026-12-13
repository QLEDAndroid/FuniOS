# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Port Status

**Updated:** `2026-12-13` (`db17cb8` verified `NotRepresentable=0` + `1080x2400` `IOSurface` import; controlq barrier + `VN_PERF_NO_*_FEEDBACK` + `oneios_last_synced` queued for parallel CI)  
**Current Status:** On `db17cb8`, `NotRepresentable` is `0`, `backboardd` imported `1080x2400` `IOSurface`s (`20 MiB`) and ran `frames +6` (`4.58 ms` mean); fixed `postDetached` `invalid res_id` race (`dw_sync_controlq`) and guest-RAM feedback polling (`VN_PERF_NO_*_FEEDBACK` + `oneios_last_synced`).  
**Docs:** [Handoff](vivo_v27_context_handoff.md) · [Architecture Audit](vivo-v27-audit.md) · [Changelog](../CHANGELOG.md)

- **Target:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM **Mali-G610 MC4** (`vendor=0x13b5`, `device=0xa8670000`, Vulkan `1.3.219`, driver `0x9801000`), `7422 MiB` RAM, `39-bit` VA, locked bootloader + `ReSukiSU` temporary root.
- **Constraints:** Everything stays under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`; keep `surfaceflinger` running (`--display shm --gpu venus --hz 120 --scale 3`); all builds run on GitHub Actions (`QLEDAndroid/OneiOS-Vivo-V27`).

## Verified on Live Hardware (`522c929`)
- **`VK_TIMEOUT` Resolved:** `backboardd[63]` (`ctx=16`), `cameracaptured[61]` (`ctx=18`), and `SpringBoard[30]` (`ctx=20`) all created Mali-G610 Metal devices, built `m2v` shader caches, and submitted GPU work (`submits +563 (fenced +6)`, `frames +3`, `RP enc +24 inst +16`, `vkWaitSemaphores ret=0 want0=1 cur0=1`, `fence timeouts +0`).

## Built / Queued for Next Live Boot Test
- **`VK_EXT_external_memory_host` + `IOSurface` Import (`build-venus-icd.sh`, `vn_renderer_darwin.c`):** Native Darwin implementation wiring `VkImportMemoryHostPointerInfoEXT` through `DW_CREATE_BLOB_USER` (`BLOB_HOST3D_GUEST`), eliminating `SpringBoard[30] problem surface import refused ... symbol: None` (`frame 1..33 blank`).
- **Zero-Pool `BLOB_HOST3D_GUEST` Shadow Sync + Shrunk Venus Shmem (`gpu3d_venus.rs`, `oneios_venus.rs`, `build-venus-lib.sh`, `build-venus-icd.sh`):** Moves `VkDeviceMemory` and `IOSurface` allocations onto `2560 MiB` guest RAM via `OP_CREATE_GUEST_RES` + `VENUS_RAM_HOST_VA` and shrinks per-context Venus transport shmem (`8 MiB -> 1 MiB` CS, `1 MiB -> 256 KiB` reply), fixing `venus_host pool: exhausted (8388608 wanted)` on 4th+ contexts.
- **`op 5 0xe00002c2` Fix (`vn_renderer_darwin.c`, `gpu3d_venus.rs`):** 4-byte `VENUS_NOP_CMD` for fence-only `dw_submit`.
- **`build-v27-metal.yml`:** Default runner switched from `macos-15-intel` to `macos-26`.

## Active Next Steps
1. **Verify Live Display Output on Vivo V27:** Deploy BOTH `vivo-v27-runtime-arm64.zip` (`xnuhost` + `oneios-venus`) and `vivo-v27-mali-metal.zip` (`vivo-v27-combined.gpuaddon` + `.cdhashes`) and confirm zero `surface import refused`, zero `venus_host pool: exhausted`, and visible non-blank `oneios-display` frames.
2. **After `frames > 0` displays:** Debug silent speaker (`oneios-audio` / `AAudio` routing) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture`).
3. **Stage C Wishlist:** Safe RAM/background trim (`7422 MiB` host, `2560 MiB` guest), Dynamic Island + `Vivo V27 5G` identity, FlashCharge wattage bridge, Android ↔ iOS shared storage, and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
