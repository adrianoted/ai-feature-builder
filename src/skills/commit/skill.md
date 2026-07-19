---
name: commit
description: Read the staged changes and propose a Conventional Commits message (semantic-release format) with a bulleted technical description. English only. After proposing, asks for explicit approval before running git commit. Use when the user asks to write/generate a commit message, propose a commit, or invokes "/{{prefix}}commit".
argument-hint: "[optional: forced type or one-line intent]"
groups: ["git"]
---

# Propose a Commit Message

Read the staged changes and propose a Conventional Commits message (semantic-release format) with a bulleted technical description. After proposing, ask the user for explicit approval before running `git commit`.

## Interactive Start (No Arguments)

`$ARGUMENTS` may carry an optional hint — a forced type (e.g. `fix`) or a one-line summary of intent. If provided, use it to bias the classification in Step 2; otherwise classify purely from the diff.

If there are no staged changes and no working-tree changes at all, report "Nothing to commit." and stop.

---

## Step 1 — Read the staged changes

Inspect what is staged for commit:

```bash
git diff --staged --stat
git diff --staged
```

If nothing is staged, fall back to the full working tree and warn the user that the proposal covers unstaged work:

```bash
git status --short
git diff HEAD
```

Untracked files show as `??` in `git status --short` — account for them in the description.

## Step 2 — Classify the change

Pick exactly one Conventional Commits type, an optional scope, and decide whether it is breaking:

| Type | When | semantic-release bump |
| --- | --- | --- |
| `feat` | New user-facing capability | minor |
| `fix` | Bug fix | patch |
| `perf` | Performance improvement, no behavior change | patch |
| `refactor` | Code change that neither fixes a bug nor adds a feature | none |
| `docs` | Documentation only | none |
| `test` | Tests only | none |
| `build` | Build system or dependencies | none |
| `ci` | CI configuration | none |
| `chore` | Maintenance, no source-behavior change | none |
| `style` | Formatting only, no logic change | none |
| `revert` | Reverts a previous commit | varies |

- **Scope**: a short identifier for the area or ticket (e.g. `auth`, `issue-42`). Derive it from the branch name when it encodes a ticket or area (e.g. `feature/issue-42-...`, `fix/auth`); otherwise ask the user which scope applies. Omit the scope when there is genuinely no relevant grouping.
- **Breaking change**: if a public contract (endpoint, schema, exported signature, config key) is removed or changed incompatibly, mark it with `!` after the type/scope AND add a `BREAKING CHANGE:` footer.

If the staged diff mixes unrelated concerns, say so and propose splitting it into separate commits — one message per logical group.

## Step 3 — Compose the message

Format (Conventional Commits / semantic-release):

```
<type>(<scope>)<!>: <subject>

- <technical change 1>
- <technical change 2>
- ...

<optional footer>
```

Rules:

- Everything in **English**, regardless of the conversation language.
- Subject: imperative mood, lowercase first word, no trailing period, ≤ 72 characters.
- Body: a bulleted list of the concrete technical changes (what changed, and where). Group bullets by area when there are many. State *what* and *where*; add *why* only when it is not obvious from the change itself.
- Footer (optional): `BREAKING CHANGE: <description>`, issue references (`Refs #123`), or co-authors.
- Never include secrets, tokens, or keys that appear in the diff.

## Step 4 — Output the proposal

Present the message inside a single copyable code block, ready to paste into `git commit`:

```
feat(jobs): add async job submission endpoint

- Add the job submission route and its request/response models
- Wire the submit-job handler into the application
- Cover the happy path and validation errors with 3 new tests
```

If the change is genuinely ambiguous (e.g. it could be `feat` or `refactor`), offer one primary message plus one short alternative and explain the difference in a single line.

## Step 5 — Ask for approval

After presenting the proposal, ask the user:

> "Do you want me to run this commit now?"

**If the user explicitly confirms (yes / go ahead / run it / etc.):**

Run the commit using a HEREDOC to preserve formatting exactly:

```bash
git commit -m "$(cat <<'EOF'
<type>(<scope>): <subject>

- <bullet 1>
- <bullet 2>
EOF
)"
```

Then report the result (commit hash + short subject from `git log -1 --oneline`).

**If the user declines (no / copy it / I'll do it / etc.):**

Do not run any git command. Remind them the message is ready to copy.
