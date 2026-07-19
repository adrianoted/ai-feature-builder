---
name: inspect
description: Scoped read-only code inspection across the project, starting from the IDE-open file and expanding only when needed. Use when the user asks to inspect, explore, explain, or find usages in a specific area (e.g., "how does checkpointing work", "all uses of a given interface").
argument-hint: "<scope: all | <named-scope> | path> <what to look for>"
groups: ["dev-helpers"]
---

# Scoped Code Inspection

You are now in **inspection mode**. Focus your research on a specific scope. This skill is read-only — it does NOT modify any file.

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, **do NOT start inspecting**. Instead, ask the user:

> What scope should I inspect? Options: `all`, one of this project's named scopes (defined in `ai-feature-builder.config.json` → `scopes`), or a specific file/path.
> Also, what are you looking for? (e.g., "how checkpointing works", "all uses of a given interface")

Wait for the user's response before proceeding.

## Scope Resolution

Scopes are project-defined, not fixed. Resolve the requested scope in this order:

| Scope | Resolves to |
|-------|-------------|
| (none) | Ask the user — see Interactive Start above |
| `all` | Entire repository |
| A **named scope** | The path or glob mapped to that name in `ai-feature-builder.config.json` → `scopes` (an optional `{ "<name>": "<glob>" }` map at the config root). |
| Any other value | Treat it as a path or glob relative to the repo root |

**Reading named scopes**: open `ai-feature-builder.config.json` at the repo root and look for the optional
`scopes` object — each entry maps a scope name to a path or glob (e.g. `"api": "src/api/**"`). Only
`all` and literal paths are guaranteed; if the project defines no `scopes` map, those are the only
scopes available. If the user names a scope that is neither `all`, a key in `scopes`, nor an
obvious path, ask them to clarify rather than guessing.

## Behavior

1. **Start from the open file** (if available in IDE context) — always read it first
2. **Search within the resolved scope** — do NOT search outside the scope unless nothing is found
3. **If nothing is found in scope**, expand to direct callers/dependents, then repository-wide as a last resort
4. **Report findings clearly** — explain what you found, where, and the relationships between components

## Important
- This is a **read-only** skill — do NOT modify any files
- Use Grep and Read tools, not codebase-wide Agent searches
- If `{{prefix}}explain` is also active, combine verbose output with the scoped search
