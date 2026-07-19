---
name: merge-request
description: Read a feature branch (its commits, its diff against the base branch, and its spec if one exists) and propose a GitLab merge request — a Conventional Commits title plus an explanatory, hierarchical Markdown description. English only, proposal only — never runs glab or pushes. Use when the user asks to write/generate a merge request, MR description, or invokes "/{{prefix}}merge-request".
argument-hint: "[optional: spec folder or feature name]"
groups: ["git"]
---

# Propose a Merge Request

Read a feature branch — its commits, its diff against the base branch, and its spec if one exists — and propose a GitLab merge request: a Conventional Commits title plus an explanatory, hierarchical Markdown description. Proposal only — this skill never runs `glab` and never pushes.

## Interactive Start (No Arguments)

`$ARGUMENTS` may name the spec folder or feature (e.g. `password-reset`) or force a title type. If provided, use it to locate the spec in Step 2 and bias the title in Step 4. Otherwise discover the spec from `{{spec_dir}}/` and infer the type from the commits.

---

## Step 1 — Identify branch and base

The base branch is **`{{base_branch}}`** (feature branches are merged into `{{base_branch}}` in this repo).

```bash
git rev-parse --abbrev-ref HEAD                        # current branch
git log --oneline {{base_branch}}..HEAD                # commits introduced by this branch
git diff --stat {{base_branch}}...HEAD                 # files changed since the merge-base
```

If the current branch *is* `{{base_branch}}`, or there are no commits ahead of `{{base_branch}}`, report that there is nothing to open an MR for and stop.

## Step 2 — Locate the feature spec (optional)

Look under `{{spec_dir}}/` for a folder matching the branch or feature name:

```bash
ls {{spec_dir}}/
```

If a matching spec folder exists, confirm with the user that it is the right one and read its overview (`00-overview.md` or the main spec file). If several match, list them and let the user pick. If none applies, proceed without a spec — the MR is then built purely from the commits and the diff.

The spec carries the *intent*; the diff carries the *reality*. Describe what was actually changed, and use the spec only to explain the motivation.

## Step 3 — Read the changes

Build a full picture before writing:

```bash
git log {{base_branch}}..HEAD --format='%s%n%b'   # commit subjects + bodies
git diff --stat {{base_branch}}...HEAD             # scope of the change
```

Read the diff of the key files (`git diff {{base_branch}}...HEAD -- <path>`). For large branches, read `--stat` first and drill into the most significant files instead of dumping the entire diff.

## Step 4 — Compose the merge request

**Title** — Conventional Commits / semantic-release, summarizing the whole branch:

```
<type>(<scope>)<!>: <subject>
```

Use `!` when the branch introduces a breaking change. The subject is imperative, lowercase, with no trailing period.

**Description** — hierarchical Markdown, concise enough to fit a merge-request box (aim for well under one screen). Omit any section that would be empty. Adapt the framing to the nature of the change:

- A **bug fix** reads best as *Problem → Root cause → Fix*.
- A **feature** reads best as *Motivation → What's new*.
- A **refactor** reads best as *Why → What changed → Behavior preserved*.

Template:

```markdown
## Summary

One to three sentences: what this MR does and why it matters.

## Problem / Motivation

The problem it addresses, or the capability it introduces.

## Changes

### <area>
- <technical change>

### Docs / Tests
- <technical change>

## Breaking changes

- <what breaks and the migration path>   <!-- only if any -->

## Related

- Spec: `{{spec_dir}}/<folder>/`
- Closes #<id>                            <!-- if applicable -->
```

Rules:

- Everything in **English**, regardless of the conversation language.
- Group changes by area; keep bullets technical and skimmable.
- Be explanatory but tight — prefer a few meaningful bullets over an exhaustive file list.
- Never include secrets, tokens, or keys that appear in the diff.

## Step 5 — Output the proposal

Output two copyable blocks: the **title** on its own line, then the **description** as a Markdown block, ready to paste into the GitLab merge-request form (or a `glab mr create` invocation).

**This skill never runs `glab` and never pushes.** It only proposes the title and description — the user copies them.
