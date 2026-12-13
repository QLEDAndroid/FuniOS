/*
 * SPDX-License-Identifier: MIT
 * Mesa Venus (virtio Vulkan ICD) renderer backend for Darwin/iOS over XNU's
 * IOAcceleratorES virtio-gpu 3D tunnel (DroidVMVirtgpuABI.h, CAPSET_VENUS = 4).
 */

#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>

#include "util/macros.h"
#include "vn_common.h"
#include "vn_instance.h"
#include "vn_renderer.h"
#include "vn_renderer_internal.h"

#define DARWIN_TUNNEL_MAGIC 0x4e544e4cu /* 'NTNL' */
#define DARWIN_VIRTGPU_METHOD 0x7200u
#define DARWIN_VIRTGPU_OPEN_TYPE 0x4149u
#define DARWIN_CAPSET_VENUS 4u
#define DARWIN_MAX_RINGS 64u

enum {
   DW_GETPARAM = 0,
   DW_GET_CAPS = 1,
   DW_CONTEXT_INIT = 2,
   DW_CREATE_BLOB = 3,
   DW_MAP = 4,
   DW_EXECBUFFER = 5,
   DW_WAIT_FENCE = 6,
   DW_RESOURCE_INFO = 7,
   DW_GEM_CLOSE = 8,
   DW_CREATE_BLOB_USER = 9,
};

enum {
   DW_BLOB_MEM_HOST3D = 2,
   DW_BLOB_MEM_HOST3D_GUEST = 3,
   DW_BLOB_FLAG_MAPPABLE = 1,
   DW_BLOB_FLAG_CREATE_GUEST_HANDLE = 8,
   DW_EXEC_FENCE = 1,
};

struct dw_get_caps { uint32_t capset_id, version; };
struct dw_context_init { uint32_t capset_id, num_rings; };
struct dw_context_init_reply { uint32_t context_id, pad; };
struct dw_create_blob {
   uint32_t blob_mem, blob_flags;
   uint64_t size, blob_id;
   uint32_t cmd_size, pad;
};
struct dw_create_blob_reply { uint32_t handle, resource_id; };
struct dw_create_blob_user {
   uint64_t address, size, blob_id;
   uint32_t blob_flags, cmd_size;
};
struct dw_handle { uint32_t handle, pad; };
struct dw_map_reply { uint64_t address, size; };
struct dw_execbuffer { uint32_t flags, ring_idx, size, pad; };
struct dw_execbuffer_reply { uint64_t fence; };
struct dw_wait_fence { uint32_t ring_idx, pad; uint64_t fence, timeout_ns; };

struct dw_renderer {
   struct vn_renderer base;
   struct vn_instance *instance;
   io_connect_t conn;
   uint32_t selector;
   uint32_t context_id;
   pthread_mutex_t lock;
   struct vn_renderer_shmem_cache shmem_cache;
};

struct dw_shmem {
   struct vn_renderer_shmem base;
   uint32_t handle;
};

struct dw_bo {
   struct vn_renderer_bo base;
   uint32_t handle;
   uint64_t size;
};

struct dw_sync {
   struct vn_renderer_sync base;
   uint64_t value;
   uint64_t pending_value;
   uint32_t ring;
   uint64_t fence;
   bool has_fence;
};

