# Contributing to FuniOS

PRs are welcome - especially **new device ports** (Vivo FuntouchOS, Vivo OriginOS, Samsung, Xiaomi, Pixel, etc.) and fixes for Mali-G610 / GPU / Camera / Sensors.

## How to Submit a PR

1. Fork this repository and create a focused branch from `main` (one device port or one bug fix per PR).
2. Stage only your intended files (`git add <paths>`), never commit build outputs, logs, IPSWs, `kernel.kc`, or raw dumps.
3. Update documentation in the same PR (for a new device: `devices.json`, `profiles/`, `runtime/bridges/hw/host_device.rs`, and `docs/<device>.md` - see [docs/porting.md](docs/porting.md)).
4. Be honest about testing: state clearly what ran on real hardware, what ran in CI, and what is still untested.
5. Keep device-specific quirks isolated to your device profile so Samsung, Vivo, Xiaomi, and other targets never regress each other.

## Hard Rules

- **No Apple software or binaries in git** (no IPSWs, kernelcaches, kexts, `kernel.kc`, or APFS images).
- **No destructive device flashes** required by default - prefer zero-flash `/data/local/tmp/` staging where possible.
- **Credit upstream & community work** in [CREDITS.md](CREDITS.md).
