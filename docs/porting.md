# Port FuniOS to Your Device

FuniOS welcomes ports for **Vivo (FuntouchOS & OriginOS)**, **Samsung**, **Xiaomi**, **Google Pixel**, and other ARM64 Android devices.

## 1. Check Compatibility & Existing Ports First

Before starting from scratch, check **[iOSOnAnd](https://hackios.appaiproxy.com/)** to see if a phone with your same SoC or GPU already has a working port or reference repo.

| Factor | Best Experience | Possible (Research / Showcase) |
|---|---|---|
| **Virtualization** | Unlocked bootloader + **KVM (EL2)** | Locked bootloader + temp root (non-KVM `xnuhost` — expect ~7–10 FPS under heavy load) |
| **RAM** | **12 GB+** | 8 GB (`~7.4 GiB` usable; requires `ram=auto`, `ram-lock=1`, `ram-ondemand=1`) |
| **GPU** | Qualcomm Adreno (KGSL / Turnip) | ARM Mali (VirtIO-GPU Venus Vulkan 1.3; see `docs/vivo-v27.md`) |
| **Architecture** | ARM64 (`aarch64`), Android 13–15 | — |

## 2. Probe & Scaffold with FuniOS DevKit

```bash
# 1. Probe your connected rooted phone read-only
python devkit/funios-devkit.py probe --serial <ADB_SERIAL>

# 2. Scaffold isolated profile, port record, and devices.json entry
python devkit/funios-devkit.py scaffold \
  --vendor vivo --model x100 --codename V2309A --soc MT6989 --gpu Mali-G720 --os "OriginOS 5"

# 3. Validate your xnuhost.conf before booting
python devkit/funios-devkit.py check-boot-args tools/v27/saved/xnuhost-ios27.conf
```

## 3. Keep Changes Isolated

All device-specific config belongs in:
1. `devices.json`
2. `runtime/bridges/hw/host_device.rs`
3. `profiles/host-<vendor>-<model>-<soc>.toml`
4. `docs/<vendor>-<model>.md`

## 4. Build in GitHub Actions & Open a PR

Use `.github/workflows/build-v27-metal.yml` (`macos-26` Apple Silicon runner) for `gpuaddon` builds — no local Mac or high-end laptop required. Follow [CONTRIBUTING.md](../CONTRIBUTING.md) and report hardware-tested vs. untested areas honestly.