static uint64_t
dw_now_ns(void)
{
   struct timespec ts;
   clock_gettime(CLOCK_MONOTONIC, &ts);
   return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

static kern_return_t
dw_call(struct dw_renderer *r,
        uint32_t op,
        const void *in_hdr,
        size_t in_hdr_sz,
        const void *in_extra,
        size_t in_extra_sz,
        void *out_buf,
        size_t *out_sz)
{
   size_t total = 8 + in_hdr_sz + in_extra_sz;
   uint8_t stack_buf[512];
   uint8_t *buf = total <= sizeof(stack_buf) ? stack_buf : malloc(total);
   if (!buf)
      return KERN_RESOURCE_SHORTAGE;

   uint32_t hdr[2] = { DARWIN_TUNNEL_MAGIC, DARWIN_VIRTGPU_METHOD + op };
   memcpy(buf, hdr, 8);
   if (in_hdr_sz)
      memcpy(buf + 8, in_hdr, in_hdr_sz);
   if (in_extra_sz)
      memcpy(buf + 8 + in_hdr_sz, in_extra, in_extra_sz);

   size_t osz = out_sz ? *out_sz : 0;
   kern_return_t kr = IOConnectCallStructMethod(
      r->conn, r->selector, buf, total, out_buf, out_sz ? &osz : NULL);
   if (out_sz)
      *out_sz = osz;
   if (buf != stack_buf)
      free(buf);
   return kr;
}

static void
dw_gem_close(struct dw_renderer *r, uint32_t handle)
{
   if (!handle)
      return;
   struct dw_handle req = { .handle = handle, .pad = 0 };
   dw_call(r, DW_GEM_CLOSE, &req, sizeof(req), NULL, 0, NULL, NULL);
}

static int
dw_create_and_map(struct dw_renderer *r,
                  uint32_t blob_mem,
                  uint32_t blob_flags,
                  uint64_t size,
                  uint64_t blob_id,
                  const void *cmd,
                  size_t cmd_sz,
                  uint32_t *out_handle,
                  uint32_t *out_res_id,
                  void **out_map,
                  size_t *out_map_sz)
{
   struct dw_create_blob req = {
      .blob_mem = blob_mem,
      .blob_flags = blob_flags,
      .size = size,
      .blob_id = blob_id,
      .cmd_size = (uint32_t)cmd_sz,
      .pad = 0,
   };
   struct dw_create_blob_reply rep = { 0 };
   size_t rep_sz = sizeof(rep);
   if (dw_call(r, DW_CREATE_BLOB, &req, sizeof(req), cmd, cmd_sz, &rep, &rep_sz) != KERN_SUCCESS ||
       rep_sz < sizeof(rep))
      return -1;

   *out_handle = rep.handle;
   *out_res_id = rep.resource_id;

   if (out_map) {
      struct dw_handle mreq = { .handle = rep.handle, .pad = 0 };
      struct dw_map_reply mrep = { 0 };
      size_t msz = sizeof(mrep);
      if (dw_call(r, DW_MAP, &mreq, sizeof(mreq), NULL, 0, &mrep, &msz) != KERN_SUCCESS ||
          msz < sizeof(mrep) || !mrep.address) {
         dw_gem_close(r, rep.handle);
         return -1;
      }
      *out_map = (void *)(uintptr_t)mrep.address;
      if (out_map_sz)
         *out_map_sz = (size_t)mrep.size;
   }
   return 0;
}

static void
dw_shmem_destroy_now(struct vn_renderer *renderer, struct vn_renderer_shmem *shmem)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   struct dw_shmem *s = (struct dw_shmem *)shmem;
   dw_gem_close(r, s->handle);
   free(s);
}

static struct vn_renderer_shmem *
dw_shmem_create(struct vn_renderer *renderer, size_t size)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   struct vn_renderer_shmem *cached = vn_renderer_shmem_cache_get(&r->shmem_cache, size);
   if (cached) {
      cached->refcount = VN_REFCOUNT_INIT(1);
      return cached;
   }

   struct dw_shmem *s = calloc(1, sizeof(*s));
   if (!s)
      return NULL;

   uint32_t handle = 0, res_id = 0;
   void *map = NULL;
   size_t map_sz = 0;
   if (dw_create_and_map(r, DW_BLOB_MEM_HOST3D, DW_BLOB_FLAG_MAPPABLE, size, 0,
                         NULL, 0, &handle, &res_id, &map, &map_sz) != 0) {
      free(s);
      return NULL;
   }

   s->base.refcount = VN_REFCOUNT_INIT(1);
   s->base.res_id = res_id;
   s->base.mmap_size = map_sz ? map_sz : size;
   s->base.mmap_ptr = map;
   s->handle = handle;
   return &s->base;
}

