---
name: funios-device-port
description: Probe an Android phone (Vivo FuntouchOS/OriginOS, Samsung, Xiaomi, Pixel, etc.) and add a clean, isolated device port to FuniOS without breaking existing targets.
---
# FuniOS Device Porting Skill

## Workflow
1. Read `AGENTS.md` and `docs/porting.md` first.
2. Probe before editing: push `templates/new-device/probe-device.sh` to `/data/local/tmp/` and run it read-only via root ADB.
3. Create isolated device files:
   - `profiles/host-<vendor>-<model>-<soc>.toml`
   - `HostDevice` row in `runtime/bridges/hw/host_device.rs`
   - entry in `devices.json` with honest `tested` flag
   - `docs/<vendor>-<model>.md`
4. Use `gpu=venus` for Mali Vulkan 1.3 devices, `gpu=auto` for Adreno, and `ram=auto`, `ram-lock=1`, `ram-ondemand=1`, `ram-giveback=1`, `ram-prefault=0`. Never disable `com.apple.bluetoothd`. Keep `boot-args` < 1024 bytes.
5. Verify via CI and/or hardware and report results honestly.
