---
name: implement
description: Implement the next pending task from a technical spec doc in the spec directory. Reads context + first TODO/IN-PROGRESS task, implements with TDD where marked, updates status to DONE, then stops. Use when the user says "implement next task", "proceed with implementation", "start coding the spec", "do the next task", or references a spec doc in the spec directory.
argument-hint: "[doc-name.md] [--task N] [--orchestrated]"
groups: ["spec-workflow"]
---

# Implement Next Spec Task

## Arguments

Parse `$ARGUMENTS`:
- positional (before any `--` flag): feature/doc name — skip Step 1 and go straight to the feature
- `--task N`: implement exactly task N
- `--orchestrated`: run in orchestrated/headless mode — skip all status writes, print sentinel as the final line

## Step 1 — Read the index

Read `{{spec_dir}}/INDEX.md`.

**If a feature/doc name was given in `$ARGUMENTS`**: skip to Step 2.

**Otherwise**: find all features with at least one `🔲 TODO` or `🔄 IN PROGRESS` task. List them and ask the user which to work on. Wait for response.

## Step 2 — Identify the target task

**If `--task N` was provided**:
- Find task N in the feature's INDEX table
- Check all its `Deps` values: every listed dep must have status `✅ DONE`
- If any dep is NOT `✅ DONE`: stop and output a refusal message that names the blocking task numbers and their names
- Backward compat (feature has no `Deps` column): treat all tasks as dependency-free
- Continue to Step 3 with task N

**Without `--task`** (current behavior, unchanged):
- Pick the first task with status `🔄 IN PROGRESS` (priority)
- Else pick the first task with status `🔲 TODO`

Note the task details: step number, name, and file path.

## Step 2.5 — Prepare working branch

**If `--orchestrated` is active**: skip this step entirely (the orchestrator owns git branching).

**Otherwise**: check the current branch with `git rev-parse --abbrev-ref HEAD`.

- If the current branch is **NOT** `{{base_branch}}` (e.g. already on a `feature/...` branch): do nothing, continue to Step 3.
- If the current branch **IS** `{{base_branch}}`:
  1. `git fetch origin`
  2. `git pull --ff-only origin {{base_branch}}`
  3. Derive a descriptive, kebab-case branch name from the feature title: `feature/{feature-slug}` (e.g. feature "Session Cache Expiry Fix" → `feature/session-cache-expiry-fix`). Keep it descriptive — describe the feature, not the task.
  4. `git checkout -b feature/{feature-slug}`
  5. If a branch with that name already exists: check it out instead of recreating it (`git checkout feature/{feature-slug}`).

Report the branch you switched to, then continue.

## Step 3 — Read the task (lean)

Every feature lives in its own folder `{{spec_dir}}/{feature}/`. Two spec formats can appear inside it:

**Multi-file** (one file per task, e.g. `00-overview.md` + `NN-{slug}.md`):
Read only that task's file. No need to load other task files.

**Single-file** (`spec-{feature}.md` with `### Task N` sections):
Read from doc header (Context + Architecture Notes) up to and including the target task section. Do not load subsequent task sections.

## Step 4 — Mark IN PROGRESS

**If `--orchestrated` is active**: skip all status writes in this step (and throughout the entire run).

**Otherwise**: update `{{spec_dir}}/INDEX.md` — change the task row status:
```
🔲 TODO  →  🔄 IN PROGRESS
```

If single-file spec: also update `**Status**` inside the task section.

Save before writing any code.

## Step 4b — Move the linked Trello card to "In Progress"

**If `--orchestrated` is active**: skip this step entirely (no external mutations in headless runs).

A feature is linked to a Trello card when its INDEX.md heading — or the spec/overview H1 — ends with `({{trello_prefix}}-<n>)` (e.g. `### Fix Date Filter Off-By-One ({{trello_prefix}}-95)`). The number `<n>` is the card's `idShort`. **Fallback**: when the heading carries no suffix, read the card from the feature's overview/spec doc, where it is often recorded as a markdown link (`Card Trello [{{trello_prefix}}-95](https://trello.com/c/…)`) — a form the parenthesised heading pattern never matches. Take the **first line that names Trello** and contains a `{{trello_prefix}}-<n>`, preferring a `[{{trello_prefix}}-<n>]` link on it; failing that, the doc's own H1 suffix. Never scan the whole body for a bare `{{trello_prefix}}-<n>`: a release string or a related card cited in passing would be read as this feature's card, and you would move the wrong one.

- **No `{{trello_prefix}}-<n>` reference in either place**: the feature has no card. Skip this step silently.
- **Card found**: move it to the `In Progress` list. This is best-effort — never let it block implementation.
  1. `mcp__trello__get_lists` on the `{{trello_board}}` board; find the list named `In Progress`.
  2. Locate the card: scan the lists with `mcp__trello__get_cards_by_list_id` (try `To Do` and `Backlog` first, then the rest) and match the card whose `idShort` equals `<n>`. Capture its `id` and current list.
  3. If the card is already in `In Progress`: do nothing.
  4. Otherwise `mcp__trello__move_card` with the card `id` and the `In Progress` list `id`.

