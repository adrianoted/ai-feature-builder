---
name: spec
description: Interactive technical spec creation — asks clarifying questions, suggests best practices, and generates a structured implementation doc with tasks and TDD guidance in the spec directory. Use when the user asks to plan, design, spec, or document a new feature, component, or change before implementing it.
argument-hint: "<feature description>"
groups: ["spec-workflow"]
---

# Create Technical Spec

## Step 0 — Check for pending analyses and existing specs

**First**: check the feature folders under `{{spec_dir}}/*/` for any `analysis-*.md` files with `**Status**: pending`.

**If pending analysis files found**: list them and ask:

> Found pending analyses ready to spec:
>
> - `{{spec_dir}}/{feature}/analysis-{feature}.md` — {Feature Name}
>
> Use one of these as input (skips clarification questions), or describe a new feature from scratch?

Wait for the response.
- If user picks an analysis file → read it, update its `**Status**: pending` to `**Status**: consumed`, then **skip Steps 1–2** and jump to Step 3, using the analysis content as already-answered context.
- If user wants a new spec → continue to Step 1.

**Then**: read `{{spec_dir}}/INDEX.md`. Look for features with at least one `🔲 TODO` or `🔄 IN PROGRESS` task.

**If found** (and user didn't already pick an analysis): list them and ask:

> Found features with open tasks:
>
> - **{Feature Name}** — {N} tasks remaining
> - **{Feature Name}** — {N} tasks remaining
>
> Continue one of these with the implement skill (`/{{prefix}}implement`), or describe a new feature to spec?

Wait for the response. If user picks existing → stop and say "use `/{{prefix}}implement`". If user wants new spec → continue to Step 1.

**If no pending analyses and no open tasks in INDEX**: continue to Step 1.

---

## Step 1 — Get feature description

If `$ARGUMENTS` is empty, ask:

> What feature or component should I spec out? Describe what you want to build.

Wait for the response before continuing.

---

Feature to spec: $ARGUMENTS

## Step 2 — Ask clarifying questions

Ask all of the following in a single message. Wait for the user to answer before proceeding.

> Before I write the spec, I need to clarify a few things:
>
> 1. **Scope** — Which part(s) of the project does this touch? Name the area(s) — e.g. a service, a UI, a library, a script.
> 2. **Existing code** — Is there any existing code, interface, or module this should integrate with or extend?
> 3. **Acceptance criteria** — How do you know it's done? What behavior should it produce?
> 4. **Edge cases / constraints** — Any known edge cases, error states, or non-functional requirements (performance, security, etc.)?
> 5. **Architecture preference** — Any specific patterns, libraries, or design decisions already in mind?
> 6. **TDD preference** — Any specific areas where you want test-first (TDD) enforced?

## Step 3 — Suggest approach + flag risks

Based on the answers:
- Recommend an approach (which components/modules are involved, key interfaces/classes)
- Reference existing code that should be reused (with file paths)
- Flag potential risks or pitfalls
- Suggest best practices relevant to the scope

## Step 4 — Propose task breakdown

Break the implementation into small tasks — each completable in a single chat session. Present the list and wait for approval before writing the doc.

> Here is the proposed task breakdown:
>
> 1. **Task Name** — short description
> 2. **Task Name** — short description
> ...
>
> Does this breakdown work, or should I adjust it?

**Guidelines for task sizing**:
- One task = one component, one interface, or one testable unit
- Keep each task to a single concern — don't mix unrelated components or areas in one task
- Split work that spans distinct areas or components into separate tasks
- Mark a task `🧪 TDD` only when it contains non-trivial logic, complex state, or behavior that needs explicit verification — skip for CRUD and boilerplate
- **Never split a TDD cycle across tasks.** A `🧪 TDD` task owns both the failing tests (red) **and** the implementation that makes them green — in the same task, listing both the test file and the code file in its **Files**. Each task must end green: the orchestrator (`scripts/ai-feature-builder/run-spec.sh`) gates every task on a passing test run and discards the work otherwise, so a "write red tests" task with no fix would always fail its gate and block its dependents. This may put a test file and an implementation file in one task — that is the intended exception to "one testable unit".

### Propose per-task execution metadata

Alongside the breakdown, **propose** the execution metadata for each task — the user confirms or edits before Step 5 writes it:

| Field | Values | How to choose |
|-------|--------|---------------|
| **Complexity** | S \| M \| L | Rough size of the task |
| **Model** | haiku \| sonnet \| opus | By task **nature**, not size: mechanical/manual work (file moves, renames, mechanical find-replace — no design judgment) → `haiku`; conceptual work → `sonnet` (small/medium reasoning) or `opus` (large/complex, multi-file logic). `haiku` is reserved for non-conceptual work only. Documentation/prose-writing tasks are conceptual: they take `sonnet` minimum, never `haiku`. Tiebreak: when in doubt between two models, pick the more capable one. A mechanical task that keeps failing is a **model** problem, not an effort one — promote it to `sonnet`; `haiku` has no effort levels to raise |
| **Thinking** | on \| off | Derived from Effort (there is no `--thinking` flag): `on` ⟺ the task runs **with** `--effort` (sonnet/opus only), `off` ⟺ **without** it. Mechanical → `off`; conceptual sonnet/opus → `on`. `haiku` is always `off` in orchestrated/headless mode |
| **Effort** | opus: low\|medium\|high\|xhigh\|max · sonnet: low\|medium\|high\|xhigh\|max · haiku: `—` | Model-dependent. Complexity seeds a **floor**, not a target: mechanical/`haiku` → `—`; conceptual S/M → `high`; conceptual L, multi-file, or `🧪 TDD` → `xhigh`. **Never seed below the floor** — raising above it is always allowed, going below it needs an explicit instruction from the user. `max` is *not* the safe default: it has diminishing returns and tends to overthink and widen scope — reserve it for a task the user flags as the hardest, or for a retry that already ran at `xhigh`. Effort applies only when Thinking is `on`; `off` or haiku → `—` |
| **Depends on** | `1,2` \| `—` | Task numbers that must be `✅ DONE` first |
| **Files** | path1, path2 | Files this task will create or edit |

Present one line per task: Model + Thinking + Effort with a short rationale. **The seed is a floor, not a formula. On any doubt — model or effort — take the more capable option: an over-powered task costs tokens, an under-powered one costs a failed run plus every dependent task it blocks.**

The one place that reasoning stops is `max`. Going `xhigh` → `max` buys a small capability gain and takes on a real risk of scope creep, and `run-spec.sh` gates each task on a **Files** scope check — a task that wanders outside its declared files fails. So more effort is not monotonically safer; `xhigh` is the ceiling for auto-seeding.

If a model/thinking/effort can't be determined (e.g. a manual model override that invalidates the seeded effort, or an effort level not valid for the chosen model), ask the user which to set rather than guessing.

> `opusplan`/`ultracode` are interactive-only modes with no meaning in orchestrated/headless runs — never propose them. Auto-seed emits `haiku`/`sonnet`/`opus` only. `fable` is accepted by the orchestrator when the user sets it by hand, but is never auto-seeded.

## Step 5 — Write the spec doc(s)

**Every feature gets its own folder**: `{{spec_dir}}/{feature-kebab-name}/`. Create it if it does not exist (it may already exist if the analysis skill ran first — the `analysis-{feature}.md` file is in there). All docs for this feature — analysis, spec, task files — live in this single folder.

**Choose the format based on task count** (see breakdown from Step 4):

- **Small feature (≤ ~5 tasks)** → single spec file `{{spec_dir}}/{feature-kebab-name}/spec-{feature-kebab-name}.md` with all tasks as `### Task N` sections.
- **Large feature (> ~5 tasks, or clearly multi-area)** → one overview file `{{spec_dir}}/{feature-kebab-name}/00-overview.md` plus one file per task `{{spec_dir}}/{feature-kebab-name}/NN-{task-slug}.md` (e.g. `01-data-model.md`).

### Single spec file format (`spec-{feature}.md`)

```markdown
# {Feature Name}
**Created**: {YYYY-MM-DD}
**Scope**: {area(s) of the project this touches}

## Context
{Why this feature is needed. Acceptance criteria. Constraints.}

## Architecture Notes
{Key design decisions, patterns to follow, existing files/interfaces to reuse with their paths.}

## Required Permissions
{Tier 2, ephemeral. One `Edit(<path>)` rule per file across all tasks' **Files** lines (deduplicated). Granted by the final step below, removed later by the cleanup skill.}
- Edit(path/to/file1)
- Edit(path/to/file2)

## Final Verification
After all tasks reach a terminal state (≥1 DONE), `run-spec.sh` runs the project's configured test suite once. Failures are written to `{{spec_dir}}/{feature}/test-failures.md` as a triage artifact — dev task statuses in INDEX.md are never changed by this stage.

---

## Tasks

### Task 1 — {Name}
**Status**: 🔲 TODO
**Complexity**: S | M | L
**Model**: haiku | sonnet | opus
**Thinking**: on | off
**Effort**: low | medium | high | xhigh | max | —
**Depends on**: 1,2 | —
**Files**: path1, path2
{🧪 TDD — include only if TDD is warranted for this task}

#### Steps
- [ ] {Specific, actionable step}
- [ ] {Specific, actionable step}

#### Tests
- [ ] {test description} — {what it verifies}

---

### Task 2 — {Name}
**Status**: 🔲 TODO
**Complexity**: S | M | L
**Model**: haiku | sonnet | opus
**Thinking**: on | off
**Effort**: low | medium | high | xhigh | max | —
**Depends on**: 1,2 | —
**Files**: path1, path2

#### Steps
- [ ] ...

#### Tests
- [ ] ...
```

The metadata lines (`**Complexity**` … `**Files**`) sit directly after `**Status**`, before the optional `🧪 TDD` marker. Field values follow the Step 4 table.

### Multi-file format (`00-overview.md` + `NN-{slug}.md`)

`00-overview.md` holds Context + Architecture Notes + the `## Required Permissions` section + a task index linking each `NN-` file. Each `NN-{slug}.md` holds one task with its own `**Status**`, the per-task metadata lines (`**Complexity**`/`**Model**`/`**Thinking**`/`**Effort**`/`**Depends on**`/`**Files**`), Steps, and Tests sections (same fields as a `### Task N` section above).

**Status values used in docs**: `🔲 TODO` | `🔄 IN PROGRESS` | `✅ DONE`

## Step 6 — Register in index

Create `{{spec_dir}}/INDEX.md` if it does not exist, with **exactly** this header and skeleton —
the legend documents the vocabulary the orchestrator writes back into the tables, so it is part of
the contract, not decoration:

```markdown
# Implementation Index

Quick reference for all active and completed specs.
`{{prefix}}spec` and `{{prefix}}implement` read this file instead of scanning individual docs.

**Status values**: `🔲 TODO` | `🔄 IN PROGRESS` | `✅ DONE` | `❌ FAILED` | `—` (no-op/skipped)

**Metadata columns** (new-format features):
| Column | Values | Notes |
|--------|--------|-------|
| `Cx` | S / M / L | Complexity — seeds the effort **floor** |
| `Model` | `haiku` / `sonnet` / `opus` | Chosen by task **nature**, not size: `haiku` for mechanical/non-conceptual work only; `sonnet` for small/medium conceptual; `opus` for large/complex. Documentation/prose tasks are conceptual → `sonnet` minimum, never `haiku`. Tiebreak: when in doubt between two models, pick the more capable one. No `opusplan`/`ultracode` in headless runs; `fable` is accepted but never auto-seeded |
| `Thinking` | `on` / `off` | Derived from Effort — `on` ⟺ `--effort` passed to the headless session (sonnet/opus only); `off` / haiku ⟺ no effort flag |
| `Effort` | model-dependent | `opus`: low\|medium\|high\|xhigh\|max · `sonnet`: low\|medium\|high\|xhigh\|max · `haiku`: `—` (no effort levels). Seeded as a floor: conceptual S/M → `high`, conceptual L / multi-file / TDD → `xhigh`. `run-spec.sh` raises a FAILED task one rung before re-running it |
| `Deps` | `1,2` / `—` | Comma-separated task numbers; `—` = no deps. A task is ready only when all deps are `✅ DONE` |

---

## Active

---

## Completed
```

**`## Completed` is always the last section of the file** — features move down into it as they
finish. Never reorder or drop the header: an existing INDEX.md keeps whatever header it already has.

Add the new feature at the **end of `## Active`**, immediately before the `## Completed` heading (or
before the `---` rule that closes `## Active`, if the file uses them) — never at end of file, which
would drop it inside `## Completed`. In a new file, separate feature blocks with a blank line. Use
this format:

```markdown
### {Feature Name}{ ({{trello_prefix}}-<n>) if the feature has a linked Trello card}
**Scope**: {area(s) of the project this touches}
**Folder**: `{{spec_dir}}/{feature-kebab-name}/`
**Spec**: [spec-{feature-kebab-name}.md]({feature-kebab-name}/spec-{feature-kebab-name}.md)
{For multi-file format use **Overview**: [00-overview.md]({feature-kebab-name}/00-overview.md) instead of **Spec**}
{If an analysis exists: **Analysis**: [analysis-{feature-kebab-name}.md]({feature-kebab-name}/analysis-{feature-kebab-name}.md)}

| Step | Task | Cx | Model | Thinking | Effort | Deps | Status |
|------|------|----|-------|----------|--------|------|--------|
| 1 | {Task 1 name} | M | sonnet | on | high | — | 🔲 TODO |
| 2 | {Task 2 name} | S | haiku | off | — | 1 | 🔲 TODO |
```

The `### {Feature}` block header (`**Scope**`/`**Folder**`/`**Spec**`/`**Overview**`/`**Analysis**`) is unchanged. The `Cx | Model | Thinking | Effort | Deps` values mirror each task's metadata lines.

**Trello card suffix.** If the feature originates from a Trello card — the request names one, or the
analysis/overview it is built from cites one (e.g. `Card Trello [{{trello_prefix}}-16](https://trello.com/c/…)`) —
end the `### ` heading with ` ({{trello_prefix}}-<n>)`, where `<n>` is the card's `idShort`:

```markdown
### Loading Indicators ({{trello_prefix}}-16)
```

This suffix is the canonical card linkage: the implement and cleanup skills read it from the heading
to move the card to `In Progress` / `Done 🎉`. Without a card, add no suffix — never invent a number.

## Step 7 — Confirm

Report:
- Full path of the generated doc
- Number of tasks in the spec
- How to start implementation: `/{{prefix}}implement`, or headless via the orchestrator: `scripts/ai-feature-builder/run-spec.sh "{feature}" --preview`

## Step 8 — Grant Tier 2 permissions

After the Step 7 confirmation, show the `## Required Permissions` list and ask the user to accept it.

On acceptance, append each `Edit(<path>)` rule to your agent's local settings file (Claude adapter: `.claude/settings.local.json`) — create it as `{"permissions":{"allow":[...]}}` if absent, else merge into the existing `allow` array, skipping duplicates. Never touch the shared committed baseline (Claude adapter: `.claude/settings.json`).

These ephemeral per-feature rules are granted now and removed later by the cleanup skill.
