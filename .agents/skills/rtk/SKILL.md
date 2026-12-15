---
name: rtk
description: Token-efficient CLI proxy (rtk) and Antigravity PreToolUse hook that condenses verbose shell, git, test, and build output before it enters agent context.
---

# RTK (Rust Token Killer)

`rtk` (`1.3.0`) condenses noisy shell output while preserving signals and exit codes.

## Active Project Integration
- Plugin manifest: `.agents/plugins/rtk/plugin.json`
- Hook (`PreToolUse -> rtk hook antigravity`): `.agents/plugins/rtk/hooks.json`
- Awareness rule: `.agents/plugins/rtk/rules/AGENTS.md`

## Usage
- Shell commands run through the Antigravity hook are automatically condensed when matched.
- Invoke directly via `rtk <cmd>` (e.g., `rtk git status`, `rtk git diff`, `rtk cargo test`, `rtk gh run list`).
- Use `rtk gain` to inspect token savings, or `rtk bypass <cmd>` only when condensed output is unusable, empty, or contradicts the exit code.