static void
dw_shmem_destroy(struct vn_renderer *renderer, struct vn_renderer_shmem *shmem)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   if (vn_renderer_shmem_cache_add(&r->shmem_cache, shmem))
      return;
   dw_shmem_destroy_now(renderer, shmem);
}

static bool
dw_sync_controlq(struct dw_renderer *r)
{
   static const uint32_t nop_cmd = 0x4E4F5030u;
   struct dw_execbuffer req = {
      .flags = 0,
      .ring_idx = 0,
      .size = sizeof(nop_cmd),
      .pad = 0,
   };
   struct dw_execbuffer_reply rep = { 0 };
   size_t rep_sz = sizeof(rep);
   return dw_call(r, DW_EXECBUFFER, &req, sizeof(req), &nop_cmd, sizeof(nop_cmd),
                  &rep, &rep_sz) == KERN_SUCCESS;
}

static VkResult
dw_bo_create_from_device_memory(struct vn_renderer *renderer,
                                struct vn_renderer_submit_batch *batch,
                                VkDeviceSize size,
                                vn_object_id mem_id,
                                VkMemoryPropertyFlags flags,
                                VkExternalMemoryHandleTypeFlags external_handles,
                                struct vn_renderer_bo **out_bo)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   struct dw_bo *bo = calloc(1, sizeof(*bo));
   if (!bo)
      return VK_ERROR_OUT_OF_HOST_MEMORY;

   uint32_t bflags = ((flags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) ? DW_BLOB_FLAG_MAPPABLE : 0u) |
                     DW_BLOB_FLAG_CREATE_GUEST_HANDLE;
   uint32_t handle = 0, res_id = 0;
   if (dw_create_and_map(r, DW_BLOB_MEM_HOST3D_GUEST, bflags, size, mem_id,
                         batch ? batch->cs_data : NULL,
                         batch ? batch->cs_size : 0,
                         &handle, &res_id, NULL, NULL) != 0) {
      free(bo);
      return VK_ERROR_OUT_OF_DEVICE_MEMORY;
   }
   (void)dw_sync_controlq(r);

   bo->base.refcount = VN_REFCOUNT_INIT(1);
   bo->base.res_id = res_id;
   bo->handle = handle;
   bo->size = size;
   *out_bo = &bo->base;
   return VK_SUCCESS;
}

VkResult
vn_renderer_darwin_bo_create_from_host_pointer(struct vn_renderer *renderer,
                                               VkDeviceSize size,
                                               vn_object_id mem_id,
                                               void *host_ptr,
                                               struct vn_renderer_bo **out_bo)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   if (!host_ptr || (((uintptr_t)host_ptr) & 4095ull) != 0 || size == 0)
      return VK_ERROR_INVALID_EXTERNAL_HANDLE;

   uint64_t blob_size = ((uint64_t)size + 4095ull) & ~4095ull;
   struct dw_bo *bo = calloc(1, sizeof(*bo));
   if (!bo)
      return VK_ERROR_OUT_OF_HOST_MEMORY;

   struct dw_create_blob_user req = {
      .address = (uintptr_t)host_ptr,
      .size = blob_size,
      .blob_id = mem_id,
      .blob_flags = DW_BLOB_FLAG_MAPPABLE | DW_BLOB_FLAG_CREATE_GUEST_HANDLE,
      .cmd_size = 0,
   };
   struct dw_create_blob_reply rep = { 0 };
   size_t rep_sz = sizeof(rep);
   if (dw_call(r, DW_CREATE_BLOB_USER, &req, sizeof(req), NULL, 0, &rep, &rep_sz) != KERN_SUCCESS ||
       rep_sz < sizeof(rep) || !rep.handle || !rep.resource_id) {
      free(bo);
      return VK_ERROR_INVALID_EXTERNAL_HANDLE;
   }
   (void)dw_sync_controlq(r);

   bo->base.refcount = VN_REFCOUNT_INIT(1);
   bo->base.res_id = rep.resource_id;
   bo->base.mmap_ptr = host_ptr;
   bo->base.mmap_size = (size_t)blob_size;
   bo->handle = rep.handle;
   bo->size = blob_size;
   *out_bo = &bo->base;
   return VK_SUCCESS;
}

