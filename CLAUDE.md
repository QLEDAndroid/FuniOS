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

This port's per-phone status is on the iOSOnAnd tracker: https://hackios.appaiproxy.com/device/vivo-v27-5g — repo `QLEDAndroid/FuniOS`, phone `vivo-v27-5g` (Vivo V27 5G, `V2231`).

Follow the `iosonand-tracker` skill (`.claude/skills/iosonand-tracker/SKILL.md`; latest at https://hackios.appaiproxy.com/SKILL.md):
- keep `cli.mjs` outside the repo (`~/.local/share/iosonand/cli.mjs`) and read/verify its sha256 before running; sign in only with the `gh` gist proof (`login`) or a `TRACKER_TOKEN` env key, never `login --token`;
- the maintainer chose tracker updates and release posts = `ask` (`~/.config/iosonand/agent-prefs.json`); always ask before any image or video upload, even with `auto`;
- honesty rules: only claim what a real hardware log, capture or pushed doc shows; unproven stays `unknown`; a fork's own claim stays `fork-claim` (only an admin sets `reproduced`/`merged`); a release changes no area state by itself;
- no personal data (email, real name, serial, IMEI, account, location), no Apple/vendor files or IPSWs, and no tokens, `.env` or `cli.mjs` in any tracked file, commit, log, issue or PR.
