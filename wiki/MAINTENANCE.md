---
type: topic
aliases: [clean up, page rules, ingest, lint, sources]
updated: 2026-12-31
---
# Wiki maintenance
How the wiki is organised, and how to ingest and clean up. Only needed for that work; the daily rules are in [CLAUDE.md](../CLAUDE.md).

## Layout
- `index.md`: catalog of every page, one line each, by section. `overview.md`: who the user is, what is going on now, what waits on the user.
- `projects/` one page per project; `topics/` concepts, how-tos and answers worth keeping; `entities/` devices, products, places, people;
  `sources/` one page per ingested source.
- `log.md`: the latest entries; older ones are moved to `log-archive/<month>.md` by `brain tidy --fix`.
- `aliases` in the front matter: 5 to 15 words for the subject that are not on the page already (everyday words, product names, other languages).
  The search finds words, not meanings, so this line is what makes a page easy to find. `brain tidy` lists pages without one.
- Split a page that passes about 300 lines. When a new source contradicts a page, update it and note what changed and why.

## Raw layer
- `raw/chats/<project>/`: compact copies of the chats (own private repo `ai-chats`). The originals stay on the computer where a chat ran.
- `raw/sources/`: articles, PDFs, images, exports. Name them `YYYY-MM-DD-short-title.ext`; link large or licensed material instead.

## Ingest (a new file in raw/sources, or chats that `brain tidy` lists as not written up)
1. Read the source; a chat with `brain read c:<id>`, then single parts where needed.
2. If the user is there, say the main takeaways in a few lines and ask what matters before writing much.
3. Update the pages it touches, with the source in their front matter; make a page for a new subject worth one.
4. Update `index.md` and `overview.md` if they changed, then `brain log "ingest | title" "..."`.

## Lint (when asked; the launcher's Settings > Clean up the memory starts it)
`brain tidy` lists broken links, pages missing from the index, long or stale pages, projects without a page and chats not written up. Besides
these look for contradictions, two pages on one subject, and empty sections. Fix what is clear, list the rest for the user.
