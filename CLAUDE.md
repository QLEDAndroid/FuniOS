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