static VkResult
dw_bo_create_from_dma_buf(struct vn_renderer *renderer,
                          VkDeviceSize size,
                          int fd,
                          VkMemoryPropertyFlags flags,
                          struct vn_renderer_bo **out_bo)
{
   return VK_ERROR_INVALID_EXTERNAL_HANDLE;
}

static bool
dw_bo_destroy(struct vn_renderer *renderer, struct vn_renderer_bo *bo)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   struct dw_bo *b = (struct dw_bo *)bo;
   dw_gem_close(r, b->handle);
   free(b);
   return true;
}

static int dw_bo_export_dma_buf(struct vn_renderer *r, struct vn_renderer_bo *bo) { return -1; }
static int dw_bo_export_sync_file(struct vn_renderer *r, struct vn_renderer_bo *bo) { return -1; }

static void *
dw_bo_map(struct vn_renderer *renderer, struct vn_renderer_bo *bo, void *placed_addr)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   struct dw_bo *b = (struct dw_bo *)bo;
   if (b->base.mmap_ptr)
      return b->base.mmap_ptr;

   struct dw_handle req = { .handle = b->handle, .pad = 0 };
   struct dw_map_reply rep = { 0 };
   size_t sz = sizeof(rep);
   if (dw_call(r, DW_MAP, &req, sizeof(req), NULL, 0, &rep, &sz) != KERN_SUCCESS ||
       sz < sizeof(rep) || !rep.address)
      return NULL;

   b->base.mmap_ptr = (void *)(uintptr_t)rep.address;
   b->base.mmap_size = (size_t)rep.size;
   return b->base.mmap_ptr;
}

static void dw_bo_flush(struct vn_renderer *r, struct vn_renderer_bo *bo, VkDeviceSize o, VkDeviceSize s) {}
static void dw_bo_invalidate(struct vn_renderer *r, struct vn_renderer_bo *bo, VkDeviceSize o, VkDeviceSize s) {}

static VkResult
dw_sync_wait_one(struct dw_renderer *r, struct dw_sync *s, uint64_t timeout_ns)
{
   if (!s->has_fence)
      return VK_SUCCESS;
   struct dw_wait_fence req = {
      .ring_idx = s->ring,
      .pad = 0,
      .fence = s->fence,
      .timeout_ns = timeout_ns > (uint64_t)INT64_MAX ? (uint64_t)INT64_MAX : timeout_ns,
   };
   kern_return_t kr = dw_call(r, DW_WAIT_FENCE, &req, sizeof(req), NULL, 0, NULL, NULL);
   if (kr == KERN_OPERATION_TIMED_OUT)
      return VK_TIMEOUT;
   if (kr != KERN_SUCCESS)
      return VK_ERROR_DEVICE_LOST;
   if (s->pending_value > s->value)
      s->value = s->pending_value;
   s->has_fence = false;
   return VK_SUCCESS;
}

static VkResult
dw_sync_create(struct vn_renderer *renderer, uint64_t initial_val, struct vn_renderer_sync **out_sync)
{
   struct dw_sync *s = calloc(1, sizeof(*s));
   if (!s)
      return VK_ERROR_OUT_OF_HOST_MEMORY;
   s->value = initial_val;
   s->pending_value = initial_val;
   *out_sync = &s->base;
   return VK_SUCCESS;
}

