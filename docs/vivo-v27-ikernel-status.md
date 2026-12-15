# Vivo V27 5G (`V2231`) — OneiOS `v0.1.92` (`iKernel`) Status

**Last updated:** 2026-12-15  
**Branch:** `merge-upstream-ikernel`  
**Device:** Vivo V27 5G (`V2231`), MediaTek Dimensity 7200 (`MT6886`), ARM Mali-G610 MC4, FuntouchOS 15 (Android 15, rooted via ReSukiSU)  
**Target tested:** OneiOS `v0.1.92` (`iKernel` Alpha) + `iOS 27.2.1` (`24B156`)

## What Works on Vivo V27 (`MT6886`)
- On-device `make-image` for `iOS 27.2.1 (24B156)` (`22 files, 18.3 GB`, `manifest_sha256: cfeee17e6800f90481f0433fc1d2afd576e43da7e511727e5f117207b6e2a6af`).
- `oneios-tool phone ikernel prepare-v54 --local /data/local/tmp/oneios` (`iKernel root prepared`, `ikernel --check-root` OK) and `oneios_switch.sh --check` (`PREFLIGHT OK`) using `config/xnuhost.conf` (`engine=ikernel`, `host-device=galaxy-s25`).
- Zero-copy MediaTek DRM/KMS takeover (`1080x2400`, `AB24`, 6 images).
- Input: touch (`vivo_ts`, `0..10799` x `0..23999`), pen (`vivo_ts_pen`), keys (`mtk-kpd`, `mtk-pmic-keys`).
- HALs: Camera (`wide, front, ultrawide`), GNSS (`IGnss/default v2`), MediaCodec (`H.264/HEVC/VP9/AV1`), Bluetooth, Thermal (`12 zones`).
- `ikernel-gpuhost` Mali fallback (`no /dev/kgsl-3d0; Vulkan through the device's own driver`).

## Active Blocker: Mali-G610 MC4 Lacks `shaderInt64`
1. **Floor check (fixed in `.github/workflows/build-v27-ikernel-mali.yml`, commit `f2f4a12d`):**  
   Stock `v0.1.92` `libreims_vgpu.so` fails in `crates/metal2vulkan-runtime/src/floor.rs`:
   `Mali-G610 MC4: the device is below the runtime's floor: it lacks VkPhysicalDeviceFeatures.shaderInt64` (`rt-refused-no-device`, `status 5`).  
   Moving `feature!(core.shader_int64 => ShaderInt64)` from `REQUIRED` to `OPTIONAL` passes `floor.rs`.
2. **Translator refusal (still open):**  
   After passing `floor.rs`, `crates/metal2vulkan` (pinned at `a8ff253277bad736023ab2a0365fe148d4fb28c9`) refuses translation:
   `unsupported: IdentityDomains; needs AnyOf([[Feature(BufferDeviceAddress), Feature(ShaderInt64)]])` (`rt-refused-translation`, `status 5`).
3. **Why `0037` didn't apply directly:**  
   `userland/metal/rt/patches/0037-addressed-without-shader-int64.patch` (which lowers identity-domain addresses to `uvec2 (lo, hi)` + `OpBitcast` when `shaderInt64` is absent) targets older `metal2vulkan` `d8735b75` and fails with 18/23 rejected files on `a8ff253277`.
4. **Upstream status:**  
   `akshaynexus/OneiOS#332` was closed as `not planned` (upstream only targets Samsung / One UI; Vivo / FuntouchOS / Mali support belongs in `QLEDAndroid/FuniOS`).

## Fast 3-Second Standalone GPU Test (No Takeover, No Reboot, No `18 GB` Image)
When testing any newly built `libreims_vgpu.so`, **do not** run `oneios_switch.sh` first. Test `ikernel-gpuhost` standalone while FuntouchOS stays running:

```sh
RT=/data/local/tmp/oneios/runtime
LD_LIBRARY_PATH="$RT/lib" "$RT/bin/ikernel-gpuhost" \
  --mode 1080x2400 --no-frame-hint --driver "$RT/lib" @oneios-test-gpu
```

If `MTLCreateSystemDefaultDevice` succeeds instead of exiting with `status 5` (`Translation-IdentityDomains`), the Mali-G610 translator patch is working and it is worth re-staging `iOS 27.2.1`.

## Host Quirks to Remember
- **Return-to-Android reboot:** When `xnuhost` exits with code `2` during takeover on FuntouchOS 15, `oneios_return.sh` cannot restore FuntouchOS in place and triggers a cold reboot. If `/data` is near-full, `fsck.f2fs` can hold the `vivo 5G` splash screen for ~3 minutes—do not force-reboot during `fsck.f2fs`.
- **Storage requirement:** `prepare-v54` requires `24 GiB` free upfront and `2 GiB` free after extraction.
- **Detached shell jobs under ReSukiSU:** `nohup ... &` over `adb shell` receives `SIGTERM` on exit; use `setsid ... </dev/null &`.

## Next Step When Resuming
Forward-port `userland/metal/rt/patches/0037-addressed-without-shader-int64.patch` onto `metal2vulkan` `a8ff253277` (on top of `metal2vulkan-base/series` and `runtime/ikernel-gpuhost/patches/metal2vulkan/*.patch`), build `libreims_vgpu.so` via `.github/workflows/build-v27-ikernel-mali.yml`, and verify with the standalone `ikernel-gpuhost` test above.