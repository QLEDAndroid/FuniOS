#!/usr/bin/env bash
set -euo pipefail

ROOT="$(pwd)"
OUT="$ROOT/out/v27-venus"
MESA_SRC="$OUT/mesa"
MESA_BUILD="$OUT/build-ios"

rm -rf "$OUT"
mkdir -p "$OUT"

# Clone pinned mesa-droidvm into $MESA_SRC
git clone --local --no-hardlinks "$ROOT/external/mesa-droidvm" "$MESA_SRC"

# Apply OneiOS Darwin Mesa build patch
git -C "$MESA_SRC" apply "$ROOT/userland/metal-amd/patches/mesa/0001-oneios-darwin-build.patch"

# Drop in Darwin Venus IOKit renderer
cp "$ROOT/tools/v27/vn_renderer_darwin.c" "$MESA_SRC/src/virtio/vulkan/vn_renderer_darwin.c"

# Wire vn_renderer_darwin.c into src/virtio/vulkan/meson.build and vn_renderer.h
python3 - "$MESA_SRC" <<'PY'
import sys, pathlib
root = pathlib.Path(sys.argv[1])

mb = root / "src/virtio/vulkan/meson.build"
s = mb.read_text()
hook = """if host_machine.system() == 'darwin'
  libvn_files += files('vn_renderer_darwin.c')
  vn_deps += dependency('appleframeworks', modules : ['IOKit', 'CoreFoundation'])
endif

if not with_platform_windows"""
assert "if not with_platform_windows" in s
s = s.replace("if not with_platform_windows", hook, 1)
# Avoid vtest on darwin (needs unix sockets/vtest protocol we don't use)
s = s.replace("if not with_platform_windows\n  libvn_files += files('vn_renderer_vtest.c')",
              "if not with_platform_windows and host_machine.system() != 'darwin'\n  libvn_files += files('vn_renderer_vtest.c')")
mb.write_text(s)

vh = root / "src/virtio/vulkan/vn_renderer.h"
h = vh.read_text()
decl = """#ifdef __APPLE__
VkResult
vn_renderer_create_darwin(struct vn_instance *instance,
                          const VkAllocationCallbacks *alloc,
                          struct vn_renderer **renderer);

VkResult
vn_renderer_darwin_bo_create_from_host_pointer(struct vn_renderer *renderer,
                                               VkDeviceSize size,
                                               vn_object_id mem_id,
                                               void *host_ptr,
                                               struct vn_renderer_bo **out_bo);
#endif

static inline VkResult
vn_renderer_create("""
assert "static inline VkResult\nvn_renderer_create(" in h
h = h.replace("static inline VkResult\nvn_renderer_create(", decl, 1)
body = """vn_renderer_create(struct vn_instance *instance,
                   const VkAllocationCallbacks *alloc,
                   struct vn_renderer **renderer)
{
#ifdef __APPLE__
   return vn_renderer_create_darwin(instance, alloc, renderer);
#elif defined(HAVE_LIBDRM)"""
assert "vn_renderer_create(struct vn_instance *instance,\n                   const VkAllocationCallbacks *alloc,\n                   struct vn_renderer **renderer)\n{\n#ifdef HAVE_LIBDRM" in h
h = h.replace(
    "vn_renderer_create(struct vn_instance *instance,\n                   const VkAllocationCallbacks *alloc,\n                   struct vn_renderer **renderer)\n{\n#ifdef HAVE_LIBDRM",
    body, 1)
vh.write_text(h)

import re
info_m = re.search(r"struct vn_renderer_info\s*\{(.*?)\};", h, re.S)
extra = []
if info_m:
    ibody = info_m.group(1)
    if re.search(r"\ballow_vk_wait_syncs\b", ibody):
        extra.append("   if (caps_sz >= 38 * 4) info->allow_vk_wait_syncs = caps[37];")
    if re.search(r"\bsupports_multiple_timelines\b", ibody):
        extra.append("   if (caps_sz >= 39 * 4) info->supports_multiple_timelines = caps[38];")
    if re.search(r"\bhas_guest_vram\b", ibody):
        extra.append("   if (caps_sz >= 40 * 4) info->has_guest_vram = caps[39];")
    elif re.search(r"\buse_guest_vram\b", ibody):
        extra.append("   if (caps_sz >= 40 * 4) info->use_guest_vram = caps[39];")
    if re.search(r"\bsupports_blob_id_0\b", ibody):
        extra.append("   if (caps_sz >= 5 * 4) info->supports_blob_id_0 = caps[4];")

