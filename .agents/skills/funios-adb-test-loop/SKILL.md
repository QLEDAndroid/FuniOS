---
name: funios-adb-test-loop
description: Safe zero-flash root ADB deploy, clean restart, telemetry diagnosis, and stock Android cleanup loop for FuniOS on Windows PowerShell.
---
# FuniOS Safe ADB Test Loop

## Rules
1. LF `.sh` files only: write scripts with `\n` (UTF-8 no BOM), `adb push` to `/data/local/tmp/x.sh`, and run via `adb shell "su -c 'sh /data/local/tmp/x.sh && rm -f /data/local/tmp/x.sh'"`.
2. Clean restart: `SIGTERM` `run-ios27.sh` and `xnuhost`, wait up to 10 s for exit, `SIGKILL` stragglers, sleep 2 s, then launch with `setsid`.
3. Always inspect `xnuhost I placed:`, `xnuhost [IE] memory:`, `oneios-mem: jetsam`, `xnuhost I perf:`, `xnuhost I frame:`, `oneios-cpu:`, `oneios-kill:`, CPU clocks, and `dumpsys thermalservice` SKIN temp (unplugged when benchmarking).
4. Clean exit: restore OEM thermal policies (`thermal_policy_03 0`) and `mode_ringer 2`.
