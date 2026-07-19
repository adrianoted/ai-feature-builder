---
name: analysis
description: Interactive deep analysis phase before spec creation — explores codebase, presents multiple implementation approaches with tradeoffs, flags refactoring opportunities, discusses breaking changes and constraints, then produces a final detailed analysis prompt ready to feed directly into the spec skill. Use when the user says "analyze", "let's think through", "what's the best way to", "explore options for", or wants to understand tradeoffs before committing to a spec.
argument-hint: "<topic or feature to analyze>"
groups: ["spec-workflow"]
---

# Analyze Feature Request

## Step 0 — Get topic

If `$ARGUMENTS` is empty, ask:

> What do you want to analyze? Describe the feature, change, or problem to investigate.

Wait for the response before continuing.

---

Topic to analyze: $ARGUMENTS

---

## Step 1 — Explore codebase

Before asking anything: read relevant existing code.

- Identify which parts of the project are likely involved — the modules, components, or areas the change would touch
- Read the relevant files wherever the change would land, to understand the code it affects
- Look for existing patterns, interfaces, or abstractions that relate to the topic
- Note files that would need to change vs. files that could be reused

Do NOT ask the user anything in this step. Just read and build internal context.

---

## Step 2 — Present findings

Summarize what you found in a structured way:

> **Codebase findings for: {topic}**
>
> **Affected areas**:
> - `path/to/file` — reason
> - `path/to/file` — reason
>
> **Existing patterns / abstractions to reuse**:
> - {pattern name} at `path/to/file` — how it applies
>
> **Integration points** (what this feature must connect to):
> - {integration point} — nature of the dependency
>
> **Potential risks / constraints noticed**:
> - {risk} — why it matters

Then present **implementation approaches** if multiple exist:

> **Approach A — {short name}**
> - How it works: {1-2 sentences}
> - Pros: {list}
> - Cons: {list}
> - Estimated complexity: low / medium / high
>
> **Approach B — {short name}**
> - How it works: {1-2 sentences}
> - Pros: {list}
> - Cons: {list}
> - Estimated complexity: low / medium / high

If only one sensible approach exists, present it clearly without alternatives.

---

## Step 3 — Ask analysis questions

Ask all relevant questions in a **single message**. Skip any question that is clearly not applicable. Wait for all answers before proceeding.

> Before we finalize the analysis, I need your input on a few points:
>
> **1. Approach** *(if multiple approaches above)*
> Which approach do you prefer, or should I recommend based on project constraints?
>
> **2. Refactoring opportunities**
> I noticed {X existing code area} could be improved/simplified as part of this change. Should I include that, leave it for a separate task, or skip it entirely?
> *(Skip if no refactoring opportunities found)*
>
> **3. Scope boundaries**
> Which area(s) of the project should this change touch? Any explicit out-of-scope areas?
>
> **4. Breaking changes**
> This change may affect {list affected interfaces/contracts}. Are breaking changes acceptable, or must existing behavior be preserved?
> *(Skip if no breaking changes possible)*
>
> **5. Performance / security constraints**
> Any specific performance targets, rate limits, auth requirements, or data sensitivity concerns?
>
> **6. Testing strategy**
> Where do you want explicit test coverage? Any areas you want TDD-enforced?
>
> **7. Dependencies / blocked by**
> Is this blocked by any other work in progress? Does it depend on external changes?

---

## Step 4 — Confirm decisions

Summarize the decisions made from the user's answers:

> **Analysis summary — confirmed decisions**
>
> - **Approach chosen**: {A/B/custom} — {brief reason}
> - **Refactoring**: {included / deferred / skipped} — {scope}
> - **Scope**: {area(s) of the project this touches} — {boundaries}
> - **Breaking changes**: {acceptable | not acceptable} — {impact}
> - **Constraints**: {list or "none"}
> - **TDD areas**: {list or "none"}
> - **Dependencies**: {list or "none"}
>
> Does this match your intent? Any corrections before I produce the final analysis?

Wait for confirmation (or corrections). Apply corrections if given, then proceed.

---

## Step 5 — Save analysis document

Write the analysis to `{{spec_dir}}/{feature-kebab-name}/analysis-{feature-kebab-name}.md`. Create the feature folder `{{spec_dir}}/{feature-kebab-name}/` if it does not exist — this is the single folder that will hold ALL docs for this feature (analysis, spec, task files).

Use this exact format:

```markdown
# Analysis: {Feature Name}
**Date**: {YYYY-MM-DD}
**Status**: pending
**Scope**: {area(s) of the project this touches}
**Approach**: {chosen approach name}

## Problem / Goal
{Clear statement of what is being built and why. Acceptance criteria.}

## Codebase Context
{What exists today that is relevant. Files, patterns, abstractions to reuse — with paths.}

## Chosen Approach
{How the solution works. Why this approach over alternatives. Key design decisions.}

## Refactoring Included
{What existing code will be improved as part of this work. Or: "None — deferred / out of scope."}

## Constraints
- Breaking changes: {acceptable | not acceptable}
- Performance: {targets or "none"}
- Security: {requirements or "none"}
- Dependencies: {list or "none"}

## Files Affected
| File | Change type | Reason |
|------|-------------|--------|
| `path/to/file` | new / modify / delete | reason |

## TDD Areas
{Which parts need test-first. Or: "None specified."}

## Open Questions
{Any unresolved decisions or things to verify during implementation. Or: "None."}
```

Every feature gets ONE folder `{{spec_dir}}/{feature-kebab-name}/` holding all its docs. The `analysis-` prefix distinguishes this file from the `spec-` file and any `NN-` task files in the same folder.

Report the saved file path.

---

## Step 6 — Offer next step

After saving, tell the user:

> Analysis saved to `{{spec_dir}}/{feature-kebab-name}/analysis-{feature-kebab-name}.md`.
>
> **Next step options:**
>
> 1. **Run the spec skill (`/{{prefix}}spec`) in a new chat** — it will detect this analysis file automatically and use it as input, skipping the clarification questions.
> 2. **Run the spec skill now** — I'll invoke it immediately using this analysis.
> 3. **Stop here** — analysis is the deliverable; run the spec skill manually when ready.
>
> Which do you prefer?

If the user chooses option 2: invoke the spec skill and instruct it to read `{{spec_dir}}/{feature-kebab-name}/analysis-{feature-kebab-name}.md`, skip Steps 1–2 (already answered), and start from Step 3 using the analysis as its input.