dar_p = root / "src/virtio/vulkan/vn_renderer_darwin.c"
dar_s = dar_p.read_text()
assert "/* ONEIOS_CAPSET_EXTRA */" in dar_s, "ONEIOS_CAPSET_EXTRA marker missing"
dar_p.write_text(dar_s.replace("/* ONEIOS_CAPSET_EXTRA */", "\n".join(extra) if extra else "/* no extra capset fields */", 1))
print("Patched Mesa virtio/vulkan for Darwin Venus ICD; capset fields:", extra)

# Shrink CS/reply shmem pool minimums (9.1 MiB -> 1.4 MiB per context)
inst_p = root / "src/virtio/vulkan/vn_instance.c"
inst_s = inst_p.read_text()
old_pools = """   vn_renderer_shmem_pool_init(instance->renderer, &instance->cs_shmem_pool,
                               8u << 20);

   vn_renderer_shmem_pool_init(instance->renderer,
                               &instance->reply_shmem_pool, 1u << 20);"""
new_pools = """   vn_renderer_shmem_pool_init(instance->renderer, &instance->cs_shmem_pool,
                               1u << 20);

   vn_renderer_shmem_pool_init(instance->renderer,
                               &instance->reply_shmem_pool, 256u << 10);"""
assert old_pools in inst_s, "vn_instance.c pool init anchor not found"
inst_p.write_text(inst_s.replace(old_pools, new_pools, 1))

# Advertise VK_EXT_external_memory_host natively on Darwin (minImportedHostPointerAlignment = 4096)
pd_p = root / "src/virtio/vulkan/vn_physical_device.c"
pd_s = pd_p.read_text()
old_ext = """   /* use common implementation */
   exts->EXT_tooling_info = true;
   exts->EXT_device_memory_report = true;
}"""
new_ext = """   /* use common implementation */
   exts->EXT_tooling_info = true;
   exts->EXT_device_memory_report = true;
#ifdef __APPLE__
   exts->EXT_external_memory_host = true;
#endif
}"""
assert old_ext in pd_s, "vn_physical_device.c EXT_device_memory_report anchor not found"
pd_s = pd_s.replace(old_ext, new_ext, 1)

old_prop = """   /* VK_EXT_map_memory_placed */
   uint64_t os_page_size = 4096;
   os_get_page_size(&os_page_size);
   props->minPlacedMemoryMapAlignment = os_page_size;"""
new_prop = """   /* VK_EXT_map_memory_placed */
   uint64_t os_page_size = 4096;
   os_get_page_size(&os_page_size);
   props->minPlacedMemoryMapAlignment = os_page_size;
#ifdef __APPLE__
   props->minImportedHostPointerAlignment = 4096;
#endif"""
assert old_prop in pd_s, "vn_physical_device.c minPlacedMemoryMapAlignment anchor not found"
pd_s = pd_s.replace(old_prop, new_prop, 1)

old_extbuf = """   VkExternalMemoryProperties *props =
      &pExternalBufferProperties->externalMemoryProperties;
   if (!(pExternalBufferInfo->handleType & supported_handle_types)) {"""
new_extbuf = """   VkExternalMemoryProperties *props =
      &pExternalBufferProperties->externalMemoryProperties;
#ifdef __APPLE__
   if (pExternalBufferInfo->handleType ==
       VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT) {
      props->externalMemoryFeatures =
         VK_EXTERNAL_MEMORY_FEATURE_IMPORTABLE_BIT;
      props->exportFromImportedHandleTypes = 0;
      props->compatibleHandleTypes =
         VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
      return;
   }
#endif
   if (!(pExternalBufferInfo->handleType & supported_handle_types)) {"""
assert old_extbuf in pd_s, "vn_physical_device.c external buffer props anchor not found"
pd_s = pd_s.replace(old_extbuf, new_extbuf, 1)

pd_p.write_text(pd_s)

# Filter VK_EXT_external_memory_host before forwarding vkCreateDevice to host renderer
dev_p = root / "src/virtio/vulkan/vn_device.c"
dev_s = dev_p.read_text()
old_blk = """   if (app_exts->EXT_pci_bus_info) {
      /* always filter for simplicity */
      block_exts[block_count++] = VK_EXT_PCI_BUS_INFO_EXTENSION_NAME;
   }"""
