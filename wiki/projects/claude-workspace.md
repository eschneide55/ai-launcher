---
type: project
aliases: [launcher, hotkey, sync, GitHub, repo, settings, accounts, plans, second computer, tray]
updated: 2026-12-31
---
# AI Launcher and the workspace
How the AIs are set up here: this repo (`~\Claude`, private), the wiki in it, and the AI Launcher (`app/`) that starts sessions and syncs everything.

## Layout
- `app/`: the launcher, the sync, the memory `brain`, the project list (`projects.json`). What each file does: [README](../../README.md).
- `wiki/`: what the AIs write down. [Overview](../overview.md) is about the user; how the wiki is kept: [Wiki maintenance](../MAINTENANCE.md).
- `raw/`: chats of all AIs (own repo `ai-chats`) and documents the user collects. Never edited.
- Project folders such as `General/`: where sessions start and where their files live.

## Decisions

## Open
- Fill in the [overview](../overview.md): tell any AI about yourself and what you are working on, and ask it to write that down.
- Add your projects in the launcher (*New project*).
