# OneiOS Vivo V27 5G (`V2231`) — Architecture & Bug-Loop Audit

**Date:** `2026-12-13`  
**Base commit:** `9cd47db` (`main`)  
**Scope:** Static inspection of `runtime/xnuhost/`, `tools/v27/`, `external/virglrenderer/src/venus/`, `.github/workflows/build-v27*.yml`, and repo docs.

---

## Executive Summary

Repeated failures around Venus GPU initialization (`expired ring alive status` earlier, and now `VK_TIMEOUT` in `prime.rs` across `backboardd`, `SpringBoard`, `cameracaptured`, etc.) stem from **three structural contract mismatches** in the Venus memory/sync bridge rather than Mali-G610 driver speed:

1. **Critical — `ram_fd` vs `dma_buf` split-brain memory:** iOS guest tasks only map `ram_fd` (`xnuhost-ram`), so `xnuhost`'s `mmap(MAP_FIXED)` of a `/dev/dma_heap/system` `dma_buf` only changes `xnuhost`'s own VA, leaving guest CPU memory and Mali-G610 GPU memory completely disconnected.
2. **Critical — `drm-host-pool` dual-allocator collision + `munmap` hole:** `vkr_shm_pool` (`0..pool_size`) and `IpcConn.pool` (`2 MiB..pool_size`) allocate overlapping offsets in the same 48 MiB pool, and `conn_destroy_blob` calls `munmap` without restoring `ram_fd`.
3. **High — `vn_renderer_darwin.c` sync, wait, flush, and capset bugs:** `dw_submit` advances `s->value` prematurely, `dw_wait` ignores `wait_any` and `sync_values`, `dw_bo_flush`/`invalidate` are no-ops, and `vn_renderer_create_darwin` zeroes capset fields beyond `caps[0..3]`.

---

## 1. Critical #1 — `ram_fd` vs `dma_buf` Split-Brain Memory

### What the code does
- `runtime/xnuhost/src/mem.rs:2-4` and `runtime/xnuhost/src/task.rs:47,77-81`: every iOS task runs under a seccomp BPF filter that **only allows `mmap` of `ram_fd`, `trap_fd`, or anonymous memory**.
- `runtime/xnuhost/stub/src/main.rs:1040,1180`: guest page mappings (`drm-host-pool` and all guest RAM) are mapped into the iOS process exclusively from `ram_fd`.
- `external/virglrenderer/src/venus/vkr_context.c:470-485`: `blob_id == 0` transport shmem (`vkr_ring`, command streams) allocates from `vkr_shm_pool` inside `VENUS_POOL_FD` (`ram_fd`) and returns `fd_type == 2` (`VIRGL_RESOURCE_FD_SHM`). `runtime/xnuhost/src/gpu3d_venus.rs:720-724` matches `fd_type == 2` and leaves `ram_fd` shared between guest task, `xnuhost`, and `oneios-venus` — **which is why `ring=1` fences work**.
- `tools/v27/build-venus-lib.sh:148-221` (patching `vkr_device_memory.c`): host-visible `VkDeviceMemory` blobs (`blob_id != 0`) allocate from `/dev/dma_heap/system` (`fd_type == 0`, `VIRGL_RESOURCE_FD_DMABUF`) and import into Mali-G610 Vulkan.
- `runtime/xnuhost/src/gpu3d_venus.rs:728-745`: on `fd_type != 2`, `conn_create_blob` calls:
  ```rust
  libc::mmap(dst, map_len, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, owned.as_raw_fd(), ...)
  ```
  where `dst = pool_host + off` inside `xnuhost`'s process address space.

### Why this breaks
- `mmap(MAP_FIXED)` in `xnuhost` **only updates `xnuhost`'s own page tables**. It does **not** alter `ram_fd` (`xnuhost-ram`) or any iOS guest task's page tables.
- When `OneiOSAdreno.cpp` / `vn_renderer_darwin.c` maps a `HOST3D` `VkDeviceMemory` blob (`MAP_INFO_POOL` + `off`), the iOS guest reads/writes `ram_fd` at `pool_pa + off`. Meanwhile, Mali-G610 reads/writes the separate `/dev/dma_heap/system` `dma_buf` pages.
- Result: the guest and GPU never see each other's buffer/image/query/descriptor writes whenever `VkDeviceMemory` (`dma_buf`) is mapped via `drm-host-pool`.

