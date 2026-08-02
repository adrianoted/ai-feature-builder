---
name: cleanup
description: Archive or delete completed spec features — classifies by where each feature actually is on disk, not by which INDEX.md section lists it. Live folders get archive/delete/skip (archiving moves the folder to archived/ and drops its entry from INDEX.md); leftover index entries get remove/skip; folders already in archived/ get delete/skip so they can be dropped for good on a later run. Always asks for confirmation and action per feature before making any change, and stops to ask when a feature's on-disk state fits no case. Use when the user asks to clean up, archive, or remove completed/finished features or specs from the spec directory.
argument-hint: "[feature-name]"
groups: ["spec-workflow"]
---

# Cleanup Completed Spec Features

Disk is the source of truth. `{{spec_dir}}/INDEX.md` lists work in flight only: once a feature is
archived its entry leaves the index and the folder under `{{spec_dir}}/archived/` is all that
remains of it. Never infer a feature's state from the section that lists it — check the folders.

## Step 1 — Read the index

Read `{{spec_dir}}/INDEX.md`.

## Step 2 — Classify by state on disk

**The INDEX.md section an entry sits in does NOT decide its group.** A feature can be closed into
`## Completed` (by the spec runner's auto-close, which only moves the block and the Trello card)
while its folder is still sitting unarchived in `{{spec_dir}}/`. Classify by disk.

Collect two sets:

- every entry under `## Active` **and** every entry under `## Completed` in `{{spec_dir}}/INDEX.md`
- every folder directly under `{{spec_dir}}/archived/`

For each INDEX.md entry, resolve its `{feature-kebab}` — from the `**Folder**` link in the block,
else the kebab-case form of the `### <heading>` text (without the `({{trello_prefix}}-<n>)` suffix) —
then check both locations: does `{{spec_dir}}/{feature-kebab}/` exist? does
`{{spec_dir}}/archived/{feature-kebab}/` exist?

Then:

**Group A — folder still live (actions: `archive` / `delete` / `skip`)**: the folder exists at
`{{spec_dir}}/{feature-kebab}/` and NOT under `archived/`. This is the group that needs real work —
folder move or deletion, Tier 2 rule removal, INDEX.md entry removal.

Eligibility inside Group A depends on which section the entry came from:
- from `## Active` — eligible only when every task row has status `✅ DONE` or `—` (no
  `🔲 TODO` or `🔄 IN PROGRESS` remaining). Not fully done → not eligible, leave it alone.
- from `## Completed` — eligible by definition: it was already closed, only the disk side is
  missing. Mark it in the Step 3 listing as coming from `## Completed`, so the user can see it
  was auto-closed and never archived.

**Group B — leftover index entry (actions: `remove` / `skip`)**: the entry's folder is at
`{{spec_dir}}/archived/{feature-kebab}/`, or it is not found in either location. Nothing on disk to
move — only the INDEX.md entry is left over. An entry with no folder anywhere belongs here but MUST
be flagged `⚠ folder not found` in the listing, so the user confirms the removal knowing there is
nothing left to archive.

**Group C — archived folder, no index entry (actions: `delete` / `skip`)**: a folder under
`{{spec_dir}}/archived/` that no `{{spec_dir}}/INDEX.md` entry resolves to. This is the normal end
state of an archived feature — offered here only so the user can drop it for good on a later run.
Note how many files it holds and its date; flag `⚠ empty folder` when it holds none.

**Anything else is an anomaly — do not classify it, do not act on it.** See the guard in Step 3.

**If `$ARGUMENTS` is provided**: classify only that feature — look for it in both INDEX.md sections
and in both folder locations. Skip to Step 3.

**Otherwise**: classify everything in both sets.

If every group is empty: report "Nothing to clean up." and stop.

## Step 3 — Show and ask action per feature

Every feature is a single folder `{{spec_dir}}/{feature-kebab}/` holding all its docs (analysis,
spec, task files). Cleanup operates on the **whole folder** — no separate analysis-file handling.

**For Group A (folder still live)**: read each feature's Tier 2 permission rules:
- Single-file spec (`spec-{feature}.md`): read the `## Required Permissions` section from `{{spec_dir}}/{feature}/spec-{feature}.md`
- Multi-file spec (`00-overview.md`): read the `## Required Permissions` section from `{{spec_dir}}/{feature}/00-overview.md`

If the section is absent or empty, note "no Tier 2 rules" for that feature. This applies to
Group A entries coming from `## Completed` too — the auto-close never removed their rules.

**For Group B**: no folder or rules to check — only the INDEX.md entry needs removing.

**For Group C**: the folder's Tier 2 rules were already removed when it was archived. Note the file
count only.

**Linked Trello card**: for every Group A feature, note its card — the `({{trello_prefix}}-<n>)` suffix on its INDEX.md heading (e.g. `### Fix Date Filter Off-By-One ({{trello_prefix}}-95)`); when the heading has none, the first line of the feature's overview/spec doc that **names Trello** and carries a `{{trello_prefix}}-<n>` (typically a markdown link: `Card Trello [{{trello_prefix}}-95](https://trello.com/c/…)`), else that doc's H1 suffix. Never scan the whole body for a bare `{{trello_prefix}}-<n>` — a release string or a card cited in passing would archive the wrong one. On `archive`/`delete` the card will be moved to `Done 🎉` (for an auto-closed entry it is already there, so the move is a no-op). Nothing found → no card. Groups B and C never touch Trello.

Ask the user what to do, listing every non-empty group:

```
Needs archiving — folder still in {{spec_dir}}/ (choose: archive / delete / skip):

1. Password Reset — Email Flow  →  {{spec_dir}}/password-reset/
   From: ## Active (all tasks ✅ DONE / —)
   Trello card: {{trello_prefix}}-87 (→ Done 🎉)
   Tier 2 rules to remove:
   - Edit(src/auth/password-reset.ext)
   - Edit(src/auth/use-password-reset.ext)

2. Background Tasks             →  {{spec_dir}}/background-tasks/
   From: ## Completed (auto-closed — block moved, folder never archived)
   Trello card: {{trello_prefix}}-91 (already in Done 🎉)
   Tier 2 rules: none

Leftover index entries — nothing left to archive (choose: remove / skip):

3. Export To CSV                →  {{spec_dir}}/archived/export-to-csv/
   From: ## Completed (folder already archived — only the INDEX.md entry goes)

4. Legacy Import                →  ⚠ folder not found
   From: ## Completed (no folder in {{spec_dir}}/ nor in archived/ — entry only)

Already archived on disk (choose: delete / skip):

5. Old Prototype                →  {{spec_dir}}/archived/old-prototype/ (7 files, 2026-05-12)
   delete removes the folder for good

Reply per item: e.g. "1 archive, 2 archive, 3 remove, 5 skip" or "all archive, 5 skip"
```

- **archive** (Group A): move the feature folder to `{{spec_dir}}/archived/`, remove its block from `{{spec_dir}}/INDEX.md` entirely, remove the feature's Tier 2 `Edit(...)` rules from the local settings file (Claude adapter: `.claude/settings.local.json`), and move its linked Trello card to `Done 🎉`
- **delete** (Group A): remove the feature folder entirely, remove its block from `{{spec_dir}}/INDEX.md`, remove the feature's Tier 2 `Edit(...)` rules from the local settings file (Claude adapter: `.claude/settings.local.json`), and move its linked Trello card to `Done 🎉`
- **remove** (Group B): remove the entry from `{{spec_dir}}/INDEX.md`, from whichever section holds it — no folder to touch, no rules to clean, no card move
- **delete** (Group C): remove the archived folder for good — `{{spec_dir}}/INDEX.md` has no entry for it, so nothing else changes
- **skip**: leave unchanged — do NOT touch the folder, the index, the rules or the card

### Guard — never improvise

These rules are absolute and admit no exception in any branch:

- **No write, move, rename or deletion before an explicit user reply.** Steps 1–3 are read-only.
  Nothing in Step 4 runs for an item until the user has named an action for that item. "Obvious",
  "clearly intended" or "implied by the context" is not a reply.
- **Only the four documented actions exist** — `archive`, `delete`, `remove`, `skip` — with only
  the effects listed above, and each only for the groups it is offered to. Do not invent an action,
  do not combine or extend one, do not apply another group's effect to an item.
- **An unclassifiable item stops the run for that item.** If its on-disk state fits no group — for
  example the folder exists in BOTH `{{spec_dir}}/{feature-kebab}/` and
  `{{spec_dir}}/archived/{feature-kebab}/`, the `**Folder**` link points somewhere else entirely,
  the heading resolves to more than one candidate folder, or the entry is duplicated across
  sections — then report the anomaly, state exactly what was found in each location, and ask the
  user what to do. Do not guess an action, do not pick the "safe-looking" one, do not silently drop
  the item from the listing. The other items may still proceed normally.
- If the user's reply leaves a listed item without an action, ask again for that item rather than
  assuming one.

Wait for the user's reply. Do not proceed until confirmed.

If the user replies "no" or skips all: stop without changes.

## Step 4 — Execute per-item action

### Action: archive (Group A)

#### 4a — Remove Tier 2 permission rules

Read the local settings file (Claude adapter: `.claude/settings.local.json`). Remove exactly the `Edit(...)` lines that appeared in the feature's `## Required Permissions` section. Write the file back.

**Never touch the shared committed baseline** (Claude adapter: `.claude/settings.json` — Tier 1, committed).

#### 4b — Move the feature folder

```bash
mkdir -p {{spec_dir}}/archived/
mv {{spec_dir}}/password-reset/ {{spec_dir}}/archived/
```

#### 4c — Remove the block from INDEX.md

A feature block runs from its `### <heading>` line up to whichever comes first — the next `### `/`## ` heading, a `---` rule, or end of file. Never assume a `---` is there: most INDEX files separate blocks with a blank line only, and a `---` that *is* there belongs to the section, so leave it where it is.

Remove the entire block from whichever section holds it — `## Active` for an entry that was still
active, `## Completed` for one the auto-close already moved. **Do not move it to `## Completed` and
do not leave a stub**: an archived feature lives only in `{{spec_dir}}/archived/`, and its own docs
inside that folder are the record.

### Action: delete (Group A)

#### 4a — Remove Tier 2 permission rules

Read the local settings file (Claude adapter: `.claude/settings.local.json`). Remove exactly the `Edit(...)` lines that appeared in the feature's `## Required Permissions` section. Write the file back.

**Never touch the shared committed baseline** (Claude adapter: `.claude/settings.json` — Tier 1, committed).

#### 4b — Delete the feature folder

```bash
rm -rf {{spec_dir}}/password-reset/
```

#### 4c — Remove the block from INDEX.md

Remove the entire feature block from the section that holds it. Do not add anything to `## Completed`.

### Action: remove (Group B)

Remove the entire feature block from `{{spec_dir}}/INDEX.md`, from whichever section holds it. Do not
touch any folder — the feature is already archived on disk, or its folder no longer exists.

### Action: delete (Group C)

```bash
rm -rf {{spec_dir}}/archived/old-prototype/
```

`{{spec_dir}}/INDEX.md` has no entry for this folder — leave that file alone.

### Move the linked Trello card to "Done" (Group A archive & delete only)

Runs for the Group A **archive** and **delete** actions only — never for `remove`, Group C `delete` or `skip`. Covered by the confirmation already given in Step 3; do not ask again.

The feature's card was resolved in Step 3 — the `({{trello_prefix}}-<n>)` heading suffix, else the first line of its overview/spec doc that names Trello and carries a `{{trello_prefix}}-<n>`, else that doc's H1 suffix; `<n>` is the card's `idShort`. No card → skip this. Best-effort — never let the card move block the folder/INDEX cleanup:

1. `mcp__trello__get_lists` on the `{{trello_board}}` board; find the list whose name starts with `Done` (case-insensitive — e.g. `Done 🎉`).
2. Locate the card: scan the lists with `mcp__trello__get_cards_by_list_id` and match the card whose `idShort` equals `<n>`. Capture its `id`.
3. If the card is already in the Done list: do nothing — the normal case for an auto-closed feature. Otherwise `mcp__trello__move_card` with the card `id` and the Done list `id`.

If the Trello tools are unavailable, the card is not found, or any call fails: note it in one line and continue — the rest of the cleanup still applies.

## Step 5 — Report

Output a concise summary:

```
Archived (folder → archived/, entry dropped from INDEX.md):
- Password Reset — Email Flow → archived/password-reset/
- Background Tasks → archived/background-tasks/ (was under ## Completed)

Deleted:
- Old Prototype (archived folder removed for good)

Removed from INDEX.md (leftover entries):
- Export To CSV

Trello cards moved to Done 🎉:
- {{trello_prefix}}-87 (Password Reset — Email Flow)

Needs your input (not touched):
- Legacy Import — folder found in both {{spec_dir}}/ and archived/

INDEX.md: N feature(s) left under ## Active, N under ## Completed.
archived/: N feature folder(s).
Tier 2 permission rules removed: N
```

Omit any block that has no entries.