static VkResult
dw_sync_create_from_syncobj(struct vn_renderer *r, int fd, bool sync_file, struct vn_renderer_sync **out)
{
   return VK_ERROR_INVALID_EXTERNAL_HANDLE;
}

static void dw_sync_destroy(struct vn_renderer *r, struct vn_renderer_sync *sync) { free(sync); }
static int dw_sync_export_syncobj(struct vn_renderer *r, struct vn_renderer_sync *sync, bool sf) { return -1; }

static VkResult
dw_sync_reset(struct vn_renderer *r, struct vn_renderer_sync *sync)
{
   struct dw_sync *s = (struct dw_sync *)sync;
   s->value = 0;
   s->pending_value = 0;
   s->has_fence = false;
   return VK_SUCCESS;
}

static VkResult
dw_sync_read(struct vn_renderer *renderer, struct vn_renderer_sync *sync, uint64_t *val)
{
   struct dw_sync *s = (struct dw_sync *)sync;
   if (s->has_fence) {
      VkResult res = dw_sync_wait_one((struct dw_renderer *)renderer, s, 0);
      if (res == VK_ERROR_DEVICE_LOST)
         return res;
   }
   *val = s->value;
   return VK_SUCCESS;
}

static VkResult
dw_sync_write(struct vn_renderer *r, struct vn_renderer_sync *sync, uint64_t val)
{
   struct dw_sync *s = (struct dw_sync *)sync;
   s->value = val;
   s->pending_value = val;
   s->has_fence = false;
   return VK_SUCCESS;
}

static VkResult
dw_submit(struct vn_renderer *renderer, const struct vn_renderer_submit_batch *batch)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   for (uint32_t i = 0; i < batch->sync_count; i++) {
      struct dw_sync *s = (struct dw_sync *)batch->syncs[i];
      if (s->has_fence && s->ring != batch->ring_idx) {
         VkResult wr = dw_sync_wait_one(r, s, UINT64_MAX);
         if (wr != VK_SUCCESS)
            return wr;
      }
   }

   bool want_fence = batch->sync_count > 0;
   static const uint32_t nop_cmd = 0x4E4F5030u;
   const void *cs_data = batch->cs_size ? batch->cs_data : &nop_cmd;
   size_t cs_size = batch->cs_size ? batch->cs_size : sizeof(nop_cmd);
   struct dw_execbuffer req = {
      .flags = want_fence ? DW_EXEC_FENCE : 0,
      .ring_idx = batch->ring_idx,
      .size = (uint32_t)cs_size,
      .pad = 0,
   };
   struct dw_execbuffer_reply rep = { 0 };
   size_t rep_sz = sizeof(rep);
   if (dw_call(r, DW_EXECBUFFER, &req, sizeof(req), cs_data, cs_size,
               &rep, &rep_sz) != KERN_SUCCESS)
      return VK_ERROR_DEVICE_LOST;

   for (uint32_t i = 0; i < batch->sync_count; i++) {
      struct dw_sync *s = (struct dw_sync *)batch->syncs[i];
      s->ring = batch->ring_idx;
      s->fence = rep.fence;
      s->pending_value = batch->sync_values[i];
      s->has_fence = true;
   }
   return VK_SUCCESS;
}

