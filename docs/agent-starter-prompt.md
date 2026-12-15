# AI Agent Starter Prompts for FuniOS

Copy and paste any of these prompts into **Codex CLI, Claude Code, Antigravity, Gemini CLI, or Cursor** inside your cloned FuniOS repository.

---

## Prompt 1: Port FuniOS to a New Android Device

```text
You are helping me port FuniOS (open-source fork of OneiOS) to my Android device.

First, read AGENTS.md, docs/porting.md, and .agents/skills/funios-device-port/SKILL.md.

My device info:
- Brand / Model: <e.g., Vivo X100 / iQOO 12 / Xiaomi 14 / Galaxy S24>
- OS / Android version: <e.g., OriginOS 5 / FuntouchOS 15 / HyperOS 2 / One UI 7>
- SoC / GPU: <e.g., Dimensity 9300 / Snapdragon 8 Gen 3>
- Bootloader / Root / KVM: <e.g., Unlocked + KVM / Locked + temporary root>
- ADB serial (if connected): <run `adb devices`>

Step 1: Do NOT guess device paths or panel modes. Push and run `templates/new-device/probe-device.sh` read-only on my phone to collect verified hardware facts.
Step 2: Based strictly on the probe output, create:
  - `profiles/host-<vendor>-<model>-<soc>.toml` (from `templates/new-device/host-vendor-model-soc.toml`)
  - a matching device entry in `devices.json` and `runtime/bridges/hw/host_device.rs`
  - `docs/<vendor>-<model>.md` (from `templates/new-device/device-port-record.md`)
Step 3: Keep all edits isolated to my device so Vivo V27, Samsung, and other devices stay untouched. Report honestly what is verified vs. untested.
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

## Prompt 3: Safe On-Device ADB Boot & Telemetry Loop

```text
Read AGENTS.md and .agents/skills/funios-adb-test-loop/SKILL.md.

Run a safe, zero-flash FuniOS boot and telemetry check on my connected Android phone (`<ADB_SERIAL>`):
- Use pure-LF `.sh` scripts pushed to `/data/local/tmp/` and executed via `su -c 'sh /data/local/tmp/x.sh && rm -f /data/local/tmp/x.sh'`.
- Verify `xnuhost I memory:`, `xnuhost I perf:`, `xnuhost I frame:`, `oneios-cpu:`, `oneios-kill:`, CPU clocks, and `dumpsys thermalservice` SKIN temperature.
- Report real-world bottlenecks honestly without sugarcoating.
```