If the Trello tools are unavailable, the card is not found, or any call fails: skip with a one-line note and continue — never fail the task over the card move. Do this move once, on the first task that starts the feature; on later tasks the card is already in `In Progress`, so step 3 makes it a no-op.

## Step 5 — Permission preflight

Read the spec's `## Required Permissions` section:
- Single-file spec: in `spec-{feature}.md`
- Multi-file spec: in `00-overview.md`

If the section is absent or empty: skip this step.

Compare each listed `Edit(...)` rule against your agent's settings files (Claude adapter: `.claude/settings.json` and `.claude/settings.local.json` — read both). Collect every rule that is missing from both files. If any are missing: present the full list to the user once and, on approval, append the missing rules to the local settings file (Claude adapter: `.claude/settings.local.json`).

## Step 6 — Read existing code

Before writing anything: read the relevant existing files referenced in the task or architecture notes. Understand current patterns and interfaces.

## Step 7 — Implement

**If the task has `🧪 TDD`**:
1. Write the test — it must fail (red)
2. Run the test to confirm failure
3. Write minimum code to make it pass (green)
4. Run the test to confirm it passes
5. Refactor if needed, keep tests green

**Otherwise**:
1. Implement the task steps
2. Run the project's tests to verify no regressions — targeted to the area you changed, using the project's configured test command for that area

**Unplanned file**: if you write to a file not listed in the task's `**Files**:` and the user approves it, append the path to the spec's `## Required Permissions` section (in `spec-{feature}.md` for single-file specs, or `00-overview.md` for multi-file specs).

## Step 8 — Mark DONE

**If `--orchestrated` is active**:
- Write NO status updates — neither `{{spec_dir}}/INDEX.md` nor the task's `**Status**` line (single-file `### Task N` section or multi-file `NN-` file)
- Print exactly this as the final output line: `TASK_RESULT: DONE`
- If the implementation failed at any point: print `TASK_RESULT: FAILED` instead
- Stop.

**Otherwise**: update `{{spec_dir}}/INDEX.md` — change the task row status:
```
🔄 IN PROGRESS  →  ✅ DONE
```

If single-file spec: also update `**Status**` inside the task section.

Save both files.

## Step 8b — Move the linked Trello card to "Done" (only when the feature is complete)

**If `--orchestrated` is active**: skip this step entirely (no external mutations in headless runs).

This step runs only when *this* task's completion finishes the whole feature — it is the last step of the last task, not of every task.

1. After Step 8 marked this task `✅ DONE`, re-read the feature's task rows in `{{spec_dir}}/INDEX.md`.
   - If any row is still `🔲 TODO` or `🔄 IN PROGRESS`: the feature is not complete → skip this step silently.
   - If every row is `✅ DONE` or `—`: the feature is complete → continue.
2. Resolve the linked card exactly as in Step 4b — the `({{trello_prefix}}-<n>)` suffix on the INDEX.md heading, else the first Trello-labelled line of the feature's overview/spec doc, else that doc's H1 suffix. The number `<n>` is the card's `idShort`.
   - **No `{{trello_prefix}}-<n>` reference in either place**: the feature has no card. Skip this step silently.
   - **Card found**: move it to the Done list. Best-effort — never let it block anything.
     1. `mcp__trello__get_lists` on the `{{trello_board}}` board; find the list whose name starts with `Done` (case-insensitive — e.g. `Done 🎉`).
     2. Locate the card: scan the lists with `mcp__trello__get_cards_by_list_id` and match the card whose `idShort` equals `<n>`. Capture its `id`.
     3. If the card is already in the Done list: do nothing. Otherwise `mcp__trello__move_card` with the card `id` and the Done list `id`.

If the Trello tools are unavailable, the card is not found, or any call fails: skip with a one-line note and continue — never fail the task over the card move.

## Step 8c — Move the feature's INDEX.md block to Completed (only when the feature is complete)

**If `--orchestrated` is active**: skip this step entirely — the orchestrator (`run-spec.sh`) owns this move in headless runs.

Use the same completion gate as Step 8b (every row `✅ DONE` or `—`). If the feature is not complete, skip this step silently.

1. In `{{spec_dir}}/INDEX.md`, locate the feature's full block under `## Active`: from its `### <heading>` line up to whichever comes first — the next `### `/`## ` heading, a `---` rule, or end of file. Never assume a `---` is there: most INDEX files separate blocks with a blank line only, and a `---` that *is* there belongs to the section, so leave it where it is.
2. Cut that block out of `## Active`.
3. Append it at the **end of the `## Completed` section**, after any block already there. `## Completed` is the last section of INDEX.md, so the block ends up at the bottom — below any existing completed block, and above the section's closing `---` if the file has one.
4. Leave every link, table row, and status cell inside the block unchanged — this is a structural move only, no content edits.
5. Save the file.

## Step 9 — Report and stop

Output:
- What was implemented (concise)
- Test results
- If a linked Trello card was moved to `In Progress`, note it in one line (skip the line when there was no card)
- If the feature completed and a linked Trello card was moved to `Done 🎉`, note it in one line
- If the feature completed and its INDEX.md block was moved to `## Completed`, note it in one line
- Which task is next (name + status), if any

**Stop here. Do not proceed to the next task automatically.**
