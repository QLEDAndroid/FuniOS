#!/usr/bin/env bash
set -euo pipefail

TC="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"
CC="$TC/aarch64-linux-android30-clang"
AR="$TC/llvm-ar"
V="external/virglrenderer"
OUT="build-venus"

mkdir -p "$OUT/obj" "$OUT/gen" stage-v27/lib

if [ ! -f /usr/include/libdrm/drm_fourcc.h ]; then
  sudo apt-get update -qq && sudo apt-get install -y -qq libdrm-dev > /dev/null
fi

# Generate all vkr_*_gen.h headers into $OUT/gen in one shot
python3 "$V/src/venus/vkr_device_object.py" -o "$OUT/gen" "$V/src/venus/vkr_device_object.json"
ls -la "$OUT/gen"

# Standalone config.h for the Venus build path.  This intentionally does NOT
# include runtime/xnuhost/drm2kgsl/config.h (which enables ENABLE_DRM and the
# glibc-only HAVE_PTHREAD_SETAFFINITY that Android Bionic lacks).  Only the
# macros actually consumed by external/virglrenderer/src/** are defined here.
cat > "$OUT/config.h" <<'EOF'
#ifndef BUILD_VENUS_CONFIG_H
#define BUILD_VENUS_CONFIG_H
#pragma once

/* Venus feature toggles.  Sources check these via #ifdef, so the disabled
 * ones MUST be left undefined (defining them to 0 still enables the code). */
#define ENABLE_VENUS 1
#define VIRGL_RENDERER_UNSTABLE_APIS 1
#define ENABLE_VENUS_VALIDATE 0
#define ENABLE_RENDER_SERVER_WORKER_THREAD 1
#undef  ENABLE_DRM
#undef  ENABLE_MINIGBM_ALLOCATION
#undef  ENABLE_GBM_ALLOCATION
#undef  HAVE_PTHREAD_SETAFFINITY

/* Endianness -- u_endian.h hard-errors without these. */
#define UTIL_ARCH_LITTLE_ENDIAN 1
#define UTIL_ARCH_BIG_ENDIAN 0

/* HAVE_CONFIG_H so non-vkr sources (virgl_util.c) pick up this file. */
#define HAVE_CONFIG_H 1

/* Pthread / libc features available on Android Bionic (API >= 30). */
#define HAVE_PTHREAD 1
#define HAVE_PTHREAD_CONDATTR_SETCLOCK 1
#define HAVE_DLFCN_H 1
#define HAVE_SYS_UIO_H 1
#define HAVE_SYS_EVENTFD_H 1
#define HAVE_EVENTFD_H 1
#define HAVE_MEMFD_CREATE 1
#define HAVE_STRTOK_R 1
#define HAVE_TIMESPEC_GET 1

/* Compiler builtins & function attributes -- clang on NDK supports all. */
#define HAVE___BUILTIN_BSWAP32 1
#define HAVE___BUILTIN_BSWAP64 1
#define HAVE___BUILTIN_CLZ 1
#define HAVE___BUILTIN_CLZLL 1
#define HAVE___BUILTIN_EXPECT 1
#define HAVE___BUILTIN_FFS 1
#define HAVE___BUILTIN_FFSLL 1
#define HAVE___BUILTIN_POPCOUNT 1
#define HAVE___BUILTIN_POPCOUNTLL 1
#define HAVE___BUILTIN_TYPES_COMPATIBLE_P 1
#define HAVE___BUILTIN_UNREACHABLE 1
#define HAVE_FUNC_ATTRIBUTE_CONST 1
#define HAVE_FUNC_ATTRIBUTE_FLATTEN 1
#define HAVE_FUNC_ATTRIBUTE_FORMAT 1
#define HAVE_FUNC_ATTRIBUTE_MALLOC 1
#define HAVE_FUNC_ATTRIBUTE_NORETURN 1
#define HAVE_FUNC_ATTRIBUTE_PACKED 1
#define HAVE_FUNC_ATTRIBUTE_PURE 1
#define HAVE_FUNC_ATTRIBUTE_RETURNS_NONNULL 1
#define HAVE_FUNC_ATTRIBUTE_UNUSED 1
#define HAVE_FUNC_ATTRIBUTE_WARN_UNUSED_RESULT 1
#define HAVE_FUNC_ATTRIBUTE_WEAK 1

#endif /* BUILD_VENUS_CONFIG_H */
EOF

CFLAGS=(
  -O2 -fPIC -std=gnu11 -D_GNU_SOURCE -DHAVE_CONFIG_H -include "$OUT/config.h"
  -Wno-unused-parameter -Wno-missing-field-initializers -Wno-sign-compare -Wno-deprecated-declarations
  -I"$OUT"
  -I"$OUT/gen"
  -I"$V/src" -I"$V/src/venus" -I"$V/src/venus/venus-protocol"
  -I"$V/src/drm" -I"$V/src/drm/drm-uapi"
  -I"$V/src/mesa" -I"$V/src/mesa/util" -I"$V/src/mesa/compat" -I"$V/src/mesa/pipe"
  -I"$V/src/gallium/include" -I"$V/src/gallium/auxiliary" -I"$V/src/gallium/auxiliary/util"
  -I/usr/include/libdrm
)

cat > "$OUT/os_misc_android.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
void os_log_message(const char *message) {
  if (message) { fputs(message, stderr); fflush(stderr); }
}
const char *os_get_option(const char *name) {
  return name ? getenv(name) : NULL;
}
EOF

python3 - "$V/src/venus/vkr_context.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "oneios: vkr_shm_pool_ext" not in txt:
    old_pool_end = """   mtx_unlock(&vkr_shm_pool.mutex);
   return true;
}

static bool
vkr_context_create_resource_from_shm("""
    new_pool_end = """   mtx_unlock(&vkr_shm_pool.mutex);
   return true;
}

/* oneios: vkr_shm_pool_ext */
void *
vkr_shm_pool_alloc_ext(uint64_t size,
                       uint64_t *out_off,
                       int *out_fd,
                       uint64_t *out_fd_offset)
{
   uint64_t off = 0;
   void *ptr = vkr_shm_pool_alloc(size, &off);
   if (!ptr)
      return NULL;
   if (out_off)
      *out_off = off;
   if (out_fd)
      *out_fd = vkr_shm_pool.fd;
   if (out_fd_offset)
      *out_fd_offset = vkr_shm_pool.fd_offset;
   return ptr;
}

bool
vkr_shm_pool_free_ext(void *ptr, uint64_t size)
{
   return vkr_shm_pool_free(ptr, size);
}

static bool
vkr_context_create_resource_from_shm("""
    assert old_pool_end in txt, "vkr_context.c vkr_shm_pool_free anchor not found"
    txt = txt.replace(old_pool_end, new_pool_end, 1)

    old_import = """   if (!vkr_context_import_resource_internal(ctx, res_id, blob_size, blob.type, res_fd,
                                             NULL)) {"""
    new_import = """   enum virgl_resource_fd_type res_fd_type =
      (blob.type == VIRGL_RESOURCE_FD_SHM) ? VIRGL_RESOURCE_FD_INVALID : blob.type;
   if (!vkr_context_import_resource_internal(ctx, res_id, blob_size, res_fd_type, res_fd,
                                             NULL)) {"""
    assert old_import in txt, "vkr_context.c device_memory import anchor not found"
    txt = txt.replace(old_import, new_import, 1)

    old_create = """bool
vkr_context_create_resource(struct vkr_context *ctx,
                            uint32_t res_id,
                            uint64_t blob_id,
                            uint64_t blob_size,
                            uint32_t blob_flags,
                            struct virgl_context_blob *out_blob)"""
    new_create = """extern bool
oneios_guest_bo_attach_mem(uint32_t ctx_id,
                           uint32_t res_id,
                           struct vkr_device_memory *mem,
                           uint64_t blob_size,
                           const void *entries,
                           uint32_t entry_count);
extern int
oneios_guest_bo_create_external(uint32_t ctx_id,
                                uint32_t res_id,
                                uint64_t blob_size,
                                const void *entries,
                                uint32_t entry_count);
extern void
oneios_guest_bo_detach(uint32_t ctx_id, uint32_t res_id);

bool
vkr_context_create_guest_resource(struct vkr_context *ctx,
                                  uint32_t res_id,
                                  uint64_t blob_id,
                                  uint64_t blob_size,
                                  UNUSED uint32_t blob_flags,
                                  const void *entries,
                                  uint32_t entry_count)
{
   if (vkr_context_get_resource(ctx, res_id))
      return false;

   struct vkr_device_memory *mem = blob_id ? vkr_context_get_object(ctx, blob_id) : NULL;
   if (mem && mem->base.type == VK_OBJECT_TYPE_DEVICE_MEMORY) {
      if (mem->exported)
         return false;
      if (!oneios_guest_bo_attach_mem(ctx->ctx_id, res_id, mem, blob_size, entries, entry_count))
         return false;
      if (!vkr_context_import_resource_internal(ctx, res_id, blob_size,
                                                VIRGL_RESOURCE_FD_INVALID, -1, NULL)) {
         oneios_guest_bo_detach(ctx->ctx_id, res_id);
         return false;
      }
      mem->exported = true;
      return true;
   }

   int dmabuf_fd = oneios_guest_bo_create_external(ctx->ctx_id, res_id, blob_size,
                                                   entries, entry_count);
   if (dmabuf_fd < 0)
      return false;

   const size_t page_size = (size_t)getpagesize();
   uint64_t aligned_size = (blob_size + page_size - 1) & ~(uint64_t)(page_size - 1);
   if (aligned_size < page_size)
      aligned_size = page_size;
   if (!vkr_context_import_resource_internal(ctx, res_id, aligned_size,
                                             VIRGL_RESOURCE_FD_DMABUF, dmabuf_fd, NULL)) {
      close(dmabuf_fd);
      oneios_guest_bo_detach(ctx->ctx_id, res_id);
      return false;
   }
   return true;
}

bool
vkr_context_create_resource(struct vkr_context *ctx,
                            uint32_t res_id,
                            uint64_t blob_id,
                            uint64_t blob_size,
                            uint32_t blob_flags,
                            struct virgl_context_blob *out_blob)"""
    assert old_create in txt, "vkr_context.c vkr_context_create_resource anchor not found"
    txt = txt.replace(old_create, new_create, 1)

    p.write_text(txt)
    print("Patched vkr_context.c for vkr_shm_pool_alloc_ext and guest-RAM resources")