static VkResult
dw_wait(struct vn_renderer *renderer, const struct vn_renderer_wait *wait)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   if (wait->sync_count == 0)
      return VK_SUCCESS;

   bool infinite = (wait->timeout == UINT64_MAX);
   uint64_t deadline = (infinite || wait->timeout == 0) ? 0 : dw_now_ns() + wait->timeout;

   if (wait->wait_any) {
      while (true) {
         for (uint32_t i = 0; i < wait->sync_count; i++) {
            struct dw_sync *s = (struct dw_sync *)wait->syncs[i];
            uint64_t target = wait->sync_values ? wait->sync_values[i] : 0;
            if (!s->has_fence) {
               if (!wait->sync_values || s->value >= target)
                  return VK_SUCCESS;
               continue;
            }
            uint64_t poll_ns = 0;
            if (wait->sync_count == 1) {
               if (infinite) {
                  poll_ns = UINT64_MAX;
               } else if (wait->timeout > 0) {
                  uint64_t now = dw_now_ns();
                  poll_ns = now < deadline ? deadline - now : 0;
               }
            }
            VkResult res = dw_sync_wait_one(r, s, poll_ns);
            if (res == VK_ERROR_DEVICE_LOST)
               return res;
            if (res == VK_SUCCESS && (!wait->sync_values || s->value >= target))
               return VK_SUCCESS;
         }
         if (wait->timeout == 0)
            return VK_TIMEOUT;
         uint64_t rem = infinite ? 1000000ull : 0;
         if (!infinite) {
            uint64_t now = dw_now_ns();
            if (now >= deadline)
               return VK_TIMEOUT;
            rem = deadline - now;
            if (rem > 1000000ull)
               rem = 1000000ull;
         }
         struct timespec req = { .tv_sec = 0, .tv_nsec = (long)rem };
         nanosleep(&req, NULL);
      }
   }

   for (uint32_t i = 0; i < wait->sync_count; i++) {
      struct dw_sync *s = (struct dw_sync *)wait->syncs[i];
      uint64_t target = wait->sync_values ? wait->sync_values[i] : 0;
      if (!s->has_fence) {
         if (wait->sync_values && s->value < target)
            return VK_TIMEOUT;
         continue;
      }
      uint64_t rem = 0;
      if (infinite) {
         rem = UINT64_MAX;
      } else if (wait->timeout > 0) {
         uint64_t now = dw_now_ns();
         if (now >= deadline)
            return VK_TIMEOUT;
         rem = deadline - now;
      }
      VkResult res = dw_sync_wait_one(r, s, rem);
      if (res != VK_SUCCESS)
         return res;
      if (wait->sync_values && s->value < target)
         return VK_TIMEOUT;
   }
   return VK_SUCCESS;
}

static void
dw_destroy(struct vn_renderer *renderer, const VkAllocationCallbacks *alloc)
{
   struct dw_renderer *r = (struct dw_renderer *)renderer;
   vn_renderer_shmem_cache_fini(&r->shmem_cache);
   if (r->conn)
      IOServiceClose(r->conn);
   pthread_mutex_destroy(&r->lock);
   vk_free(alloc, r);
}

static bool
dw_open_service(struct dw_renderer *r)
{
   io_service_t svc = IOServiceGetMatchingService(
      MACH_PORT_NULL, IOServiceMatching("IOAcceleratorES"));
   if (!svc)
      return false;
   kern_return_t kr = IOServiceOpen(svc, mach_task_self(), DARWIN_VIRTGPU_OPEN_TYPE, &r->conn);
   IOObjectRelease(svc);
   if (kr != KERN_SUCCESS || !r->conn)
      return false;

   /* Probe tunnel selector (0..16) with GETPARAM(ABI_VERSION = 0x100) */
   uint64_t param = 0x100;
   uint64_t val = 0;
   for (uint32_t sel = 0; sel < 16; sel++) {
      r->selector = sel;
      size_t osz = sizeof(val);
      if (dw_call(r, DW_GETPARAM, &param, sizeof(param), NULL, 0, &val, &osz) == KERN_SUCCESS &&
          osz == sizeof(val) && val >= 1) {
         return true;
      }
   }
   IOServiceClose(r->conn);
   r->conn = 0;
   return false;
}

VkResult
vn_renderer_create_darwin(struct vn_instance *instance,
                          const VkAllocationCallbacks *alloc,
                          struct vn_renderer **renderer)
{
   struct dw_renderer *r = vk_zalloc(alloc, sizeof(*r), VN_DEFAULT_ALIGN, VK_SYSTEM_ALLOCATION_SCOPE_INSTANCE);
   if (!r)
      return VK_ERROR_OUT_OF_HOST_MEMORY;