### Viable architectural fixes
- **Option A (Shadow-sync via `oneios-venus`, minimal guest/kernel disruption):**
  - Keep `ram_fd` untouched in `xnuhost` (no `mmap(MAP_FIXED)` over `pool_host`, no `munmap`).
  - Pass `ram_fd` offsets (or map `ram_fd` pool pages in `oneios-venus`) and perform explicit `ram_fd <-> dma_buf` copies wrapped in `DMA_BUF_IOCTL_SYNC` (`START`/`END` RW) on `OP_SUBMIT_CMD` / `bo_flush` (host->GPU) and `OP_WAIT_FENCE` / `bo_invalidate` (GPU->host), OR hook `dw_bo_flush` / `dw_bo_invalidate` in `vn_renderer_darwin.c`.
- **Option B (True zero-copy in iOS tasks):**
  - Extend the VirtIO-GPU / `OneiOSAdreno.cpp` / `task.rs` seccomp + stub contract so host-allocated `dma_buf` fds can be `SCM_RIGHTS`-passed or mapped cleanly instead of overloading `ram_fd` `MAP_INFO_POOL`. (Larger cross-layer change.)

---

## 2. Critical #2 — `drm-host-pool` Allocator Collision & `munmap` VA Hole

### Overlap (`gpu3d_venus.rs:728` vs `vkr_context.c:354-396`)
- `oneios-venus` (`vkr_shm_pool_init_locked`, `vkr_context.c:354-356`) initializes a free-list spanning `[0, pool_size)` (`0..48 MiB`).
- `xnuhost` (`IpcConn` -> `Pool::new(pool_size)`, `gpu3d.rs:392-394`) independently initializes a second free-list spanning `[2 MiB, pool_size)` (`2..48 MiB`).
- Neither allocator knows about the other's allocations. Once `vkr_shm_pool` allocates past `2 MiB` (or `IpcConn.pool` allocates an offset already held by `vkr_shm_pool`), **ring/command-stream shared memory and `VkDeviceMemory` blobs collide in guest PA space**.

### Unmapped VA hole (`gpu3d_venus.rs:759-764`)
- `conn_destroy_blob` calls `libc::munmap(pool_host + b.base, b.size)` when `!b.in_ram_pool`.
- It never re-maps `ram_fd` back into `[pool_host + b.base, +b.size)`, leaving a `PROT_NONE`/unmapped hole in `xnuhost`'s guest RAM window (`mem.rs:39`). Any later `vkr_shm_pool` allocation or host `mem::ram()` access hitting that offset will `SIGSEGV` `xnuhost`.

### Fix
- Partition `pool_size` strictly into two disjoint ranges (e.g., first half/quarter for `vkr_shm_pool` via `VENUS_POOL_SIZE`, remainder for `IpcConn.pool`), or remove `xnuhost`-side `mmap(MAP_FIXED)`/`munmap` entirely under Option A above.

---

## 3. High #3 — `tools/v27/vn_renderer_darwin.c` Sync, Wait, Cache & Capset Bugs

Inspected `tools/v27/vn_renderer_darwin.c` (lines 301–520):
1. **Premature `dw_sync_read` (`dw_submit`, lines 367–373):**
   - `dw_submit` unconditionally writes `s->value = batch->sync_values[i]` immediately upon `DW_EXECBUFFER` return — **before** the host fence retires. Any Mesa `vn_renderer_sync_read()` call sees the target timeline value immediately even if GPU work is still pending or failed.
2. **Fence overwrite on shared sync (`dw_submit`, lines 367–373):**
   - Each `dw_sync` holds only a single `(ring, fence, has_fence)`. Reusing a sync before waiting overwrites the prior fence instead of tracking pending `(ring, fence, target_value)` or waiting cleanly.
3. **`dw_wait` ignores `wait->wait_any` and `wait->sync_values` (lines 378–399):**
   - `dw_wait` loops sequentially over `i = 0..wait->sync_count` blocking up to `wait->timeout` per sync, ignoring `wait->wait_any` and `wait->sync_values[i]`.
4. **`dw_bo_flush` & `dw_bo_invalidate` are no-ops (lines 301–302):**
   - On ARM64 Android (`dma_buf` / non-coherent host mappings) and for any shadow-sync path, empty flush/invalidate means CPU/GPU coherency is never enforced across submissions.