PYEOF

python3 - "$V/src/venus/vkr_device_memory.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "ONEIOS_DMA_HEAP_IOCTL_ALLOC" not in txt:
    old = """#else

static inline int
vkr_gbm_bo_get_fd(ASSERTED void *gbm_bo)
{
   vkr_log("minigbm_allocation is not enabled");
   assert(!gbm_bo);
   return -1;
}

static inline void
vkr_gbm_bo_destroy(ASSERTED void *gbm_bo)
{
   vkr_log("minigbm_allocation is not enabled");
   assert(!gbm_bo);
}

static inline VkResult
vkr_gbm_get_fd_info_from_allocation_info(UNUSED struct vkr_physical_device *physical_dev,
                                         UNUSED const VkMemoryAllocateInfo *alloc_info,
                                         UNUSED void **out_gbm_bo,
                                         UNUSED VkImportMemoryFdInfoKHR *out_fd_info)
{
   vkr_log("minigbm_allocation is not enabled");
   return VK_ERROR_OUT_OF_DEVICE_MEMORY;
}

#endif /* ENABLE_GBM_ALLOCATION */"""
    new = """#elif defined(__ANDROID__)
#include <fcntl.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "vkr_device.h"

extern void *
vkr_shm_pool_alloc_ext(uint64_t size,
                       uint64_t *out_off,
                       int *out_fd,
                       uint64_t *out_fd_offset);
extern bool
vkr_shm_pool_free_ext(void *ptr, uint64_t size);

struct oneios_dma_heap_alloc {
   uint64_t len;
   uint32_t fd;
   uint32_t fd_flags;
   uint64_t heap_flags;
};
#define ONEIOS_DMA_HEAP_IOCTL_ALLOC _IOWR('H', 0x0, struct oneios_dma_heap_alloc)

struct oneios_dma_buf_sync {
   uint64_t flags;
};
#define ONEIOS_DMA_BUF_IOCTL_SYNC _IOW('b', 0, struct oneios_dma_buf_sync)
#define ONEIOS_DMA_BUF_SYNC_READ  (1ULL << 0)
#define ONEIOS_DMA_BUF_SYNC_WRITE (2ULL << 0)
#define ONEIOS_DMA_BUF_SYNC_RW    (ONEIOS_DMA_BUF_SYNC_READ | ONEIOS_DMA_BUF_SYNC_WRITE)
#define ONEIOS_DMA_BUF_SYNC_START (0ULL << 2)
#define ONEIOS_DMA_BUF_SYNC_END   (1ULL << 2)

static inline void
oneios_dma_buf_sync(int fd, uint64_t flags)
{
   if (fd < 0)
      return;
   struct oneios_dma_buf_sync sync = { .flags = flags };
   (void)ioctl(fd, ONEIOS_DMA_BUF_IOCTL_SYNC, &sync);
}

struct oneios_guest_seg {
   uint64_t ram_off;
   uint32_t len;
   uint32_t pad;
};

static uint8_t *oneios_ram_ptr = NULL;
static uint64_t oneios_ram_sz = 0;
static once_flag oneios_ram_once = ONCE_FLAG_INIT;

static void
oneios_ram_init_once(void)
{
   const char *va_str = getenv("VENUS_RAM_HOST_VA");
   const char *sz_str = getenv("VENUS_RAM_SIZE");
   if (va_str && sz_str) {
      uint8_t *p = (uint8_t *)(uintptr_t)strtoull(va_str, NULL, 0);
      uint64_t sz = strtoull(sz_str, NULL, 0);
      if (p && sz) {
         oneios_ram_ptr = p;
         oneios_ram_sz = sz;
      }
   }
}

static inline uint8_t *
oneios_get_ram(uint64_t *out_sz)
{
   call_once(&oneios_ram_once, oneios_ram_init_once);
   if (out_sz)
      *out_sz = oneios_ram_sz;
   return oneios_ram_ptr;
}

static int
oneios_alloc_dma_heap(uint64_t size)
{
   static int heap_fd = -1;
   if (heap_fd < 0) {
      int fd = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
      if (fd < 0) {
         vkr_log("failed to open /dev/dma_heap/system (%s)", strerror(errno));
         return -1;
      }
      heap_fd = fd;
   }
   struct oneios_dma_heap_alloc req = {
      .len = size,
      .fd = 0,
      .fd_flags = O_RDWR | O_CLOEXEC,
      .heap_flags = 0,
   };
   if (ioctl(heap_fd, ONEIOS_DMA_HEAP_IOCTL_ALLOC, &req) < 0) {
      vkr_log("DMA_HEAP_IOCTL_ALLOC(%llu) failed (%s)", (unsigned long long)size, strerror(errno));
      return -1;
   }
   return (int)req.fd;
}

struct oneios_dma_bo {
   int base_fd;
   uint64_t size;
   struct vkr_device *dev;
   uint8_t *dma_ptr;
   uint8_t *shadow_ptr;
   uint64_t *page_hashes;
   struct oneios_guest_seg *entries;
   uint32_t entry_count;
   uint32_t ctx_id;
   uint32_t res_id;
   uint32_t property_flags;
   int refs;
   bool guest_alive;
   bool is_external;
   struct list_head link;
   bool in_list;
};

static inline uint64_t
oneios_hash_page4k(const uint8_t *p)
{
   const uint64_t *w = (const uint64_t *)p;
   uint64_t h = 0xcbf29ce484222325ULL;
   for (size_t i = 0; i < 4096 / sizeof(uint64_t); i += 4) {
      h ^= w[i];
      h *= 0x100000001b3ULL;
      h ^= w[i + 1] + w[i + 2];
      h = (h << 13) | (h >> 51);
      h ^= w[i + 3];
   }
   return h;
}

#define ONEIOS_MAX_DEVS 32
struct oneios_dev_gen {
   struct vkr_device *dev;
   uint64_t submit_gen;
   uint64_t synced_gen;
};
static struct oneios_dev_gen oneios_dev_gens[ONEIOS_MAX_DEVS];

static struct oneios_dev_gen *
oneios_dev_gen_get_locked(struct vkr_device *dev)
{
   struct oneios_dev_gen *empty = NULL;
   for (size_t i = 0; i < ONEIOS_MAX_DEVS; i++) {
      if (oneios_dev_gens[i].dev == dev)
         return &oneios_dev_gens[i];
      if (!empty && !oneios_dev_gens[i].dev)
         empty = &oneios_dev_gens[i];
   }
   if (empty) {
      empty->dev = dev;
      empty->submit_gen = 0;
      empty->synced_gen = 0;
   }
   return empty;
}

static mtx_t oneios_shadow_mutex;
static struct list_head oneios_shadow_list;
static once_flag oneios_shadow_once = ONCE_FLAG_INIT;

static void
oneios_shadow_once_init(void)
{
   mtx_init(&oneios_shadow_mutex, mtx_plain);
   list_inithead(&oneios_shadow_list);
}

static bool
oneios_validate_segs(uint64_t need_size,
                     const struct oneios_guest_seg *entries,
                     uint32_t entry_count,
                     uint64_t ram_sz)
{
   if (!entries || !entry_count || !ram_sz)
      return false;
   uint64_t total = 0;
   for (uint32_t i = 0; i < entry_count; i++) {
      uint64_t off = entries[i].ram_off;
      uint32_t len = entries[i].len;
      if (!len || ((off | (uint64_t)len) & 4095ULL) != 0)
         return false;
      if (off > ram_sz || (uint64_t)len > ram_sz - off)
         return false;
      total += (uint64_t)len;
   }
   return total >= need_size;
}

static void
oneios_copy_from_guest_segs(uint8_t *dst,
                            uint64_t *page_hashes,
                            const uint8_t *ram_base,
                            const struct oneios_guest_seg *entries,
                            uint32_t entry_count,
                            uint64_t size)
{
   uint32_t seg = 0;
   uint32_t seg_pos = 0;
   for (uint64_t off = 0; off < size; off += 4096) {
      while (seg < entry_count && seg_pos >= entries[seg].len) {
         seg_pos -= entries[seg].len;
         seg++;
      }
      if (seg >= entry_count)
         break;
      const uint8_t *src = ram_base + entries[seg].ram_off + seg_pos;
      seg_pos += 4096;
      memcpy(dst + off, src, 4096);
      if (page_hashes)
         page_hashes[off >> 12] = oneios_hash_page4k(src);
   }
}

static void
oneios_copy_to_guest_segs(const uint8_t *src,
                          uint64_t *page_hashes,
                          uint8_t *ram_base,
                          const struct oneios_guest_seg *entries,
                          uint32_t entry_count,
                          uint64_t size)
{
   uint32_t seg = 0;
   uint32_t seg_pos = 0;
   for (uint64_t off = 0; off < size; off += 4096) {
      while (seg < entry_count && seg_pos >= entries[seg].len) {
         seg_pos -= entries[seg].len;
         seg++;
      }
      if (seg >= entry_count)
         break;
      uint8_t *dst = ram_base + entries[seg].ram_off + seg_pos;
      seg_pos += 4096;
      memcpy(dst, src + off, 4096);
      if (page_hashes)
         page_hashes[off >> 12] = oneios_hash_page4k(src + off);
   }
}

static void
oneios_dma_bo_free_locked(struct oneios_dma_bo *bo)
{
   if (bo->in_list) {
      list_del(&bo->link);
      bo->in_list = false;
   }
   if (bo->dma_ptr && bo->dma_ptr != MAP_FAILED)
      munmap(bo->dma_ptr, bo->size);
   free(bo->page_hashes);
   free(bo->entries);
   if (bo->shadow_ptr)
      vkr_shm_pool_free_ext(bo->shadow_ptr, bo->size);
   if (bo->base_fd >= 0)
      close(bo->base_fd);
   free(bo);
}

static inline int
vkr_gbm_bo_get_fd(void *gbm_bo)
{
   struct oneios_dma_bo *bo = gbm_bo;
   if (!bo || bo->base_fd < 0)
      return -EBADF;
   int dup_fd = os_dupfd_cloexec(bo->base_fd);
   return dup_fd < 0 ? -errno : dup_fd;
}

static inline void
vkr_gbm_bo_destroy(void *gbm_bo)
{
   struct oneios_dma_bo *bo = gbm_bo;
   if (!bo)
      return;
   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   bo->dev = NULL;
   bo->refs--;
   if (bo->refs <= 0)
      oneios_dma_bo_free_locked(bo);
   mtx_unlock(&oneios_shadow_mutex);
}

static inline VkResult
vkr_gbm_get_fd_info_from_allocation_info(UNUSED struct vkr_physical_device *physical_dev,
                                         const VkMemoryAllocateInfo *alloc_info,
                                         void **out_gbm_bo,
                                         VkImportMemoryFdInfoKHR *out_fd_info)
{
   uint64_t size = align(alloc_info->allocationSize, (uint64_t)getpagesize());
   if (size < 4096)
      size = 4096;

   int base_fd = oneios_alloc_dma_heap(size);
   if (base_fd < 0)
      return VK_ERROR_OUT_OF_DEVICE_MEMORY;

   int import_fd = os_dupfd_cloexec(base_fd);
   if (import_fd < 0) {
      int err = errno;
      close(base_fd);
      return err == EMFILE ? VK_ERROR_TOO_MANY_OBJECTS : VK_ERROR_OUT_OF_HOST_MEMORY;
   }

   struct oneios_dma_bo *bo = calloc(1, sizeof(*bo));
   if (!bo) {
      close(import_fd);
      close(base_fd);
      return VK_ERROR_OUT_OF_HOST_MEMORY;
   }
   bo->base_fd = base_fd;
   bo->size = size;
   bo->refs = 1;

   *out_gbm_bo = bo;
   *out_fd_info = (VkImportMemoryFdInfoKHR){
      .sType = VK_STRUCTURE_TYPE_IMPORT_MEMORY_FD_INFO_KHR,
      .pNext = alloc_info->pNext,
      .fd = import_fd,
      .handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT,
   };
   return VK_SUCCESS;
}

bool
oneios_guest_bo_attach_mem(uint32_t ctx_id,
                           uint32_t res_id,
                           struct vkr_device_memory *mem,
                           uint64_t blob_size,
                           const void *entries_ptr,
                           uint32_t entry_count)
{
   if (!mem || !mem->gbm_bo || !(mem->property_flags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT))
      return false;
   struct oneios_dma_bo *bo = mem->gbm_bo;
   if (bo->base_fd < 0 || bo->size < blob_size)
      return false;

   uint64_t ram_sz = 0;
   uint8_t *ram_base = oneios_get_ram(&ram_sz);
   const struct oneios_guest_seg *entries = entries_ptr;
   if (!ram_base || !oneios_validate_segs(bo->size, entries, entry_count, ram_sz))
      return false;

   struct oneios_guest_seg *segs_copy = malloc((size_t)entry_count * sizeof(*segs_copy));
   if (!segs_copy)
      return false;
   memcpy(segs_copy, entries, (size_t)entry_count * sizeof(*segs_copy));

   uint8_t *dma_ptr = mmap(NULL, bo->size, PROT_READ | PROT_WRITE, MAP_SHARED, bo->base_fd, 0);
   if (dma_ptr == MAP_FAILED) {
      free(segs_copy);
      return false;
   }
   uint64_t *page_hashes = calloc(bo->size >> 12, sizeof(uint64_t));
   if (!page_hashes) {
      munmap(dma_ptr, bo->size);
      free(segs_copy);
      return false;
   }

   oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_START | ONEIOS_DMA_BUF_SYNC_READ);
   oneios_copy_to_guest_segs(dma_ptr, page_hashes, ram_base, segs_copy, entry_count, bo->size);
   oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_END | ONEIOS_DMA_BUF_SYNC_READ);

   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   if (bo->guest_alive) {
      mtx_unlock(&oneios_shadow_mutex);
      free(page_hashes);
      munmap(dma_ptr, bo->size);
      free(segs_copy);
      return false;
   }
   bo->dev = mem->device;
   bo->ctx_id = ctx_id;
   bo->res_id = res_id;
   bo->property_flags = mem->property_flags;
   bo->is_external = false;
   bo->dma_ptr = dma_ptr;
   bo->page_hashes = page_hashes;
   bo->entries = segs_copy;
   bo->entry_count = entry_count;
   bo->guest_alive = true;
   bo->refs++;
   if (!bo->in_list) {
      list_addtail(&bo->link, &oneios_shadow_list);
      bo->in_list = true;
   }
   mtx_unlock(&oneios_shadow_mutex);
   return true;
}

int
oneios_guest_bo_create_external(uint32_t ctx_id,
                                uint32_t res_id,
                                uint64_t blob_size,
                                const void *entries_ptr,
                                uint32_t entry_count)
{
   uint64_t size = align(blob_size, (uint64_t)getpagesize());
   if (size < 4096)
      size = 4096;

   uint64_t ram_sz = 0;
   const uint8_t *ram_base = oneios_get_ram(&ram_sz);
   const struct oneios_guest_seg *entries = entries_ptr;
   if (!ram_base || !oneios_validate_segs(size, entries, entry_count, ram_sz))
      return -1;

   struct oneios_guest_seg *segs_copy = malloc((size_t)entry_count * sizeof(*segs_copy));
   if (!segs_copy)
      return -1;
   memcpy(segs_copy, entries, (size_t)entry_count * sizeof(*segs_copy));

   int base_fd = oneios_alloc_dma_heap(size);
   if (base_fd < 0) {
      free(segs_copy);
      return -1;
   }
   int import_fd = os_dupfd_cloexec(base_fd);
   if (import_fd < 0) {
      close(base_fd);
      free(segs_copy);
      return -1;
   }
   uint8_t *dma_ptr = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, base_fd, 0);
   uint64_t *page_hashes = calloc(size >> 12, sizeof(uint64_t));
   if (dma_ptr == MAP_FAILED || !page_hashes) {
      if (dma_ptr != MAP_FAILED) munmap(dma_ptr, size);
      free(page_hashes);
      close(import_fd);
      close(base_fd);
      free(segs_copy);
      return -1;
   }

   oneios_dma_buf_sync(base_fd, ONEIOS_DMA_BUF_SYNC_START | ONEIOS_DMA_BUF_SYNC_WRITE);
   oneios_copy_from_guest_segs(dma_ptr, page_hashes, ram_base, segs_copy, entry_count, size);
   oneios_dma_buf_sync(base_fd, ONEIOS_DMA_BUF_SYNC_END | ONEIOS_DMA_BUF_SYNC_WRITE);

   struct oneios_dma_bo *bo = calloc(1, sizeof(*bo));
   if (!bo) {
      free(page_hashes);
      munmap(dma_ptr, size);
      close(import_fd);
      close(base_fd);
      free(segs_copy);
      return -1;
   }
   bo->base_fd = base_fd;
   bo->size = size;
   bo->dev = NULL;
   bo->dma_ptr = dma_ptr;
   bo->page_hashes = page_hashes;
   bo->entries = segs_copy;
   bo->entry_count = entry_count;
   bo->ctx_id = ctx_id;
   bo->res_id = res_id;
   bo->is_external = true;
   bo->refs = 1;
   bo->guest_alive = true;

   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   list_addtail(&bo->link, &oneios_shadow_list);
   bo->in_list = true;
   mtx_unlock(&oneios_shadow_mutex);

   static _Atomic uint32_t ext_logs = 0;
   if (atomic_fetch_add_explicit(&ext_logs, 1, memory_order_relaxed) < 16) {
      vkr_log("oneios: guest_external ctx=%u res=%u size=%llu segs=%u",
              ctx_id, res_id, (unsigned long long)size, entry_count);
   }
   return import_fd;
}

static inline void *
oneios_guest_bo_bind_device(uint32_t ctx_id,
                            uint32_t res_id,
                            struct vkr_device *dev,
                            uint32_t property_flags)
{
   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   list_for_each_entry (struct oneios_dma_bo, bo, &oneios_shadow_list, link) {
      if (bo->ctx_id == ctx_id && bo->res_id == res_id && bo->guest_alive) {
         bo->dev = dev;
         bo->property_flags = property_flags;
         bo->refs++;
         mtx_unlock(&oneios_shadow_mutex);
         return bo;
      }
   }
   mtx_unlock(&oneios_shadow_mutex);
   return NULL;
}

void
oneios_guest_bo_detach(uint32_t ctx_id, uint32_t res_id)
{
   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   list_for_each_entry_safe (struct oneios_dma_bo, bo, &oneios_shadow_list, link) {
      if (bo->ctx_id == ctx_id && bo->res_id == res_id && bo->guest_alive) {
         bo->guest_alive = false;
         free(bo->entries);
         bo->entries = NULL;
         bo->entry_count = 0;
         if (bo->in_list) {
            list_del(&bo->link);
            bo->in_list = false;
         }
         bo->refs--;
         if (bo->refs <= 0)
            oneios_dma_bo_free_locked(bo);
         break;
      }
   }
   mtx_unlock(&oneios_shadow_mutex);
}

void
oneios_guest_bo_detach_ctx(uint32_t ctx_id)
{
   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   list_for_each_entry_safe (struct oneios_dma_bo, bo, &oneios_shadow_list, link) {
      if (bo->ctx_id == ctx_id && bo->guest_alive) {
         bo->guest_alive = false;
         free(bo->entries);
         bo->entries = NULL;
         bo->entry_count = 0;
         if (bo->in_list) {
            list_del(&bo->link);
            bo->in_list = false;
         }
         bo->refs--;
         if (bo->refs <= 0)
            oneios_dma_bo_free_locked(bo);
      }
   }
   mtx_unlock(&oneios_shadow_mutex);
}

static bool
oneios_dma_bo_export_shadow(struct vkr_device *dev,
                            void *gbm_bo,
                            uint64_t blob_size,
                            struct virgl_context_blob *out_blob)
{
   struct oneios_dma_bo *bo = gbm_bo;
   if (!bo || bo->base_fd < 0 || bo->size < blob_size)
      return false;

   uint64_t shadow_off = 0;
   int pool_fd = -1;
   uint64_t pool_fd_off = 0;
   uint8_t *shadow_ptr = vkr_shm_pool_alloc_ext(bo->size, &shadow_off, &pool_fd, &pool_fd_off);
   if (!shadow_ptr) {
      vkr_log("oneios: shadow pool exhausted size=%llu", (unsigned long long)bo->size);
      return false;
   }

   int dup_pool_fd = fcntl(pool_fd, F_DUPFD_CLOEXEC, 0);
   if (dup_pool_fd < 0) {
      vkr_shm_pool_free_ext(shadow_ptr, bo->size);
      return false;
   }

   uint8_t *dma_ptr = mmap(NULL, bo->size, PROT_READ | PROT_WRITE, MAP_SHARED, bo->base_fd, 0);
   if (dma_ptr == MAP_FAILED) {
      close(dup_pool_fd);
      vkr_shm_pool_free_ext(shadow_ptr, bo->size);
      return false;
   }

   uint64_t *page_hashes = calloc(bo->size >> 12, sizeof(uint64_t));
   if (!page_hashes) {
      munmap(dma_ptr, bo->size);
      close(dup_pool_fd);
      vkr_shm_pool_free_ext(shadow_ptr, bo->size);
      return false;
   }

   memset(shadow_ptr, 0, bo->size);
   oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_START | ONEIOS_DMA_BUF_SYNC_WRITE);
   memset(dma_ptr, 0, bo->size);
   oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_END | ONEIOS_DMA_BUF_SYNC_WRITE);
   uint64_t zero_hash = oneios_hash_page4k(shadow_ptr);
   for (uint64_t i = 0; i < (bo->size >> 12); i++)
      page_hashes[i] = zero_hash;

   call_once(&oneios_shadow_once, oneios_shadow_once_init);
   mtx_lock(&oneios_shadow_mutex);
   bo->dev = dev;
   bo->dma_ptr = dma_ptr;
   bo->shadow_ptr = shadow_ptr;
   bo->page_hashes = page_hashes;
   bo->property_flags |= VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT;
   if (!bo->in_list) {
      list_addtail(&bo->link, &oneios_shadow_list);
      bo->in_list = true;
   }
   mtx_unlock(&oneios_shadow_mutex);

   static _Atomic uint32_t export_logs = 0;
   if (atomic_fetch_add_explicit(&export_logs, 1, memory_order_relaxed) < 16) {
      vkr_log("oneios: shadow_export dev=%p size=%llu off=0x%llx",
              (void *)dev, (unsigned long long)bo->size, (unsigned long long)shadow_off);
   }

   *out_blob = (struct virgl_context_blob){
      .type = VIRGL_RESOURCE_FD_SHM,
      .u.fd = dup_pool_fd,
      .map_info = VIRGL_RENDERER_MAP_CACHE_CACHED,
      .map_ptr = shadow_ptr,
      .fd_offset = pool_fd_off + shadow_off,
   };
   return true;
}

void
oneios_shadow_sync_to_gpu(struct vkr_device *dev)
{
   if (!dev)
      return;
   call_once(&oneios_shadow_once, oneios_shadow_once_init);

   uint64_t ram_sz = 0;
   const uint8_t *ram_base = oneios_get_ram(&ram_sz);
   uint64_t dirty_pages = 0;
   mtx_lock(&oneios_shadow_mutex);
   struct oneios_dev_gen *gen = oneios_dev_gen_get_locked(dev);
   if (gen)
      gen->submit_gen++;
   list_for_each_entry (struct oneios_dma_bo, bo, &oneios_shadow_list, link) {
      if (bo->dev != dev || !bo->dma_ptr || !bo->page_hashes)
         continue;
      if (!bo->is_external && !(bo->property_flags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT))
         continue;
      bool use_segs = bo->guest_alive && bo->entries && ram_base;
      if (!use_segs && !bo->shadow_ptr)
         continue;
      bool bo_dirty = false;
      uint32_t seg = 0;
      uint32_t seg_pos = 0;
      for (uint64_t off = 0; off < bo->size; off += 4096) {
         const uint8_t *s_page;
         if (use_segs) {
            while (seg < bo->entry_count && seg_pos >= bo->entries[seg].len) {
               seg_pos -= bo->entries[seg].len;
               seg++;
            }
            if (seg >= bo->entry_count)
               break;
            s_page = ram_base + bo->entries[seg].ram_off + seg_pos;
            seg_pos += 4096;
         } else {
            s_page = bo->shadow_ptr + off;
         }
         uint64_t h = oneios_hash_page4k(s_page);
         uint64_t pidx = off >> 12;
         if (h == bo->page_hashes[pidx])
            continue;
         if (!bo_dirty) {
            oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_START | ONEIOS_DMA_BUF_SYNC_WRITE);
            bo_dirty = true;
         }
         memcpy(bo->dma_ptr + off, s_page, 4096);
         bo->page_hashes[pidx] = h;
         dirty_pages++;
      }
      if (bo_dirty)
         oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_END | ONEIOS_DMA_BUF_SYNC_WRITE);
   }
   mtx_unlock(&oneios_shadow_mutex);

   if (dirty_pages) {
      static _Atomic uint32_t to_logs = 0;
      if (atomic_fetch_add_explicit(&to_logs, 1, memory_order_relaxed) < 12) {
         vkr_log("oneios: shadow_sync to_gpu dev=%p dirty_pages=%llu",
                 (void *)dev, (unsigned long long)dirty_pages);
      }
   }
}

void
oneios_shadow_sync_from_gpu(struct vkr_device *dev)
{
   if (!dev)
      return;
   call_once(&oneios_shadow_once, oneios_shadow_once_init);

   uint64_t ram_sz = 0;
   uint8_t *ram_base = oneios_get_ram(&ram_sz);
   uint64_t dirty_pages = 0;
   mtx_lock(&oneios_shadow_mutex);
   struct oneios_dev_gen *gen = oneios_dev_gen_get_locked(dev);
   if (gen) {
      if (gen->synced_gen == gen->submit_gen) {
         mtx_unlock(&oneios_shadow_mutex);
         return;
      }
      gen->synced_gen = gen->submit_gen;
   }
   list_for_each_entry (struct oneios_dma_bo, bo, &oneios_shadow_list, link) {
      if (bo->dev != dev || !bo->dma_ptr || !bo->page_hashes)
         continue;
      if (!bo->is_external && !(bo->property_flags & VK_MEMORY_PROPERTY_HOST_CACHED_BIT))
         continue;
      bool use_segs = bo->guest_alive && bo->entries && ram_base;
      if (!use_segs && !bo->shadow_ptr)
         continue;
      oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_START | ONEIOS_DMA_BUF_SYNC_READ);
      uint32_t seg = 0;
      uint32_t seg_pos = 0;
      for (uint64_t off = 0; off < bo->size; off += 4096) {
         uint8_t *s_page;
         if (use_segs) {
            while (seg < bo->entry_count && seg_pos >= bo->entries[seg].len) {
               seg_pos -= bo->entries[seg].len;
               seg++;
            }
            if (seg >= bo->entry_count)
               break;
            s_page = ram_base + bo->entries[seg].ram_off + seg_pos;
            seg_pos += 4096;
         } else {
            s_page = bo->shadow_ptr + off;
         }
         const uint8_t *d_page = bo->dma_ptr + off;
         uint64_t h = oneios_hash_page4k(d_page);
         uint64_t pidx = off >> 12;
         if (h == bo->page_hashes[pidx])
            continue;
         memcpy(s_page, d_page, 4096);
         bo->page_hashes[pidx] = h;
         dirty_pages++;
      }
      oneios_dma_buf_sync(bo->base_fd, ONEIOS_DMA_BUF_SYNC_END | ONEIOS_DMA_BUF_SYNC_READ);
   }
   mtx_unlock(&oneios_shadow_mutex);

   if (dirty_pages) {
      static _Atomic uint32_t from_logs = 0;
      if (atomic_fetch_add_explicit(&from_logs, 1, memory_order_relaxed) < 12) {
         vkr_log("oneios: shadow_sync from_gpu dev=%p dirty_pages=%llu",
                 (void *)dev, (unsigned long long)dirty_pages);
      }
   }
}

#else

static inline int
vkr_gbm_bo_get_fd(ASSERTED void *gbm_bo)
{
   vkr_log("minigbm_allocation is not enabled");
   assert(!gbm_bo);
   return -1;
}

static inline void
vkr_gbm_bo_destroy(ASSERTED void *gbm_bo)
{
   vkr_log("minigbm_allocation is not enabled");
   assert(!gbm_bo);
}

static inline VkResult
vkr_gbm_get_fd_info_from_allocation_info(UNUSED struct vkr_physical_device *physical_dev,
                                         UNUSED const VkMemoryAllocateInfo *alloc_info,
                                         UNUSED void **out_gbm_bo,
                                         UNUSED VkImportMemoryFdInfoKHR *out_fd_info)
{
   vkr_log("minigbm_allocation is not enabled");
   return VK_ERROR_OUT_OF_DEVICE_MEMORY;
}

#endif /* ENABLE_GBM_ALLOCATION */"""
    assert old in txt, "vkr_device_memory.c #else block not found"
    txt = txt.replace(old, new, 1)

    old_export = """   if (mem->mtl_shm && mem->mtl_shm->shm_fd >= 0) {
      mem->exported = true;
      *out_blob = (struct virgl_context_blob){
         .type = VIRGL_RESOURCE_FD_SHM,
         .u.fd = os_dupfd_cloexec(mem->mtl_shm->shm_fd),
         .map_info = map_info,
      };
      return out_blob->u.fd >= 0;
   }"""
    new_export = """   if (mem->mtl_shm && mem->mtl_shm->shm_fd >= 0) {
      mem->exported = true;
      *out_blob = (struct virgl_context_blob){
         .type = VIRGL_RESOURCE_FD_SHM,
         .u.fd = os_dupfd_cloexec(mem->mtl_shm->shm_fd),
         .map_info = map_info,
      };
      return out_blob->u.fd >= 0;
   }

#ifdef __ANDROID__
   if ((blob_flags & VIRGL_RENDERER_BLOB_FLAG_USE_MAPPABLE) && mem->gbm_bo) {
      if (!oneios_dma_bo_export_shadow(mem->device, mem->gbm_bo, blob_size, out_blob))
         return false;
      mem->exported = true;
      return true;
   }
#endif"""
    assert old_export in txt, "vkr_device_memory.c export hook not found"
    txt = txt.replace(old_export, new_export, 1)

    old_bind = """   mem->udmabuf_fd = udmabuf_fd;
   mem->gbm_bo = gbm_bo;"""
    new_bind = """   mem->udmabuf_fd = udmabuf_fd;
   mem->gbm_bo = gbm_bo;
#ifdef __ANDROID__
   if (res_info && !mem->gbm_bo)
      mem->gbm_bo = oneios_guest_bo_bind_device(ctx->ctx_id, res_info->resourceId, dev, property_flags);
#endif"""
    assert old_bind in txt, "vkr_device_memory.c mem->gbm_bo bind hook not found"
    txt = txt.replace(old_bind, new_bind, 1)

    p.write_text(txt)
    print("Patched vkr_device_memory.c for Android dma_heap + guest-RAM shadow sync")
