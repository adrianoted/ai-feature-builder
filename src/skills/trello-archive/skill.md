---
name: trello-archive
description: Archive completed Trello cards from the {{trello_board}} board by theme — reads every card in the Done list, groups the similar ones, creates one archive list per group, moves the cards into it, then archives each list so the cards disappear from the board. Use when the user says "archive the done cards", "clean up Done", or invokes "/{{prefix}}trello-archive".
argument-hint: "[optional source list name, default 'Done']"
groups: ["trello"]
---

# Archive completed Trello cards by theme

Take the cards sitting in the **Done** list, **group the similar ones**, and tuck each group into its own list which is then **archived** — so the finished work disappears from the active board but stays grouped and recoverable in Trello's archive.

This is a bulk, outward, board-mutating action. **Always show the proposed grouping and get explicit confirmation before creating, moving, or archiving anything.**

## Golden rules

- **No code navigation.** Grouping is decided from the card titles/descriptions only. Never read source files, grep, or trace code. If a card's theme is unclear, ask the user.
- **One list per group.** Each cluster of similar cards becomes one new list named `<theme>`, then that list is archived.
- **List/content stays English** (the board is English). The conversation stays in the user's language.
- **Confirm before mutating.** Nothing is created, moved, or archived until the user approves the plan.
- **Resolve IDs dynamically** — never hardcode list, card, or board IDs; they change.
- **Never rely on the MCP's default board.** The Trello MCP persists an active board in `~/.trello-mcp/config.json`, which is global to the machine and shared by every project. Resolve `{{trello_board}}` to an id yourself (Step 0) and pass that `boardId` on every call. Never call `mcp__trello__set_active_board` — it would silently redirect other projects, and this skill archives in bulk.

## Naming format

- **Archive list name**: `<theme>` — a short English label for the group (e.g. `Auth & Security`, `Search & Filters`, `Docs`).
- **Misc group**: cards that fit no clear theme go into `Misc`.

---

## Step 0 — Bind the board

Do this first, before anything else. It resolves the board **name** from config into the **id** every later call must carry. This skill archives in bulk, so binding the wrong board is expensive to undo.

1. `mcp__trello__list_boards`.
2. Find the board whose `name` matches `{{trello_board}}` (case-insensitive, exact — not a prefix or substring match). Capture its `id` as `boardId`.
3. **Not found** → stop. Show the available board names and tell the user that `trello.board` in `ai-feature-builder.config.json` doesn't match any board they can access. Don't guess a near-match, don't fall back to the default board.
4. **More than one match** → stop and ask which one.

Carry `boardId` into every subsequent MCP call that accepts it. Do **not** call `mcp__trello__set_active_board`.

## Step 1 — Resolve the source list

`$ARGUMENTS` is an optional source list name. Default is `Done`.

1. `mcp__trello__get_lists` with `boardId` → find the source list by name (case-insensitive).
2. If it isn't found, show the available list names and ask the user which one to use. Stop until answered.

## Step 2 — Read the cards

`mcp__trello__get_cards_by_list_id` with `boardId` and the resolved `listId`.

- If the list is **empty**, report "Nothing to archive in `<list>`." and stop.
- Otherwise keep, per card: `id`, `name`, and a short read of `desc`/labels (only to judge theme — no code lookups).

## Step 3 — Group the similar cards

Cluster the cards into themes from their titles/descriptions alone. Use the project's title convention (`{{trello_prefix}}-<n> | Type | C·Size | <title>`) — group by the subject of the title, not by `Type`. A group can be a single card. Leftovers go to `Misc`.

Aim for a handful of meaningful groups, not one-card-each. State your grouping reasoning in one line per group so the user can rearrange.

## Step 4 — Propose and confirm

Show the user the plan:

- For each group: the proposed list name `<theme>` and the cards (by `{{trello_prefix}}-<n> | title`) that go in it.
- A one-line note that each list will be **created, filled, then archived** (cards leave the active board but remain in Trello's archive).

Ask: *"Proceed with this archive plan?"* Do **not** proceed until the user confirms. The user may merge/split groups or rename themes first — apply their edits and re-show if substantial.

## Step 5 — Execute, group by group

For each approved group, in order:

1. **Resolve or create the target list** — from the lists already fetched in Step 1, check whether an active (non-archived) list with the same `<theme>` name exists (case-insensitive).
   - If found: reuse its `id` (no new list created).
   - If not found: `mcp__trello__add_list_to_board` with `boardId` and `name` = `<theme>`; capture the new list `id`.
2. For each card in the group: `mcp__trello__move_card` with `boardId`, `cardId`, and the target list `id` as `listId`.
3. `mcp__trello__archive_list` with `boardId` and the target list `id`.

If any step fails for a group, stop and report what succeeded so far — do not leave half-moved cards silently.

## Step 6 — Report

Report in one block:

- Per archived group: list name, whether it was reused or newly created, and the count of cards moved.
- Total cards archived and total lists archived.
- A reminder that archived lists/cards are recoverable from the board's archive in Trello if needed.