5. **Truncated capset copy (`vn_renderer_create_darwin`, lines 482–490):**
   - Only `caps[0..3]` (`wire_format_version`, `vk_xml_version`, `vk_ext_command_serialization_spec_version`, `vk_mesa_venus_protocol_spec_version`) and `caps[5..36]` (`vk_extension_mask`) are copied; `supports_blob_id_0`, `vk_ext_command_serialization_str_size`, `allow_vk_wait_syncs`, `supports_multiple_timelines`, and trailing Mesa `vn_renderer_info` fields remain `0` unless explicitly populated. (Verify exact layout against `external/mesa-droidvm/src/virtio/vulkan/vn_renderer.h` in CI.)

---

## 4. Medium #4 — Dead Code & Workspace Hygiene

- **Dead direct-Vulkan renderer (`runtime/xnuhost/src/gpu3d_venus.rs:17-570`):** `VenusRenderer` (`open()`) has a no-op `submit()` (line 527) and is never called (`gpu3d::venus_open` only calls `open_ipc` at `gpu3d.rs:162`). Removing or gating it avoids reading 550 lines of misleading code.
- **Legacy `metal2vulkan-rt` floor script (`tools/v27/patch-mali-metal-floor.py`):** `.github/workflows/build-v27-metal.yml:91,119` builds with `--no-metal-rt` (`metal2vulkan` `624bab3`), so `patch-mali-metal-floor.py` is unused legacy code from `8499a49`–`ab2ec05`.
- **Untracked root files:**
  - `android_port_workflow.md` duplicates `skills/android-port-workflow/SKILL.md`.
  - `prompt per 08 Des 2026 - 21.58.txt` is an old session prompt.
  - `vkjson.txt` is an untracked Mali-G610 Vulkan capability dump (useful reference, should live under `docs/` or be cleaned up).

---

## 5. Why Debugging Looped

1. **Stale context docs (`2026-12-08`):** `docs/vivo-v27.md` and `docs/vivo_v27_context_handoff.md` still reported `expired ring alive status` and pre-`624bab3` / pre-`dma_heap` state, causing new sessions to re-investigate solved symptoms.
2. **Missing Vivo V27 routing in `CLAUDE.md`:** `CLAUDE.md` still opened with S24 Ultra (`SM-S928`) instructions and referenced archived docs.
3. **Symptom-by-symptom patching:** Fixing `fd_type == 2`, `dma_heap`, pool size, and logging independently did not surface the split-brain `ram_fd` vs `dma_buf` disconnect between `xnuhost` and `task.rs`.

---

## 6. Ordered Fix Sequence (Status)

1. **[Verified on Vivo V27 in `522c929`]** Fix `ram_fd`/`dma_buf` split-brain via shadow-sync (`tools/v27/build-venus-lib.sh`), remove `IpcConn.pool` collision (`runtime/xnuhost/src/gpu3d_venus.rs`), and fix `vn_renderer_darwin.c` sync/wait/capset logic -> `VK_TIMEOUT` eliminated (`submits +563`, `frames +3`, `RP enc +24`).
2. **[Implemented — pending CI & device test]** Fix blank display & `48 MiB` pool exhaustion uncovered in `522c929` boot test:
   - Native `VK_EXT_external_memory_host` in Mesa Venus over `DW_CREATE_BLOB_USER` (`BLOB_HOST3D_GUEST`), eliminating `SpringBoard[30] problem surface import refused ... symbol: None`.
   - Unified guest-RAM shadow sync (`OP_CREATE_GUEST_RES` + `VENUS_RAM_HOST_VA` + `oneios_guest_bo_*`) and shrunk shmem pools (`8 MiB -> 1 MiB` CS, `1 MiB -> 256 KiB` reply).
   - 4-byte `VENUS_NOP_CMD` for zero-size `dw_submit` (`op 5 0xe00002c2`) and `build-v27-metal.yml` `macos-26` default runner.
3. **Once non-blank `frames > 0` displays on Vivo V27:**
   - Debug silent speaker (`oneios-audio` / `AAudio` routing).
   - Debug black Camera viewfinder (`cameracaptured` / `H9ISP.mediacapture` / `oneios-camera`).