PYEOF

python3 - "$V/src/venus/vkr_renderer.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "vkr_renderer_create_guest_resource" not in txt:
    old_destroy_ctx = """void
vkr_renderer_destroy_context(uint32_t ctx_id)
{
   TRACE_FUNC();

   struct vkr_context *ctx = vkr_renderer_lookup_context(ctx_id);
   if (!ctx)
      return;

   list_del(&ctx->head);
   vkr_context_destroy(ctx);
}"""
    new_destroy_ctx = """extern void
oneios_guest_bo_detach(uint32_t ctx_id, uint32_t res_id);
extern void
oneios_guest_bo_detach_ctx(uint32_t ctx_id);
extern bool
vkr_context_create_guest_resource(struct vkr_context *ctx,
                                  uint32_t res_id,
                                  uint64_t blob_id,
                                  uint64_t blob_size,
                                  uint32_t blob_flags,
                                  const void *entries,
                                  uint32_t entry_count);

void
vkr_renderer_destroy_context(uint32_t ctx_id)
{
   TRACE_FUNC();

   struct vkr_context *ctx = vkr_renderer_lookup_context(ctx_id);
   if (!ctx)
      return;

   list_del(&ctx->head);
   vkr_context_destroy(ctx);
   oneios_guest_bo_detach_ctx(ctx_id);
}"""
    assert old_destroy_ctx in txt, "vkr_renderer.c destroy_context anchor not found"
    txt = txt.replace(old_destroy_ctx, new_destroy_ctx, 1)

    old_destroy_res = """void
vkr_renderer_destroy_resource(uint32_t ctx_id, uint32_t res_id)
{
   TRACE_FUNC();

   struct vkr_context *ctx = vkr_renderer_lookup_context(ctx_id);
   if (ctx)
      vkr_context_destroy_resource(ctx, res_id);
}"""
    new_destroy_res = """bool
vkr_renderer_create_guest_resource(uint32_t ctx_id,
                                   uint32_t res_id,
                                   uint64_t blob_id,
                                   uint64_t blob_size,
                                   uint32_t blob_flags,
                                   const void *entries,
                                   uint32_t entry_count)
{
   TRACE_FUNC();
   if (!res_id || !blob_size)
      return false;

   struct vkr_context *ctx = vkr_renderer_lookup_context(ctx_id);
   if (!ctx)
      return false;

   return vkr_context_create_guest_resource(ctx, res_id, blob_id, blob_size, blob_flags,
                                            entries, entry_count);
}

void
vkr_renderer_destroy_resource(uint32_t ctx_id, uint32_t res_id)
{
   TRACE_FUNC();

   oneios_guest_bo_detach(ctx_id, res_id);
   struct vkr_context *ctx = vkr_renderer_lookup_context(ctx_id);
   if (ctx)
      vkr_context_destroy_resource(ctx, res_id);
}"""
    assert old_destroy_res in txt, "vkr_renderer.c destroy_resource anchor not found"
    txt = txt.replace(old_destroy_res, new_destroy_res, 1)

    p.write_text(txt)
    print("Patched vkr_renderer.c for guest-RAM resource lifecycle")
