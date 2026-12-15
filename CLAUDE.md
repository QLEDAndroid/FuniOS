# CLAUDE.md  EFuniOS (`FuniOS`)

Read and follow [AGENTS.md](AGENTS.md) first  Eit holds the non-negotiable safety rules, multi-vendor isolation rules, DevKit commands, ADB PowerShell rules, and build/CI workflow.

Key references:
- [README.md](README.md)  Eproject overview, supported devices, DevKit, and open problems
- [devkit/funios-devkit.py](devkit/funios-devkit.py)  Eprobe, scaffold, `boot-args` validator, and iOSOnAnd exporter
- [docs/porting.md](docs/porting.md)  Estep-by-step new device porting guide
- [docs/vivo-v27.md](docs/vivo-v27.md)  Ereference Vivo V27 5G (`MT6886` / Mali-G610) hardware port record
- [docs/iosonand-vivo-v27.md](docs/iosonand-vivo-v27.md)  EiOSOnAnd (`https://hackios.appaiproxy.com`) compatibility sheet
- [docs/agent-starter-prompt.md](docs/agent-starter-prompt.md)  Estarter prompts for coding agents
- `.agents/skills/`  E3 lean FuniOS skills (`funios-device-port`, `funios-adb-test-loop`, `funios-iosonand-tracker`)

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