new_blk = """   if (app_exts->EXT_pci_bus_info) {
      /* always filter for simplicity */
      block_exts[block_count++] = VK_EXT_PCI_BUS_INFO_EXTENSION_NAME;
   }

   if (app_exts->EXT_external_memory_host) {
      block_exts[block_count++] = VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME;
   }"""
assert old_blk in dev_s, "vn_device.c EXT_pci_bus_info anchor not found"
dev_s = dev_s.replace(old_blk, new_blk, 1)

old_fix = """   if (app_exts->KHR_external_memory_fd ||
       app_exts->EXT_external_memory_dma_buf || has_wsi) {"""
new_fix = """   if (app_exts->EXT_external_memory_host ||
       app_exts->KHR_external_memory_fd ||
       app_exts->EXT_external_memory_dma_buf || has_wsi) {"""
assert old_fix in dev_s, "vn_device.c fix_create_info anchor not found"
dev_s = dev_s.replace(old_fix, new_fix, 1)

dev_p.write_text(dev_s)

# Implement host-pointer import + vkGetMemoryHostPointerPropertiesEXT in vn_device_memory.c
dm_p = root / "src/virtio/vulkan/vn_device_memory.c"
dm_s = dm_p.read_text()

old_alloc_fn = """static VkResult
vn_device_memory_alloc(struct vn_device *dev,"""
new_alloc_fn = """#ifdef __APPLE__
static VkResult
vn_device_memory_import_host_pointer(
   struct vn_device *dev,
   struct vn_device_memory *mem,
   const VkMemoryAllocateInfo *alloc_info,
   const VkImportMemoryHostPointerInfoEXT *import_host_info)
{
   if (import_host_info->handleType !=
          VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT ||
       !import_host_info->pHostPointer)
      return VK_ERROR_INVALID_EXTERNAL_HANDLE;

   struct vn_renderer_bo *bo = NULL;
   VkResult result = vn_renderer_darwin_bo_create_from_host_pointer(
      dev->renderer, alloc_info->allocationSize, mem->base.id,
      import_host_info->pHostPointer, &bo);
   if (result != VK_SUCCESS)
      return result;

   struct vn_device_memory_alloc_info local_info;
   const VkMemoryAllocateInfo *fixed =
      vn_device_memory_fix_alloc_info(alloc_info, 0, true, &local_info);

   const VkImportMemoryResourceInfoMESA import_memory_resource_info = {
      .sType = VK_STRUCTURE_TYPE_IMPORT_MEMORY_RESOURCE_INFO_MESA,
      .pNext = fixed->pNext,
      .resourceId = bo->res_id,
   };
   local_info.alloc.pNext = &import_memory_resource_info;

   VkDevice dev_handle = vn_device_to_handle(dev);
   VkDeviceMemory mem_handle = vn_device_memory_to_handle(mem);
   result = vn_call_vkAllocateMemory(dev->primary_ring, dev_handle,
                                     &local_info.alloc, NULL, &mem_handle);
   if (result != VK_SUCCESS) {
      vn_renderer_bo_unref(dev->renderer, bo);
      return result;
   }

   mem->base_bo = bo;
   return VK_SUCCESS;
}
#endif

static VkResult
vn_device_memory_alloc(struct vn_device *dev,"""
assert old_alloc_fn in dm_s, "vn_device_memory.c vn_device_memory_alloc anchor not found"
dm_s = dm_s.replace(old_alloc_fn, new_alloc_fn, 1)

old_report = """   const uint64_t mem_obj_id =
      (mem_vk->import_handle_type | mem_vk->export_handle_types)
         ? mem->base_bo->res_id
         : mem->base.id;"""
new_report = """   const uint64_t mem_obj_id =
      (mem->base_bo && (mem_vk->import_handle_type | mem_vk->export_handle_types))
         ? mem->base_bo->res_id
         : mem->base.id;"""
assert old_report in dm_s, "vn_device_memory.c emit_report anchor not found"
dm_s = dm_s.replace(old_report, new_report, 1)