PYEOF

python3 - "$V/src/venus/vkr_queue.h" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "oneios_last_synced" not in txt:
    old_sem = """struct vkr_semaphore {
   struct vkr_object base;
};"""
    new_sem = """struct vkr_semaphore {
   struct vkr_object base;
   uint64_t oneios_last_synced;
};"""
    assert old_sem in txt, "vkr_queue.h vkr_semaphore anchor not found"
    p.write_text(txt.replace(old_sem, new_sem, 1))
    print("Patched vkr_queue.h for per-semaphore shadow_sync tracking")
PYEOF

python3 - "$V/src/venus/vkr_queue.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "oneios: vkr_queue debug" not in txt:
    replacements = [
        (
            """static inline void
vkr_queue_sync_retire(struct vkr_queue *queue, struct vkr_queue_sync *sync)
{
   TRACE_FUNC();
   queue->context->retire_fence(queue->context->ctx_id, sync->ring_idx, sync->fence_id);
   vkr_device_free_queue_sync(queue->device, sync);
}""",
            """extern void
oneios_shadow_sync_to_gpu(struct vkr_device *dev);
extern void
oneios_shadow_sync_from_gpu(struct vkr_device *dev);

static inline void
vkr_queue_sync_retire(struct vkr_queue *queue, struct vkr_queue_sync *sync)
{
   TRACE_FUNC();
   oneios_shadow_sync_from_gpu(queue->device);
   queue->context->retire_fence(queue->context->ctx_id, sync->ring_idx, sync->fence_id);
   vkr_device_free_queue_sync(queue->device, sync);
}""",
        ),
        (
            """static void
vkr_dispatch_vkQueueSubmit(UNUSED struct vn_dispatch_context *dispatch,
                           struct vn_command_vkQueueSubmit *args)
{
   TRACE_FUNC();
   struct vkr_queue *queue = vkr_queue_from_handle(args->queue);
   struct vn_device_proc_table *vk = &queue->device->proc_table;

   vn_replace_vkQueueSubmit_args_handle(args);

   mtx_lock(&queue->vk_mutex);
   args->ret =
      vk->QueueSubmit(args->queue, args->submitCount, args->pSubmits, args->fence);
   mtx_unlock(&queue->vk_mutex);
}""",
            """/* oneios: vkr_queue debug */
static void
vkr_dispatch_vkQueueSubmit(struct vn_dispatch_context *dispatch,
                           struct vn_command_vkQueueSubmit *args)
{
   TRACE_FUNC();
   struct vkr_context *ctx = dispatch->data;
   struct vkr_queue *queue = vkr_queue_from_handle(args->queue);
   struct vn_device_proc_table *vk = &queue->device->proc_table;

   vn_replace_vkQueueSubmit_args_handle(args);

   oneios_shadow_sync_to_gpu(queue->device);
   mtx_lock(&queue->vk_mutex);
   args->ret =
      vk->QueueSubmit(args->queue, args->submitCount, args->pSubmits, args->fence);
   mtx_unlock(&queue->vk_mutex);

   static _Atomic uint32_t qs_ok = 0;
   bool log_ok = (args->ret == VK_SUCCESS) &&
                 (atomic_fetch_add_explicit(&qs_ok, 1, memory_order_relaxed) < 24);
   if (args->ret != VK_SUCCESS) {
      vkr_log("ctx=%u vkQueueSubmit FAILED ret=%d count=%u fence=%d",
              (unsigned)ctx->ctx_id, args->ret, args->submitCount,
              args->fence != VK_NULL_HANDLE ? 1 : 0);
   }
   if (args->ret != VK_SUCCESS || log_ok) {
      const VkSubmitInfo *s = (args->submitCount > 0 && args->pSubmits) ? &args->pSubmits[0] : NULL;
      const VkTimelineSemaphoreSubmitInfo *ts = s
         ? vkr_find_struct(s->pNext, VK_STRUCTURE_TYPE_TIMELINE_SEMAPHORE_SUBMIT_INFO)
         : NULL;
      vkr_log("ctx=%u vkQueueSubmit ret=%d count=%u fence=%d waitSem=%u cmdBuf=%u sigSem=%u tsWait=%u(%llu) tsSig=%u(%llu)",
              (unsigned)ctx->ctx_id, args->ret, args->submitCount,
              args->fence != VK_NULL_HANDLE ? 1 : 0,
              s ? s->waitSemaphoreCount : 0,
              s ? s->commandBufferCount : 0,
              s ? s->signalSemaphoreCount : 0,
              ts ? ts->waitSemaphoreValueCount : 0,
              (unsigned long long)((ts && ts->waitSemaphoreValueCount > 0 && ts->pWaitSemaphoreValues) ? ts->pWaitSemaphoreValues[0] : 0),
              ts ? ts->signalSemaphoreValueCount : 0,
              (unsigned long long)((ts && ts->signalSemaphoreValueCount > 0 && ts->pSignalSemaphoreValues) ? ts->pSignalSemaphoreValues[0] : 0));
   }
}""",
        ),
        (
            """static void
vkr_dispatch_vkQueueSubmit2(UNUSED struct vn_dispatch_context *dispatch,
                            struct vn_command_vkQueueSubmit2 *args)
{
   TRACE_FUNC();
   struct vkr_queue *queue = vkr_queue_from_handle(args->queue);
   struct vn_device_proc_table *vk = &queue->device->proc_table;

   vn_replace_vkQueueSubmit2_args_handle(args);

   mtx_lock(&queue->vk_mutex);
   args->ret =
      vk->QueueSubmit2(args->queue, args->submitCount, args->pSubmits, args->fence);
   mtx_unlock(&queue->vk_mutex);
}""",
            """static void
vkr_dispatch_vkQueueSubmit2(struct vn_dispatch_context *dispatch,
                            struct vn_command_vkQueueSubmit2 *args)
{
   TRACE_FUNC();
   struct vkr_context *ctx = dispatch->data;
   struct vkr_queue *queue = vkr_queue_from_handle(args->queue);
   struct vn_device_proc_table *vk = &queue->device->proc_table;

   vn_replace_vkQueueSubmit2_args_handle(args);

   oneios_shadow_sync_to_gpu(queue->device);
   mtx_lock(&queue->vk_mutex);
   args->ret =
      vk->QueueSubmit2(args->queue, args->submitCount, args->pSubmits, args->fence);
   mtx_unlock(&queue->vk_mutex);

   static _Atomic uint32_t qs2_logs = 0;
   if (args->ret != VK_SUCCESS ||
       atomic_fetch_add_explicit(&qs2_logs, 1, memory_order_relaxed) < 16) {
      const VkSubmitInfo2 *s = (args->submitCount > 0 && args->pSubmits) ? &args->pSubmits[0] : NULL;
      vkr_log("ctx=%u vkQueueSubmit2 ret=%d count=%u fence=%d waitInfo=%u(%llu) cmdInfo=%u sigInfo=%u(%llu)",
              (unsigned)ctx->ctx_id, args->ret, args->submitCount,
              args->fence != VK_NULL_HANDLE ? 1 : 0,
              s ? s->waitSemaphoreInfoCount : 0,
              (unsigned long long)((s && s->waitSemaphoreInfoCount > 0 && s->pWaitSemaphoreInfos) ? s->pWaitSemaphoreInfos[0].value : 0),
              s ? s->commandBufferInfoCount : 0,
              s ? s->signalSemaphoreInfoCount : 0,
              (unsigned long long)((s && s->signalSemaphoreInfoCount > 0 && s->pSignalSemaphoreInfos) ? s->pSignalSemaphoreInfos[0].value : 0));
   }
}""",
        ),
        (
            """static void
vkr_dispatch_vkGetFenceStatus(UNUSED struct vn_dispatch_context *dispatch,
                              struct vn_command_vkGetFenceStatus *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetFenceStatus_args_handle(args);
   args->ret = vk->GetFenceStatus(args->device, args->fence);
}

static void
vkr_dispatch_vkWaitForFences(UNUSED struct vn_dispatch_context *dispatch,
                             struct vn_command_vkWaitForFences *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkWaitForFences_args_handle(args);
   args->ret = vk->WaitForFences(args->device, args->fenceCount, args->pFences,
                                 args->waitAll, args->timeout);
}""",
            """static void
vkr_dispatch_vkGetFenceStatus(UNUSED struct vn_dispatch_context *dispatch,
                              struct vn_command_vkGetFenceStatus *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetFenceStatus_args_handle(args);
   args->ret = vk->GetFenceStatus(args->device, args->fence);
   if (args->ret == VK_SUCCESS)
      oneios_shadow_sync_from_gpu(dev);
}

static void
vkr_dispatch_vkWaitForFences(struct vn_dispatch_context *dispatch,
                             struct vn_command_vkWaitForFences *args)
{
   struct vkr_context *ctx = dispatch->data;
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkWaitForFences_args_handle(args);
   args->ret = vk->WaitForFences(args->device, args->fenceCount, args->pFences,
                                 args->waitAll, args->timeout);
   if (args->ret == VK_SUCCESS)
      oneios_shadow_sync_from_gpu(dev);

   if (args->ret != VK_SUCCESS) {
      static _Atomic uint32_t wf_err = 0;
      uint32_t n = atomic_fetch_add_explicit(&wf_err, 1, memory_order_relaxed);
      if (n < 24 || (n % 25) == 0) {
         vkr_log("ctx=%u vkWaitForFences ret=%d count=%u waitAll=%u timeout=%llu",
                 (unsigned)ctx->ctx_id, args->ret, args->fenceCount,
                 (unsigned)args->waitAll, (unsigned long long)args->timeout);
      }
   }
}""",
        ),
        (
            """static void
vkr_dispatch_vkGetSemaphoreCounterValue(UNUSED struct vn_dispatch_context *dispatch,
                                        struct vn_command_vkGetSemaphoreCounterValue *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetSemaphoreCounterValue_args_handle(args);
   args->ret = vk->GetSemaphoreCounterValue(args->device, args->semaphore, args->pValue);
}

static void
vkr_dispatch_vkWaitSemaphores(UNUSED struct vn_dispatch_context *dispatch,
                              struct vn_command_vkWaitSemaphores *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkWaitSemaphores_args_handle(args);
   args->ret = vk->WaitSemaphores(args->device, args->pWaitInfo, args->timeout);
}

static void
vkr_dispatch_vkSignalSemaphore(UNUSED struct vn_dispatch_context *dispatch,
                               struct vn_command_vkSignalSemaphore *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkSignalSemaphore_args_handle(args);
   args->ret = vk->SignalSemaphore(args->device, args->pSignalInfo);
}""",
            """static void
vkr_dispatch_vkGetSemaphoreCounterValue(struct vn_dispatch_context *dispatch,
                                        struct vn_command_vkGetSemaphoreCounterValue *args)
{
   struct vkr_context *ctx = dispatch->data;
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vkr_semaphore *sem = vkr_semaphore_from_handle(args->semaphore);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetSemaphoreCounterValue_args_handle(args);
   args->ret = vk->GetSemaphoreCounterValue(args->device, args->semaphore, args->pValue);
   if (args->ret == VK_SUCCESS && args->pValue && *args->pValue > sem->oneios_last_synced) {
      sem->oneios_last_synced = *args->pValue;
      oneios_shadow_sync_from_gpu(dev);
   }

   static _Atomic uint32_t gsc_logs = 0;
   if (args->ret != VK_SUCCESS ||
       atomic_fetch_add_explicit(&gsc_logs, 1, memory_order_relaxed) < 12) {
      vkr_log("ctx=%u vkGetSemaphoreCounterValue ret=%d val=%llu",
              (unsigned)ctx->ctx_id, args->ret,
              (unsigned long long)(args->pValue ? *args->pValue : 0));
   }
}

static void
vkr_dispatch_vkWaitSemaphores(struct vn_dispatch_context *dispatch,
                              struct vn_command_vkWaitSemaphores *args)
{
   struct vkr_context *ctx = dispatch->data;
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkWaitSemaphores_args_handle(args);
   args->ret = vk->WaitSemaphores(args->device, args->pWaitInfo, args->timeout);
   if (args->ret == VK_SUCCESS)
      oneios_shadow_sync_from_gpu(dev);

   static _Atomic uint32_t ws_err = 0;
   static _Atomic uint32_t ws_ok = 0;
   bool should_log = false;
   if (args->ret != VK_SUCCESS) {
      uint32_t n = atomic_fetch_add_explicit(&ws_err, 1, memory_order_relaxed);
      should_log = (n < 40 || (n % 25) == 0);
   } else {
      should_log = (atomic_fetch_add_explicit(&ws_ok, 1, memory_order_relaxed) < 12);
   }
   if (should_log) {
      const VkSemaphoreWaitInfo *w = args->pWaitInfo;
      uint32_t count = w ? w->semaphoreCount : 0;
      VkSemaphoreWaitFlags flags = w ? w->flags : 0;
      uint64_t want0 = (w && count > 0 && w->pValues) ? w->pValues[0] : 0;
      uint64_t cur0 = 0;
      VkResult cur_ret = VK_SUCCESS;
      if (w && count > 0 && w->pSemaphores && vk->GetSemaphoreCounterValue) {
         cur_ret = vk->GetSemaphoreCounterValue(args->device, w->pSemaphores[0], &cur0);
      }
      vkr_log("ctx=%u vkWaitSemaphores ret=%d count=%u flags=0x%x timeout=%llu want0=%llu cur0=%llu cur_ret=%d",
              (unsigned)ctx->ctx_id, args->ret, count, (unsigned)flags,
              (unsigned long long)args->timeout, (unsigned long long)want0,
              (unsigned long long)cur0, cur_ret);
   }
}

static void
vkr_dispatch_vkSignalSemaphore(struct vn_dispatch_context *dispatch,
                               struct vn_command_vkSignalSemaphore *args)
{
   struct vkr_context *ctx = dispatch->data;
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkSignalSemaphore_args_handle(args);
   args->ret = vk->SignalSemaphore(args->device, args->pSignalInfo);

   static _Atomic uint32_t ss_logs = 0;
   if (args->ret != VK_SUCCESS ||
       atomic_fetch_add_explicit(&ss_logs, 1, memory_order_relaxed) < 12) {
      vkr_log("ctx=%u vkSignalSemaphore ret=%d val=%llu",
              (unsigned)ctx->ctx_id, args->ret,
              (unsigned long long)(args->pSignalInfo ? args->pSignalInfo->value : 0));
   }
}""",
        ),
    ]
    for old, new in replacements:
        assert old in txt, f"vkr_queue.c target block not found: {old.splitlines()[1]}"
        txt = txt.replace(old, new, 1)
    p.write_text(txt)
    print("Patched vkr_queue.c for queue/semaphore diagnostics")
