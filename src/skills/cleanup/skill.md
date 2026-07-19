---
name: cleanup
description: Archive or delete completed spec features — moves or removes fully-done features (all tasks ✅ DONE or —) from the Active section of INDEX.md. Also removes stale entries from the Completed section (already-archived features still listed in INDEX.md). Always asks for confirmation and action (archive/delete/remove) per feature before making changes. Use when the user asks to clean up, archive, or remove completed/finished features or specs from the spec directory.
argument-hint: "[feature-name]"
groups: ["spec-workflow"]
---

# Cleanup Completed Spec Features

## Step 1 — Read the index

Read `{{spec_dir}}/INDEX.md`.

## Step 2 — Find features eligible for cleanup

**Group A — Active completed**: Scan `## Active`. A feature is eligible when every task row has status `✅ DONE` or `—` (no `🔲 TODO` or `🔄 IN PROGRESS` remaining).

**Group B — Completed (stale index entries)**: Scan `## Completed`. Every feature listed there is eligible — it was already archived to `{{spec_dir}}/archived/` but its entry still exists in the index.

**If `$ARGUMENTS` is provided**: check only that feature in either section. Skip to Step 3.

**Otherwise**: collect all eligible features from both groups.

If none found in either group: report "No completed features found." and stop.

## Step 3 — Show and ask action per feature

Every feature is a single folder `{{spec_dir}}/{feature-kebab}/` holding all its docs (analysis, spec, task files). Cleanup operates on the **whole folder** — no separate analysis-file handling.

**For Group A (Active completed)**: read each feature's Tier 2 permission rules:
- Single-file spec (`spec-{feature}.md`): read the `## Required Permissions` section from `{{spec_dir}}/{feature}/spec-{feature}.md`
- Multi-file spec (`00-overview.md`): read the `## Required Permissions` section from `{{spec_dir}}/{feature}/00-overview.md`

If the section is absent or empty, note "no Tier 2 rules" for that feature.

**For Group B (Completed stale entries)**: no folder or rules to check — only INDEX.md entry needs removing.

**Linked Trello card**: for every eligible feature, note its card — the `({{trello_prefix}}-<n>)` suffix on its INDEX.md heading (e.g. `### Fix Date Filter Off-By-One ({{trello_prefix}}-95)`), if any. On `archive`/`delete` the card will be moved to `Done 🎉`. No suffix → no card.

Ask the user what to do, presenting both groups:

```
Active — fully done (choose: archive / delete / skip):

1. Password Reset — Email Flow  →  {{spec_dir}}/password-reset/
   Trello card: {{trello_prefix}}-87 (→ Done 🎉)
   Tier 2 rules to remove:
   - Edit(src/auth/password-reset.ext)
   - Edit(src/auth/use-password-reset.ext)

2. Background Tasks             →  {{spec_dir}}/background-tasks/
   Trello card: none
   Tier 2 rules: none

Completed — stale index entries (choose: remove / skip):

3. Export To CSV                →  {{spec_dir}}/archived/export-to-csv/
   (already archived — only INDEX.md entry will be removed)

Reply per item: e.g. "1 archive, 2 delete, 3 remove" or "all archive, 3 remove"
```

- **archive**: move the feature folder to `{{spec_dir}}/archived/`, move the INDEX.md block to `## Completed`, remove the feature's Tier 2 `Edit(...)` rules from the local settings file (Claude adapter: `.claude/settings.local.json`), and move its linked Trello card to `Done 🎉`
- **delete**: remove the feature folder entirely, remove the block from INDEX.md, remove the feature's Tier 2 `Edit(...)` rules from the local settings file (Claude adapter: `.claude/settings.local.json`), and move its linked Trello card to `Done 🎉`
- **remove**: remove the entry from `## Completed` in INDEX.md — folder already in `archived/`, no rules to clean, no card move (already-archived feature)
- **skip**: leave unchanged — do NOT touch the rules or the card

Wait for user reply. Do not proceed until confirmed.

If the user replies "no" or skips all: stop without changes.

## Step 4 — Execute per-feature action

### Action: archive

#### 4a — Remove Tier 2 permission rules

Read the local settings file (Claude adapter: `.claude/settings.local.json`). Remove exactly the `Edit(...)` lines that appeared in the feature's `## Required Permissions` section. Write the file back.

**Never touch the shared committed baseline** (Claude adapter: `.claude/settings.json` — Tier 1, committed).

#### 4b — Move the feature folder

```bash
mkdir -p {{spec_dir}}/archived/
mv {{spec_dir}}/password-reset/ {{spec_dir}}/archived/
```

#### 4c — Update INDEX.md

A feature block runs from its `### <heading>` line up to whichever comes first — the next `### `/`## ` heading, a `---` rule, or end of file. Never assume a `---` is there: most INDEX files separate blocks with a blank line only, and a `---` that *is* there belongs to the section, so leave it where it is.

1. Cut the entire feature block from `## Active`
2. Paste it at the **end of the `## Completed` section**, after any block already there — `## Completed` is the last section of INDEX.md
3. Update the folder/file links inside the block to point to the new `archived/{feature}/` path

### Action: delete

#### 4a — Remove Tier 2 permission rules

Read the local settings file (Claude adapter: `.claude/settings.local.json`). Remove exactly the `Edit(...)` lines that appeared in the feature's `## Required Permissions` section. Write the file back.

**Never touch the shared committed baseline** (Claude adapter: `.claude/settings.json` — Tier 1, committed).

#### 4b — Delete the feature folder

```bash
rm -rf {{spec_dir}}/password-reset/
```

#### 4c — Update INDEX.md

Remove the entire feature block from `## Active`. Do not add anything to `## Completed`.

### Action: remove

Remove the entire feature block from `## Completed` in INDEX.md. Do not touch any files or folders — the feature is already archived on disk.

### Move the linked Trello card to "Done" (archive & delete only)

Runs for **archive** and **delete** actions only — never for `remove` (already-archived stale entry) or `skip`. Covered by the confirmation already given in Step 3; do not ask again.

The feature's card is the `({{trello_prefix}}-<n>)` suffix on its INDEX.md heading; `<n>` is the card's `idShort`. No suffix → no card → skip this. Best-effort — never let the card move block the folder/INDEX cleanup:

1. `mcp__trello__get_lists` on the `{{trello_board}}` board; find the list whose name starts with `Done` (case-insensitive — e.g. `Done 🎉`).
2. Locate the card: scan the lists with `mcp__trello__get_cards_by_list_id` and match the card whose `idShort` equals `<n>`. Capture its `id`.
3. If the card is already in the Done list: do nothing. Otherwise `mcp__trello__move_card` with the card `id` and the Done list `id`.

If the Trello tools are unavailable, the card is not found, or any call fails: note it in one line and continue — the rest of the cleanup still applies.

## Step 5 — Report

Output a concise summary:

```
Archived:
- Password Reset → archived/password-reset/

Deleted:
- Background Tasks (removed)

Removed from Completed index:
- Export To CSV (entry removed from INDEX.md)

Trello cards moved to Done 🎉:
- {{trello_prefix}}-87 (Password Reset)

INDEX.md updated. Active section now has N feature(s) remaining.
Tier 2 permission rules removed: N
```

Omit the "Trello cards moved" block when no feature had a linked card.