old_dispatch = """   const VkImportMemoryFdInfoKHR *import_fd_info =
      vk_find_struct_const(pAllocateInfo->pNext, IMPORT_MEMORY_FD_INFO_KHR);

   VkResult result;
   if (mem->base.vk.ahardware_buffer) {
      result = vn_android_device_import_ahb(dev, mem, pAllocateInfo);
   } else if (import_fd_info) {
      result = vn_device_memory_import_dma_buf(dev, mem, pAllocateInfo,
                                               import_fd_info->fd);
   } else {"""
new_dispatch = """   const VkImportMemoryFdInfoKHR *import_fd_info =
      vk_find_struct_const(pAllocateInfo->pNext, IMPORT_MEMORY_FD_INFO_KHR);
#ifdef __APPLE__
   const VkImportMemoryHostPointerInfoEXT *import_host_info =
      vk_find_struct_const(pAllocateInfo->pNext,
                           IMPORT_MEMORY_HOST_POINTER_INFO_EXT);
#endif

   VkResult result;
   if (mem->base.vk.ahardware_buffer) {
      result = vn_android_device_import_ahb(dev, mem, pAllocateInfo);
#ifdef __APPLE__
   } else if (import_host_info) {
      result = vn_device_memory_import_host_pointer(dev, mem, pAllocateInfo,
                                                    import_host_info);
#endif
   } else if (import_fd_info) {
      result = vn_device_memory_import_dma_buf(dev, mem, pAllocateInfo,
                                               import_fd_info->fd);
   } else {"""
assert old_dispatch in dm_s, "vn_device_memory.c vn_AllocateMemory dispatch anchor not found"
dm_s = dm_s.replace(old_dispatch, new_dispatch, 1)

host_props_fn = """

#ifdef __APPLE__
VKAPI_ATTR VkResult VKAPI_CALL
vn_GetMemoryHostPointerPropertiesEXT(
   VkDevice device,
   VkExternalMemoryHandleTypeFlagBits handleType,
   const void *pHostPointer,
   VkMemoryHostPointerPropertiesEXT *pMemoryHostPointerProperties)
{
   struct vn_device *dev = vn_device_from_handle(device);
   if (handleType != VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT ||
       !pHostPointer || (((uintptr_t)pHostPointer) & 4095ull) != 0)
      return vn_error(dev->instance, VK_ERROR_INVALID_EXTERNAL_HANDLE);

   uint32_t bits = 0;
   const VkPhysicalDeviceMemoryProperties *props =
      &dev->physical_device->memory_properties;
   for (uint32_t i = 0; i < props->memoryTypeCount; i++) {
      if (props->memoryTypes[i].propertyFlags &
          VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)
         bits |= 1u << i;
   }
   pMemoryHostPointerProperties->memoryTypeBits = bits;
   return VK_SUCCESS;
}
#endif
"""
dm_s = dm_s + host_props_fn
dm_p.write_text(dm_s)

# Disable guest-RAM feedback polling so host shadow_sync_from_gpu observes signals/results
cmn_p = root / "src/virtio/vulkan/vn_common.c"
cmn_s = cmn_p.read_text()
old_perf = """   vn_env.perf =
      parse_debug_string(os_get_option("VN_PERF"), vn_perf_options);
}"""
new_perf = """   vn_env.perf =
      parse_debug_string(os_get_option("VN_PERF"), vn_perf_options);
#ifdef __APPLE__
   /* OneiOS guest-RAM BOs sync via host shadow_sync; guest-memory feedback
    * polling never observes GPU writes until host wait/query triggers sync.
    */
   vn_env.perf |= VN_PERF_NO_SEMAPHORE_FEEDBACK |
                  VN_PERF_NO_EVENT_FEEDBACK |
                  VN_PERF_NO_QUERY_FEEDBACK;
#endif
}"""
assert old_perf in cmn_s, "vn_common.c vn_env_init_once anchor not found"
cmn_p.write_text(cmn_s.replace(old_perf, new_perf, 1))

print("Patched Mesa Venus ICD for shrunk pools + VK_EXT_external_memory_host + NO_FEEDBACK")
PY

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CC="$(xcrun --sdk iphoneos --find clang)"
CXX="$(xcrun --sdk iphoneos --find clang++)"
AR="$(xcrun --sdk iphoneos --find ar)"
STRIP="$(xcrun --sdk iphoneos --find strip)"
IOS_MIN="${IOS_MIN:-16.5}"
TARGET="${IOS_TARGET:-arm64e-apple-ios$IOS_MIN}"