PYEOF

python3 - "$V/src/venus/vkr_image.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "oneios: vkr_image mem req zero/fallback" not in txt:
    old1 = """static void
vkr_dispatch_vkGetImageMemoryRequirements2(
   UNUSED struct vn_dispatch_context *dispatch,
   struct vn_command_vkGetImageMemoryRequirements2 *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetImageMemoryRequirements2_args_handle(args);
   vk->GetImageMemoryRequirements2(args->device, args->pInfo, args->pMemoryRequirements);
}"""
    new1 = """/* oneios: vkr_image mem req zero/fallback */
static inline void
vkr_zero_mem_req2(VkMemoryRequirements2 *req)
{
   if (!req)
      return;
   memset(&req->memoryRequirements, 0, sizeof(req->memoryRequirements));
   for (VkBaseOutStructure *next = (VkBaseOutStructure *)req->pNext; next; next = next->pNext) {
      if (next->sType == VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS) {
         VkMemoryDedicatedRequirements *ded = (VkMemoryDedicatedRequirements *)next;
         ded->prefersDedicatedAllocation = VK_FALSE;
         ded->requiresDedicatedAllocation = VK_FALSE;
      }
   }
}

static void
vkr_dispatch_vkGetImageMemoryRequirements2(
   UNUSED struct vn_dispatch_context *dispatch,
   struct vn_command_vkGetImageMemoryRequirements2 *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetImageMemoryRequirements2_args_handle(args);
   vkr_zero_mem_req2(args->pMemoryRequirements);
   vk->GetImageMemoryRequirements2(args->device, args->pInfo, args->pMemoryRequirements);
}"""

    old2 = """static void
vkr_dispatch_vkGetDeviceImageMemoryRequirements(
   UNUSED struct vn_dispatch_context *ctx,
   struct vn_command_vkGetDeviceImageMemoryRequirements *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetDeviceImageMemoryRequirements_args_handle(args);
   vk->GetDeviceImageMemoryRequirements(args->device, args->pInfo,
                                        args->pMemoryRequirements);
}"""
    new2 = """static void
vkr_dispatch_vkGetDeviceImageMemoryRequirements(
   UNUSED struct vn_dispatch_context *ctx,
   struct vn_command_vkGetDeviceImageMemoryRequirements *args)
{
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetDeviceImageMemoryRequirements_args_handle(args);
   vkr_zero_mem_req2(args->pMemoryRequirements);
   vk->GetDeviceImageMemoryRequirements(args->device, args->pInfo,
                                        args->pMemoryRequirements);

   const VkMemoryRequirements *mr = args->pMemoryRequirements ? &args->pMemoryRequirements->memoryRequirements : NULL;
   const VkMemoryDedicatedRequirements *ded = args->pMemoryRequirements
      ? vkr_find_struct(args->pMemoryRequirements->pNext, VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS)
      : NULL;
   bool suspect = !mr || mr->size == 0 || mr->memoryTypeBits == 0 || (ded && ded->requiresDedicatedAllocation != VK_FALSE);
   if (suspect) {
      static _Atomic uint32_t dimr_logs = 0;
      bool log_it = atomic_fetch_add_explicit(&dimr_logs, 1, memory_order_relaxed) < 16;
      const VkImageCreateInfo *ci = args->pInfo ? args->pInfo->pCreateInfo : NULL;
      if (log_it) {
         vkr_log("vkr_image: GetDeviceImageMemReq fmt=%d flags=0x%x usage=0x%x tiling=%d -> size=%llu align=%llu bits=0x%x reqDed=%u prefDed=%u",
                 ci ? (int)ci->format : -1,
                 ci ? (unsigned)ci->flags : 0,
                 ci ? (unsigned)ci->usage : 0,
                 ci ? (int)ci->tiling : -1,
                 mr ? (unsigned long long)mr->size : 0ULL,
                 mr ? (unsigned long long)mr->alignment : 0ULL,
                 mr ? (unsigned)mr->memoryTypeBits : 0U,
                 ded ? (unsigned)ded->requiresDedicatedAllocation : 0U,
                 ded ? (unsigned)ded->prefersDedicatedAllocation : 0U);
      }
      if (ci && vk->CreateImage && vk->GetImageMemoryRequirements2 && vk->DestroyImage && args->pMemoryRequirements) {
         VkImage tmp_img = VK_NULL_HANDLE;
         if (vk->CreateImage(args->device, ci, NULL, &tmp_img) == VK_SUCCESS && tmp_img != VK_NULL_HANDLE) {
            VkImageMemoryRequirementsInfo2 info2 = {
               .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_REQUIREMENTS_INFO_2,
               .image = tmp_img,
            };
            vkr_zero_mem_req2(args->pMemoryRequirements);
            vk->GetImageMemoryRequirements2(args->device, &info2, args->pMemoryRequirements);
            vk->DestroyImage(args->device, tmp_img, NULL);
            if (log_it) {
               vkr_log("vkr_image: fallback GetImageMemReq2 -> size=%llu align=%llu bits=0x%x reqDed=%u prefDed=%u",
                       (unsigned long long)args->pMemoryRequirements->memoryRequirements.size,
                       (unsigned long long)args->pMemoryRequirements->memoryRequirements.alignment,
                       (unsigned)args->pMemoryRequirements->memoryRequirements.memoryTypeBits,
                       ded ? (unsigned)ded->requiresDedicatedAllocation : 0U,
                       ded ? (unsigned)ded->prefersDedicatedAllocation : 0U);
            }
         }
      }
   }
}"""

    assert old1 in txt, "vkr_image.c GetImageMemoryRequirements2 block not found"
    assert old2 in txt, "vkr_image.c GetDeviceImageMemoryRequirements block not found"
    txt = txt.replace(old1, new1, 1).replace(old2, new2, 1)
    p.write_text(txt)
    print("Patched vkr_image.c for mem req zeroing + fallback diagnostics")
