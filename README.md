# AI Launcher

A small Windows app for people who work with several AIs. It keeps your projects in one window, starts sessions with **Claude Code**, **Codex**, **agy** (Google
Antigravity) or **DeepSeek**, and gives all of them one shared memory: a wiki of plain text files that the AIs write themselves, with a fast search over it and
over every old chat. Everything stays in step between your computers through a **private** GitHub repo of yours.

![The launcher](pictures/projects.png)

| | |
|---|---|
| ![Knowledge](pictures/knowledge.png) | ![Auto](pictures/auto.png) |

## What it does
- **Same as last time**: every project remembers its AI, model and account. One click goes on; the arrow beside it takes another one. Another AI gets a record
  of the chat (summary, requests, changed files, last messages) and goes on from there.
- **Tells you when a chat is done** or needs you, and marks it until you have looked.
- **Several accounts and plans per AI**, with what is left of each. When one is full, sessions go on with another: same AI, same model.
- **Auto** (Ctrl+Alt+J): say or type what you want; it picks project, AI, model and skills, says what it will do, and does it.
- **Ask several**: one question to several AIs, the answers side by side.
- **Knowledge**: all notes as a web, or one topic. **Skills**: a small library of hand-checked know-how that every AI can use.
- **Drop files** on a project to hand them to a session. **Usage** per project.

## What you need
- Windows 11, and a GitHub account (free).
- At least one of: a Claude plan, a ChatGPT plan (Codex), a Google account (agy), a DeepSeek key.
- The setup installs what is missing: Git, GitHub CLI, Node, and the AIs you choose.

## Set up
> [!WARNING]
> **Do not fork this repo to use it.** A fork is public, and the app sends your notes and chats to the repo it lives in. The setup makes a private repo for you.
> As a second lock, the sync sends nothing while the repo is public.

1. Download [`app/Setup-AI-Launcher.cmd`](app/Setup-AI-Launcher.cmd) (open it, then *Download raw file*) and double-click it.
2. It signs you in to GitHub, makes two private repos in your account (`ai-projects` with this app and your notes, `ai-chats` with your chats), puts everything into
   `C:\Users\<you>\Claude`, and adds **AI Launcher** to the desktop.
3. On another computer, start the same file again: it finds your repos and downloads them.

`Setup-AI-Launcher.cmd check` only says what is there and what is missing.

## How it is built
| Part | What |
|---|---|
| `app/Claude-Launcher.ps1`, `Page.ps1`, `Glass.ps1`, `GlassWindow.cs`, `ui/` | the window: PowerShell and a page in WebView2, compiled on your computer at the first start |
| `app/Session.ps1` | one session in a terminal tab: sync, start of the AI, sync |
| `app/brain/` | the memory: SQLite full-text index over wiki and chats, command `brain`. No AI and no cloud needed for it |
| `app/Accounts.ps1`, `accounts.mjs`, `Plan-Full.ps1` | accounts, plans, and changing them when one is full |
| `app/Auto.ps1`, `auto.mjs`, `ask.mjs`, `usage.mjs`, `Know.ps1`, `Watch.ps1` | Auto, Ask several, usage, Knowledge and Skills, notifications |
| `app/Sync.ps1`, `Sync-Task.ps1`, `ChatMirror.ps1` | syncing, also in the background every 5 minutes; chats go up without images and long tool outputs |
| `CLAUDE.md`, `wiki/` | the rules every AI follows for the memory, and the empty wiki |

The code speaks of a folder `HQ` in some places: an optional repo of its own for a company of agents. Without it nothing happens there.

Tests (made-up data, no real account or chat is touched): `node app\tests\brain.mjs`, `node app\tests\helpers.mjs`, and with `powershell -STA -File`:
`app\tests\glass.ps1`, `session.ps1`, `accounts.ps1`, `launcher.ps1`, `sync-agents.ps1`.

## Good to know
- It was made for one person's computers and is shared as it is. Some things rest on parts of Claude Code, Codex and agy that are not documented and can change.
- Speech for Auto needs a recogniser on this computer that is not part of this repo; without it, type.
- Your sign-ins stay where the AIs keep them. The launcher sees no password; a DeepSeek key is sealed by Windows for your user.

## Licence
None chosen yet: you can read the code, but the usual copyright applies. The parts below have their own licences.

## Not by me
[Inter](https://rsms.me/inter/) (SIL Open Font License), Microsoft's WebView2 SDK, the skill *Design an interface* by Anthropic (Apache 2.0), and parts of two skills from
[obra/superpowers](https://github.com/obra/superpowers) (MIT); the licences are beside them. The idea of the wiki is from Andrej Karpathy's
[LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f). Built with Claude Code.