cat > "$OUT/ios-cross.ini" <<EOF
[binaries]
c = '$CC'
cpp = '$CXX'
objc = '$CC'
objcpp = '$CXX'
ar = '$AR'
strip = '$STRIP'
pkg-config = 'false'

[built-in options]
c_args = ['-target', '$TARGET', '-isysroot', '$SDK', '-O2', '-Wno-deprecated-declarations']
cpp_args = ['-target', '$TARGET', '-isysroot', '$SDK', '-O2', '-Wno-deprecated-declarations']
objc_args = ['-target', '$TARGET', '-isysroot', '$SDK', '-O2', '-Wno-deprecated-declarations']
objcpp_args = ['-target', '$TARGET', '-isysroot', '$SDK', '-O2', '-Wno-deprecated-declarations']
c_link_args = ['-target', '$TARGET', '-isysroot', '$SDK']
cpp_link_args = ['-target', '$TARGET', '-isysroot', '$SDK']
objc_link_args = ['-target', '$TARGET', '-isysroot', '$SDK']
objcpp_link_args = ['-target', '$TARGET', '-isysroot', '$SDK']

[host_machine]
system = 'darwin'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'
EOF

python3 - << 'PYEOF'
import pathlib, re

# 1. Mach-O weak_import instead of ELF weak for Vulkan entrypoints
p1 = pathlib.Path("out/v27-venus/mesa/src/vulkan/util/vk_entrypoints_gen.py")
s1 = p1.read_text()
s1_new = re.sub(r"__attribute__\s*\(\(\s*weak\s*\)\)", "__attribute__((weak_import))", s1)
p1.write_text(s1_new)
print("Patched vk_entrypoints_gen.py weak_import:", s1 != s1_new)

# 2. Scope Darwin dynamic_lookup + dead_strip ONLY to libvulkan_virtio
p2 = pathlib.Path("out/v27-venus/mesa/src/virtio/vulkan/meson.build")
s2 = p2.read_text()
def add_darwin_link_args(m):
    rhs = m.group(2).strip()
    if rhs.startswith("["):
        return m.group(1) + "['-Wl,-undefined,dynamic_lookup', '-Wl,-dead_strip'] + " + rhs
    return m.group(1) + "['-Wl,-undefined,dynamic_lookup', '-Wl,-dead_strip', " + rhs + "]"

s2_new, n = re.subn(r"(link_args\s*:\s*)([^,\n]+)", add_darwin_link_args, s2, count=1)
if n == 0:
    s2_new = s2.replace("'vulkan_virtio',", "'vulkan_virtio',\n  link_args : ['-Wl,-undefined,dynamic_lookup', '-Wl,-dead_strip'],", 1)
assert "dynamic_lookup" in s2_new and "\x01" not in s2_new, f"Unexpected meson.build patch result (n={n})"
p2.write_text(s2_new)
for line in s2_new.splitlines():
    if "dynamic_lookup" in line:
        print("Patched meson.build line:", line.strip())
PYEOF
meson setup "$MESA_BUILD" "$MESA_SRC" \
  --cross-file "$OUT/ios-cross.ini" \
  --buildtype=release \
  -Dplatforms= \
  -Dgallium-drivers= \
  -Dvulkan-drivers=virtio \
  -Dglx=disabled \
  -Degl=disabled \
  -Dgles1=disabled \
  -Dgles2=disabled \
  -Dopengl=false \
  -Dllvm=disabled \
  -Dshared-llvm=disabled \
  -Dxmlconfig=disabled \
  -Dzstd=disabled \
  -Dvalgrind=disabled \
  -Dlibunwind=disabled \
  -Dlmsensors=disabled \
  -Dbuild-tests=false

ninja -C "$MESA_BUILD" src/virtio/vulkan/libvulkan_virtio.dylib
cp "$MESA_BUILD/src/virtio/vulkan/libvulkan_virtio.dylib" "$OUT/libvulkan_virtio.dylib"
ls -lh "$OUT/libvulkan_virtio.dylib"
nm -gU "$OUT/libvulkan_virtio.dylib" | grep -E "vk_icdGetInstanceProcAddr|vkGetInstanceProcAddr" | head -n 10