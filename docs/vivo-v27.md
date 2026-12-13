# Vivo V27 5G (`V2231`) — iOS 27.0.1 (`24A446`) Port Status

**Updated:** `2026-12-13` (`2ac7ed9` Lock Screen reached on Vivo V27; `build-v27-metal.yml` cached ICD-only fast path + App Store Stage C roadmap)  
**Current Status:** On `2ac7ed9` (trimmed 300s boot), **iOS 27 Lock Screen rendered live** (`100%` battery, `Sun Dec 13`, dim `6:44` clock, flashlight/camera buttons, home bar; `0` `NotRepresentable`, `0` `invalid res_id`, `drawn` surfaces across `backboardd`/`SpringBoard`). Host `MemAvailable` hit `297 MiB` with `4008 MiB` zram swap used (`+211,666` swap-ins), so testing `--mem 2048` next is recommended. Added `actions/cache@v4` + ICD-only fast repack to [build-v27-metal.yml](../.github/workflows/build-v27-metal.yml).  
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
1. **Interactive Home Screen & RAM Tuning (`--mem 2048`):** Boot with `--mem 2048` (and investigate dark `6:44` Lock Screen clock vibrancy / `MercuryPosterExtension` shader state + touch-to-Home Screen) while keeping `MemAvailable > 300 MiB` without `zram0` swap thrash.
2. **Stage B Audio & Camera:** Debug silent speaker (`oneios-audio` / `AAudio` routing — `159600` frames already played cleanly) and black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture`).
3. **Stage C Roadmap:** Safe RAM/background trim (`7422 MiB` host, `2048–2560 MiB` guest), Dynamic Island + `Vivo V27 5G` identity, FlashCharge wattage bridge, Android ↔ iOS shared storage, App Store sign-in + download/install (`tools/sapd` + `denialofgravity/ios-redfin` `libmescal.m` / `sapd-wrap` / fresh-vnode re-sign), and toggleable rootless Jailbreak (`jb=0/1`) + Manager APK.
