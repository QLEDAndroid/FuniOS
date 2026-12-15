# AI Agent Starter Prompts for FuniOS (`FuniOS-Vivo-V27`)

Copy and paste any of these prompts into **Codex CLI, Claude Code, Antigravity, Gemini CLI, or Cursor** inside your cloned FuniOS repository.

---

## Prompt 1: Port FuniOS to a New Android Device

```text
You are helping me port FuniOS (open-source fork of OneiOS) to my Android device.

First, read AGENTS.md, docs/porting.md, and .agents/skills/funios-device-port/SKILL.md.
Also check https://hackios.appaiproxy.com (iOSOnAnd) for reference ports sharing my SoC/GPU.

My device info:
- Brand / Model: <e.g., Vivo X100 / iQOO 12 / Xiaomi 14 / Galaxy S24>
- OS / Android version: <e.g., OriginOS 5 / FuntouchOS 15 / HyperOS 2 / One UI 7>
- SoC / GPU: <e.g., Dimensity 9300 / Snapdragon 8 Gen 3>
- Bootloader / Root / KVM: <e.g., Unlocked + KVM / Locked + temporary root>
- ADB serial (if connected): <run `adb devices`>

Step 1: Do NOT guess device paths or panel modes. Run `python devkit/funios-devkit.py probe --serial <ADB_SERIAL>` read-only on my phone.
Step 2: Run `python devkit/funios-devkit.py scaffold ...` and fill in verified hardware facts in `profiles/`, `devices.json`, `runtime/bridges/hw/host_device.rs`, and `docs/<vendor>-<model>.md`.
Step 3: Validate config with `python devkit/funios-devkit.py check-boot-args <conf>`. Keep all edits isolated to my device and report honestly what is verified vs. unknown.
```

---

## Prompt 2: Fix a Known Subsystem Bug (GPU / Icons / Camera / Sensors)

```text
Read AGENTS.md and docs/vivo-v27.md first.

I want to work on this open FuniOS problem:
<pick one: Mali-G610 small-glyph horizontal striping | iconservicesagent _asgDownH/_asgDownV | Camera H9ISP bridge | MediaTek ISensors AIDL bridge | OriginOS takeover support>

Rules:
- Inspect the actual code and logs before proposing a patch.
- Build Metal/guest changes in GitHub Actions (`.github/workflows/build-v27-metal.yml` on `macos-26`), not locally on a low-end PC.
- Give me one focused root-cause fix at a time and verify it with telemetry or visual proof before moving on.
```

---

## Prompt 3: Safe On-Device ADB Boot & iOSOnAnd Status Update

```text
Read AGENTS.md, .agents/skills/funios-adb-test-loop/SKILL.md, and .agents/skills/funios-iosonand-tracker/SKILL.md.

Run a safe, zero-flash FuniOS boot and telemetry check on my connected Android phone (`<ADB_SERIAL>`), validate config with `python devkit/funios-devkit.py check-boot-args`, and update `docs/iosonand-<device>.md` strictly from verified logs (never claiming unproven areas).
```