PYEOF

SRCS=(  "$OUT/os_misc_android.c"
  "$V"/src/venus/vkr_*.c
  "$V/src/virgl_context.c"
  "$V/src/virgl_resource.c"
  "$V/src/virgl_util.c"
  "$V/src/gallium/auxiliary/util/u_hash_table.c"
  "$V/src/mesa/util/hash_table.c"
  "$V/src/mesa/util/ralloc.c"
  "$V/src/mesa/util/os_file.c"
  "$V/src/mesa/util/anon_file.c"
  "$V/src/mesa/util/u_debug.c"
  "$V/src/mesa/util/u_math.c"
  "$V/src/mesa/util/u_cpu_detect.c"
)

for f in "${SRCS[@]}"; do
  [ -f "$f" ] || continue
  o="$OUT/obj/$(basename "$f" .c).o"
  echo "CC $f"
  "$CC" "${CFLAGS[@]}" -c "$f" -o "$o"
done

"$AR" rcs stage-v27/lib/libvirglrenderer_venus.a "$OUT"/obj/*.o
ls -lh stage-v27/lib/libvirglrenderer_venus.a
"$TC/llvm-nm" --defined-only stage-v27/lib/libvirglrenderer_venus.a | grep -E "vkr_renderer|vkr_context_create|vkr_ring" | head -n 25
