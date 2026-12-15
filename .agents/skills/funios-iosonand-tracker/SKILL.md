---
name: funios-iosonand-tracker
description: Query reference ports on iOSOnAnd (https://hackios.appaiproxy.com) and prepare or publish honest, evidence-backed FuniOS device status updates.
---
# FuniOS iOSOnAnd Tracker Skill

Canonical tracker & upstream skill: `https://hackios.appaiproxy.com/` (`https://hackios.appaiproxy.com/SKILL.md`, OpenAPI 3.1 at `/api/openapi.json`).

## Rules
1. **Honesty first:** Only mark an area `works` when backed by a pushed commit, doc (`docs/<device>.md`), or real hardware log. Leave anything unproven as `unknown`.
2. **Keep tracker CLI outside the repo:** Store `cli.mjs` in `~/.local/share/iosonand/` (Node 18+) and preferences in `~/.config/iosonand/agent-prefs.json`. Never commit API keys, tokens, personal data, or Apple files.
3. **Auth & media safety:** Sign in via GitHub gist proof (`node cli.mjs login`), never `login --token`. Always ask the user before uploading any screenshot or video.
4. **Local export:** Use `python devkit/funios-devkit.py iosonand-export --device <slug>` and keep `docs/iosonand-<device>.md` in sync with each verified boot.
