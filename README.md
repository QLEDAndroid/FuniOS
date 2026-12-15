# FuniOS

**FuniOS** is an open-source fork of [OneiOS](https://github.com/akshaynexus/OneiOS) focused on running real **iOS 27** on **Vivo devices running FuntouchOS** (and **OriginOS**, untested), while maintaining full multi-vendor support for **Samsung, Xiaomi, Google, and other Android devices** — in the open community spirit of [hackiosx.dev](https://hackiosx.dev/).

> **Research project — not a daily driver.** There are no cellular calls, no Apple ID / App Store sign-in, and iOS security mitigations are disabled or stubbed. On locked-bootloader phones without KVM, performance is bounded by user-mode `mmap` emulation. **No Apple binaries, IPSWs, or firmware files are distributed in this repository.**

---

## Supported & Target Devices

FuniOS keeps upstream OneiOS's device-table architecture (`devices.json`, `runtime/bridges/hw/host_device.rs`, `profiles/`) so anyone can port and contribute their own Android phone without forking the whole stack.

| Vendor / OS | Device | SoC / GPU | Bootloader / Mode | Status | Port Record |
|---|---|---|---|---|---|
| **Vivo (FuntouchOS 15)** | **Vivo V27 5G (`V2231`)** | MediaTek Dimensity 7200 (`MT6886`) / Mali-G610 MC4 | Locked (temp root, non-KVM) | **Tested — boots iOS 27.0.1** (GPU, Wi-Fi, audio, haptics, touch, VP9 decode, Safari) | [docs/vivo-v27.md](docs/vivo-v27.md) |
| **Vivo (OriginOS)** | Community targets (X-series, iQOO, V-series) | Dimensity / Snapdragon | Unlocked KVM or temp root | **Untested — PRs welcome** | [docs/porting.md](docs/porting.md) |
| **Samsung (One UI)** | Galaxy S24 Ultra, S25 / S25+ / S25 Ultra, A56 | Snapdragon 8 Gen 3 / 8 Elite, Exynos 1580 | Inherited from OneiOS | Inherited (`devices.json`) | `docs/` |
| **Xiaomi / Other Android** | Community targets (Snapdragon & MediaTek) | Adreno / Mali | Unlocked KVM or non-KVM | **PRs welcome** | [docs/porting.md](docs/porting.md) |

See [devices.json](devices.json) for the full machine-readable device list.

---

## Documentation & Starter Kit

- **[Vivo V27 5G Port Record](docs/vivo-v27.md)** — Verified hardware status, working config (`tools/v27/saved/`), Mali-G610 findings, and honest non-KVM benchmarks.
- **[Port FuniOS to Your Device](docs/porting.md)** — Step-by-step guide to probing and porting Vivo (FuntouchOS / OriginOS), Samsung, Xiaomi, or other Android devices.
- **[AI Agent Starter Prompts](docs/agent-starter-prompt.md)** — Ready-to-paste prompts for Codex CLI, Claude Code, Antigravity, Gemini CLI, and Cursor (plus reusable skills in `.agents/skills/` and templates in `templates/new-device/`).
- **[Contributing Guide](CONTRIBUTING.md)** — PR rules, CI checks, and how to submit a device port.
- **[Credits](CREDITS.md)** — Upstream OneiOS and community contributors.

---

## Open Problems (Help Wanted!)

1. **Mali-G610 small-glyph striping & missing icons:** Small 16–58 px textures (Settings row icons, YouTube wordmark, small Safari glyphs) show horizontal row-stride striping; `iconservicesagent` hits `_asgDownH` / `_asgDownV` (`EntryNotFound`).
2. **Camera & MediaTek Sensors:** Bridging `oneios-camera` (`H9ISP.mediacapture`) and MediaTek `ISensors` AIDL / `ASensorManager` (auto-rotation, ALS, proximity).
3. **OriginOS & unlocked-bootloader Vivo devices:** Testing FuniOS on Vivo/iQOO devices with OriginOS or KVM-capable kernels.
4. **Non-KVM overhead:** Reducing user-mode `mmap` / trap overhead (`[xnuhost-tasks]`) on locked-bootloader devices.

---

## Credits & Legal

FuniOS is a community fork of **[OneiOS](https://github.com/akshaynexus/OneiOS)** (MIT License). All upstream credits are preserved in [CREDITS.md](CREDITS.md) and [LICENSE](LICENSE).

FuniOS is not affiliated with Apple Inc. or vivo Mobile Communication Co., Ltd. iOS is Apple's software and is **not** distributed in this repository.
