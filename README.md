# FuniOS (`FuniOS`)

**FuniOS** is an open-source fork of [OneiOS](https://github.com/akshaynexus/OneiOS) focused on running real **iOS 27** on **Vivo devices running FuntouchOS** (and **OriginOS**, untested), while maintaining full multi-vendor support for **Samsung, Xiaomi, Google, and other Android devices**  Ebuilt in the open community spirit of [hackiosx.dev](https://hackiosx.dev/) and tracked with [iOSOnAnd](https://hackios.appaiproxy.com/).

> **Research project  Enot a daily driver.** There are no cellular calls, no Apple ID / App Store sign-in, and iOS security mitigations are disabled or stubbed. On locked-bootloader phones without KVM, performance is bounded by user-mode `mmap` emulation. **No Apple binaries, IPSWs, or firmware files are distributed in this repository.**

---

## Supported & Target Devices

FuniOS keeps upstream OneiOS's device-table architecture (`devices.json`, `runtime/bridges/hw/host_device.rs`, `profiles/`) so anyone can port and contribute their own Android phone without forking the whole stack.

| Vendor / OS | Device | SoC / GPU | Bootloader / Mode | Status | Port Record |
|---|---|---|---|---|---|
| **Vivo (FuntouchOS 15)** | **Vivo V27 5G (`V2231`)** | MediaTek Dimensity 7200 (`MT6886`) / Mali-G610 MC4 | Locked (temp root, non-KVM) | **Tested  Eboots iOS 27.0.1** (GPU, Wi-Fi, audio, haptics, touch, VP9 decode, Safari) | [docs/vivo-v27.md](docs/vivo-v27.md) · [iOSOnAnd sheet](docs/iosonand-vivo-v27.md) |
| **Vivo (OriginOS)** | Community targets (X-series, iQOO, V-series) | Dimensity / Snapdragon | Unlocked KVM or temp root | **Untested  EPRs welcome** | [docs/porting.md](docs/porting.md) |
| **Samsung (One UI)** | Galaxy S24 Ultra, S25 / S25+ / S25 Ultra, A56 | Snapdragon 8 Gen 3 / 8 Elite, Exynos 1580 | Inherited from OneiOS | Inherited (`devices.json`) | `docs/` |
| **Xiaomi / Other Android** | Community targets (Snapdragon & MediaTek) | Adreno / Mali | Unlocked KVM or non-KVM | **PRs welcome** | [docs/porting.md](docs/porting.md) |

See [devices.json](devices.json) for the full machine-readable device list and [iOSOnAnd](https://hackios.appaiproxy.com/) for cross-project iOS-on-Android compatibility.

---

## FuniOS DevKit & Starter Kit

- **[FuniOS DevKit](devkit/funios-devkit.py)**  EZero-dependency Python CLI to probe phones (`probe`), scaffold new devices (`scaffold`), validate `xnuhost.conf` against the 1024-byte `boot-args` limit (`check-boot-args`), and export [iOSOnAnd](https://hackios.appaiproxy.com/) tracker payloads (`iosonand-export`).
- **[Vivo V27 5G Port Record](docs/vivo-v27.md)**  EVerified hardware status, working config (`tools/v27/saved/`), Mali-G610 findings, and honest non-KVM benchmarks.
- **[Vivo V27 5G iOSOnAnd Compatibility Sheet](docs/iosonand-vivo-v27.md)**  EArea-by-area status tracked live at `https://hackios.appaiproxy.com/device/vivo-v27-5g` (repo `QLEDAndroid/FuniOS`).
- **[Port FuniOS to Your Device](docs/porting.md)**  EStep-by-step guide for Vivo (FuntouchOS / OriginOS), Samsung, Xiaomi, and other Android phones.
- **[AI Agent Starter Prompts](docs/agent-starter-prompt.md)**  EReady-to-paste prompts for Codex CLI, Claude Code, Antigravity, Gemini CLI, and Cursor, backed by 3 lean skills in `.agents/skills/` and templates in `templates/new-device/`.
- **[Contributing Guide](CONTRIBUTING.md)** & **[Credits](CREDITS.md)**

---

## Open Problems (Help Wanted!)

1. **Mali-G610 small-glyph striping & missing icons:** Small 16 E8 px textures (Settings row icons, YouTube wordmark, small Safari glyphs) show horizontal row-stride striping; `iconservicesagent` hits `_asgDownH` / `_asgDownV` (`EntryNotFound`).
2. **Camera & MediaTek Sensors:** Bridging `oneios-camera` (`H9ISP.mediacapture`) and MediaTek `ISensors` AIDL / `ASensorManager` (auto-rotation, ALS, proximity).
3. **OriginOS & unlocked-bootloader Vivo devices:** Testing FuniOS on Vivo/iQOO devices with OriginOS or KVM-capable kernels.
4. **Non-KVM overhead:** Reducing user-mode `mmap` / trap overhead (`[xnuhost-tasks]`) on locked-bootloader devices.

---

## Credits & Legal

FuniOS (`FuniOS`) is a community fork of **[OneiOS](https://github.com/akshaynexus/OneiOS)** (MIT License). All upstream credits are preserved in [CREDITS.md](CREDITS.md) and [LICENSE](LICENSE).

FuniOS is not affiliated with Apple Inc. or vivo Mobile Communication Co., Ltd. iOS is Apple's software and is **not** distributed in this repository.