   r->instance = instance;
   pthread_mutex_init(&r->lock, NULL);

   if (!dw_open_service(r)) {
      pthread_mutex_destroy(&r->lock);
      vk_free(alloc, r);
      return VK_ERROR_INITIALIZATION_FAILED;
   }

   /* Query 160-byte Venus capset (capset_id = 4) */
   struct dw_get_caps caps_req = { .capset_id = DARWIN_CAPSET_VENUS, .version = 0 };
   uint32_t caps[64] = { 0 };
   size_t caps_sz = sizeof(caps);
   if (dw_call(r, DW_GET_CAPS, &caps_req, sizeof(caps_req), NULL, 0, caps, &caps_sz) != KERN_SUCCESS ||
       caps_sz < 16) {
      IOServiceClose(r->conn);
      pthread_mutex_destroy(&r->lock);
      vk_free(alloc, r);
      return VK_ERROR_INITIALIZATION_FAILED;
   }

   /* Initialize Venus DRM context */
   struct dw_context_init cinit = { .capset_id = DARWIN_CAPSET_VENUS, .num_rings = DARWIN_MAX_RINGS };
   struct dw_context_init_reply crep = { 0 };
   size_t crep_sz = sizeof(crep);
   if (dw_call(r, DW_CONTEXT_INIT, &cinit, sizeof(cinit), NULL, 0, &crep, &crep_sz) != KERN_SUCCESS) {
      IOServiceClose(r->conn);
      pthread_mutex_destroy(&r->lock);
      vk_free(alloc, r);
      return VK_ERROR_INITIALIZATION_FAILED;
   }
   r->context_id = crep.context_id;

   struct vn_renderer_info *info = &r->base.info;
   info->wire_format_version = caps[0];
   info->vk_xml_version = caps[1];
   info->vk_ext_command_serialization_spec_version = caps[2];
   info->vk_mesa_venus_protocol_spec_version = caps[3];
   if (caps_sz >= 5 * 4 + 32 * 4) {
      memcpy(info->vk_extension_mask, &caps[5], sizeof(info->vk_extension_mask));
   }
   info->max_timeline_count = DARWIN_MAX_RINGS;
   /* ONEIOS_CAPSET_EXTRA */

   vn_renderer_shmem_cache_init(&r->shmem_cache, &r->base, dw_shmem_destroy_now);

   r->base.ops.destroy = dw_destroy;
   r->base.ops.submit = dw_submit;
   r->base.ops.wait = dw_wait;

   r->base.shmem_ops.create = dw_shmem_create;
   r->base.shmem_ops.destroy = dw_shmem_destroy;

   r->base.bo_ops.create_from_device_memory = dw_bo_create_from_device_memory;
   r->base.bo_ops.create_from_dma_buf = dw_bo_create_from_dma_buf;
   r->base.bo_ops.destroy = dw_bo_destroy;
   r->base.bo_ops.export_dma_buf = dw_bo_export_dma_buf;
   r->base.bo_ops.export_sync_file = dw_bo_export_sync_file;
   r->base.bo_ops.map = dw_bo_map;
   r->base.bo_ops.flush = dw_bo_flush;
   r->base.bo_ops.invalidate = dw_bo_invalidate;

   r->base.sync_ops.create = dw_sync_create;
   r->base.sync_ops.create_from_syncobj = dw_sync_create_from_syncobj;
   r->base.sync_ops.destroy = dw_sync_destroy;
   r->base.sync_ops.export_syncobj = dw_sync_export_syncobj;
   r->base.sync_ops.reset = dw_sync_reset;
   r->base.sync_ops.read = dw_sync_read;
   r->base.sync_ops.write = dw_sync_write;

   *renderer = &r->base;
   return VK_SUCCESS;
}
