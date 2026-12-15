# Port FuniOS to Your Device

FuniOS welcomes ports for **Vivo (FuntouchOS & OriginOS)**, **Samsung**, **Xiaomi**, **Google Pixel**, and other ARM64 Android devices.

## 1. Check Compatibility First

| Factor | Best Experience | Possible (Research / Showcase) |
|---|---|---|
| **Virtualization** | Unlocked bootloader + **KVM (EL2)** | Locked bootloader + temp root (non-KVM `xnuhost` - expect ~7-10 FPS under heavy load) |
| **RAM** | **12 GB+** | 8 GB (`~7.4 GiB` usable; requires `ram=auto`, `ram-lock=1`, `ram-ondemand=1`) |
| **GPU** | Qualcomm Adreno (KGSL / Turnip) | ARM Mali (VirtIO-GPU Venus Vulkan 1.3; see `docs/vivo-v27.md`) |
| **Architecture** | ARM64 (`aarch64`), Android 13-15 | - |

## 2. Probe Your Phone (Read-Only)

Never guess device paths or panel modes. Push and run `templates/new-device/probe-device.sh` read-only via root ADB to collect verified model, SoC, CPU topology, Vulkan/GPU, display mode, thermal, and HAL facts.

## 3. Add Your Device Without Forking the Stack

Keep all device-specific values in config and device tables (no `#ifdef` hacks):

1. **`devices.json`** - Add your device entry (`name`, `label`, `models`, `devices`, `socs`, `platforms`, `takeover`, `tested`).
2. **`runtime/bridges/hw/host_device.rs`** - Add a matching `HostDevice` row with safe defaults (`gpu`, `panel-fallback`, `hz`, `hw-backend-haptics`, `boot-args-add`).
3. **`profiles/host-<vendor>-<model>-<soc>.toml`** - Add the host profile (from `templates/new-device/host-vendor-model-soc.toml`).
4. **`docs/<vendor>-<model>.md`** - Document what works, what doesn't, exact tested config, and honest performance notes (from `templates/new-device/device-port-record.md`).

## 4. Build in GitHub Actions (No Powerful PC Needed)

You do **not** need a high-end laptop or local Mac to build Metal/guest components:
- Use `.github/workflows/build-v27-metal.yml` (`macos-26` Apple Silicon runner) for `gpuaddon`.
- Never commit Apple binaries, IPSWs, `kernel.kc`, or large tarballs to git.

## 5. Open a Pull Request

Follow [CONTRIBUTING.md](../CONTRIBUTING.md): keep one device or one fix per PR, state honestly what was tested on real hardware vs. what wasn't, and include your `docs/<device>.md` port record.
