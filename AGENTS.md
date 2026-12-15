# FuniOS (`FuniOS`)  EAI Agent Working Rules

FuniOS is an open-source fork of OneiOS focused on Vivo (FuntouchOS / OriginOS) devices while maintaining multi-vendor support for Samsung, Xiaomi, Google, and other ARM64 Android phones.

## Non-Negotiable Safety Rules
1. **Zero flash / zero partition writes** by default. Stage all runtime, config, and image files under `/data/local/tmp/oneios/` and `/data/local/tmp/staging/`.
2. **Never commit Apple binaries or large dumps** (no IPSWs, `kernel.kc`, kexts, `.img`, `.tar.zst`, or raw device logs).
3. **Never break other vendors:** All device-specific knobs live in `devices.json`, `profiles/`, and `runtime/bridges/hw/host_device.rs`  Enever hardcode device hacks into shared bridges.
4. **FuntouchOS / Android host safety:** Never kill `hwservicemanager`, never use `cgroup.freeze` on OEM UI UIDs, and always restore thermal policies and ringer state in cleanup traps.
5. **Never disable `com.apple.bluetoothd`** in iOS `disabled.plist`  E`audiomxd`'s `BTAudioHALPlugin` will poll `launchd` ~500 E,900x/s and pin `launchd[1]` at 100% CPU.
6. **Honest reporting (iOSOnAnd rules):** Only claim `works` when proven by real hardware logs/captures; keep anything unproven as `unknown`; never gloss over stutter, freezes, or non-KVM limits.

## DevKit, Build & Device Workflow
- **FuniOS DevKit:** Use `python devkit/funios-devkit.py` (`probe`, `scaffold`, `check-boot-args`, `iosonand-export`).
- **Heavy builds (Metal / `gpuaddon`, Rust, NDK):** Offload to GitHub Actions (`.github/workflows/build-v27-metal.yml` uses `macos-26` Apple Silicon). Do not require local Rust/Xcode/NDK installs on low-end contributor PCs.
- **Root ADB from Windows PowerShell:** Always write pure-LF `.sh` scripts, `adb push` them to `/data/local/tmp/`, and run via `adb shell "su -c 'sh /data/local/tmp/x.sh && rm -f /data/local/tmp/x.sh'"`.
- **Memory & `boot-args` rule:** Prefer `ram=auto`, `ram-lock=1`, `ram-ondemand=1`, `ram-giveback=1`, `ram-prefault=0`. Validate with `python devkit/funios-devkit.py check-boot-args <conf>` so `boot-args` stays `< 1024` bytes.

## Bundled Skills & Tracker Integration
- Lean repo skills (3 total):
  - `.agents/skills/funios-device-port/SKILL.md`
  - `.agents/skills/funios-adb-test-loop/SKILL.md`
  - `.agents/skills/funios-iosonand-tracker/SKILL.md` (compatible with `https://hackios.appaiproxy.com/SKILL.md`)
- Starter prompts: `docs/agent-starter-prompt.md`
- New device templates: `templates/new-device/`

## iOSOnAnd tracker

This port's per-phone status is on the iOSOnAnd tracker: https://hackios.appaiproxy.com/device/vivo-v27-5g - repo `QLEDAndroid/FuniOS`, phone `vivo-v27-5g` (Vivo V27 5G, `V2231`).

Follow the `iosonand-tracker` skill (`.claude/skills/iosonand-tracker/SKILL.md`; latest at https://hackios.appaiproxy.com/SKILL.md):
- CLI: `TRACKER_URL=https://hackios.appaiproxy.com node ~/.local/share/iosonand/cli.mjs`
- Sign-in: `login` (gh gist proof) or a `TRACKER_TOKEN` env key; never `login --token`, never paste a token in chat, never write a key into a tracked file or log
- Preferences in `~/.config/iosonand/agent-prefs.json`: `ask` (confirm with me once)
- Read first: `<CLI> status-get --device vivo-v27-5g` and `<CLI> areas`
- Record after a phone boot: `<CLI> status-set vivo-v27-5g <area> works|in-progress|broken --detail "<phone model, build, date, log line>" --source "<public commit, doc or issue URL>" --os ios --version "iOS 27.0.1 (24A446)"`
- GPU acceleration & issues: `<CLI> gpu-set vivo-v27-5g ...` and `<CLI> gpu-issue-add vivo-v27-5g ...`
- Media rule: always ask and show the exact file and caption before any `--photo`, `media-upload`, or `update` with files, even if updates are `auto`
- Honesty & privacy: no personal data, vendor files, or keys in git; only claim what a log, capture, or pushed doc shows; unproven stays `unknown`
- Offline fallback: `<CLI> queue status-set ...` then `<CLI> flush` later
