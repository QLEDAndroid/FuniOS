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
#include <unistd.h>

struct oneios_dma_heap_alloc {
   uint64_t len;
   uint32_t fd;
   uint32_t fd_flags;
   uint64_t heap_flags;
};
#define ONEIOS_DMA_HEAP_IOCTL_ALLOC _IOWR('H', 0x0, struct oneios_dma_heap_alloc)

static inline int
vkr_gbm_bo_get_fd(void *gbm_bo)
{
   int base_fd = (int)(intptr_t)gbm_bo - 1;
   if (base_fd < 0)
      return -EBADF;
   int dup_fd = os_dupfd_cloexec(base_fd);
   return dup_fd < 0 ? -errno : dup_fd;
}

static inline void
vkr_gbm_bo_destroy(void *gbm_bo)
{
   int base_fd = (int)(intptr_t)gbm_bo - 1;
   if (base_fd >= 0)
      close(base_fd);
}

static inline VkResult
vkr_gbm_get_fd_info_from_allocation_info(UNUSED struct vkr_physical_device *physical_dev,
                                         const VkMemoryAllocateInfo *alloc_info,
                                         void **out_gbm_bo,
                                         VkImportMemoryFdInfoKHR *out_fd_info)
{
   static int heap_fd = -1;
   if (heap_fd < 0) {
      int fd = open("/dev/dma_heap/system", O_RDONLY | O_CLOEXEC);
      if (fd < 0) {
         vkr_log("failed to open /dev/dma_heap/system (%s)", strerror(errno));
         return VK_ERROR_OUT_OF_DEVICE_MEMORY;
      }
      heap_fd = fd;
   }

   uint64_t size = align(alloc_info->allocationSize, (uint64_t)getpagesize());
   if (size < 4096)
      size = 4096;

   struct oneios_dma_heap_alloc req = {
      .len = size,
      .fd = 0,
      .fd_flags = O_RDWR | O_CLOEXEC,
      .heap_flags = 0,
   };
   if (ioctl(heap_fd, ONEIOS_DMA_HEAP_IOCTL_ALLOC, &req) < 0) {
      vkr_log("DMA_HEAP_IOCTL_ALLOC(%llu) failed (%s)", (unsigned long long)size, strerror(errno));
      return VK_ERROR_OUT_OF_DEVICE_MEMORY;
   }

   int base_fd = (int)req.fd;
   int import_fd = os_dupfd_cloexec(base_fd);
   if (import_fd < 0) {
      int err = errno;
      close(base_fd);
      return err == EMFILE ? VK_ERROR_TOO_MANY_OBJECTS : VK_ERROR_OUT_OF_HOST_MEMORY;
   }

   *out_gbm_bo = (void *)(intptr_t)(base_fd + 1);
   *out_fd_info = (VkImportMemoryFdInfoKHR){
      .sType = VK_STRUCTURE_TYPE_IMPORT_MEMORY_FD_INFO_KHR,
      .pNext = alloc_info->pNext,
      .fd = import_fd,
      .handleType = VK_EXTERNAL_MEMORY_HANDLE_TYPE_DMA_BUF_BIT_EXT,
   };
   return VK_SUCCESS;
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
    p.write_text(txt.replace(old, new, 1))
    print("Patched vkr_device_memory.c for Android dma_heap")
PYEOF

python3 - "$V/src/venus/vkr_queue.c" <<'PYEOF'
import sys
from pathlib import Path

p = Path(sys.argv[1])
txt = p.read_text()
if "oneios: vkr_queue debug" not in txt:
    replacements = [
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
vkr_dispatch_vkWaitForFences(struct vn_dispatch_context *dispatch,
                             struct vn_command_vkWaitForFences *args)
{
   struct vkr_context *ctx = dispatch->data;
   struct vkr_device *dev = vkr_device_from_handle(args->device);
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkWaitForFences_args_handle(args);
   args->ret = vk->WaitForFences(args->device, args->fenceCount, args->pFences,
                                 args->waitAll, args->timeout);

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
   struct vn_device_proc_table *vk = &dev->proc_table;

   vn_replace_vkGetSemaphoreCounterValue_args_handle(args);
   args->ret = vk->GetSemaphoreCounterValue(args->device, args->semaphore, args->pValue);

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
