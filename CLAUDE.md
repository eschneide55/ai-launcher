# Workspace: rules for every AI

`~\Claude` holds everything the user works on with AIs (Claude, Codex, agy, DeepSeek). The **AI Launcher** (`app/`)
starts the sessions, syncs this folder between computers through GitHub, and keeps one memory for all of them. These
rules apply in every project folder below. (`AGENTS.md` is a copy of this file for the other AIs; change this one.)

## The memory
| Layer | Where | Rule |
|---|---|---|
| Raw | `raw/chats` (chats of all AIs), `raw/sources` (what the user collects) | Never edit, move or delete. Never open a file in `raw/chats`: it is large. |
| Wiki | `wiki/` | The written-up knowledge, kept by the AIs. One page per subject, linked. |
| Index | `.brain/` (this computer only) | Made from the two above by `brain`. Not to be edited. |

**Look up** with the command `brain` (on the path in sessions from the launcher; else `~\Claude\app\bin\brain`):
- `brain search "words"` finds parts of pages and chats in a few lines; `--project "<name>"`, `--kind wiki|chat|project`.
- `brain read <ref>` shows one part (`w:topics/printer#2`), a page, or a chat in short (`c:7e5f3620`).
- `brain chats`, `brain related <ref or project>`. Search first; read a whole page only when you will change it.

**Write down**, in the same session, what was learned or decided:
- The project's page (`wiki/projects/`): status, open items, decisions with date and who decided ("user decided",
  "proposed, not confirmed"). Reusable facts go to `wiki/topics/` or `wiki/entities/`.
- Correct what is no longer true instead of adding a second version. Facts that go stale (prices, versions) carry their
  date and source; guesses say so. Short and plain.
- Page form: front matter with `type`, `aliases` (`[other words]` somebody may search for, in every language you use), `updated`,
  `sources` (a chat as `raw/chats/<project>/<first 8 characters>`), then
  `# Title`, a one-line summary, and `##` sections, each about one thing (a search shows one section). Relative Markdown
  links. File names lowercase with `-`. A new page gets a line in `wiki/index.md`. Open items of a project stand under `## Open`.
- `brain log "update | title" "one or two sentences"` adds to `wiki/log.md`; do not open that file for it.
- No notes files in project folders, and no other memory (such as Claude's auto-memory): the next AI would not see it.
- Ingesting sources, cleaning up and the full conventions: [wiki/MAINTENANCE.md](wiki/MAINTENANCE.md), only when needed.

## Folders
- Project folders (`General/`, ...) hold work products. Their `CLAUDE.md` holds only purpose, rules and a link to the wiki page.
- Files over 95 MB stay on one computer.

## Syncing
`app\Sync.ps1` commits, pulls and pushes everything here every 5 minutes and around each session. Don't commit, pull or
push by hand unless asked; never rewrite history. **Never put secrets (passwords, tokens, keys) in any file here.**
