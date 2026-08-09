---
name: check-arch
description: Verify layered-architecture compliance by deriving the forbidden-import matrix from the configured layer map and scanning for violations of dependency direction, composition-root discipline, and error flow. Use when the user asks to check/verify architecture, dependency flow, layer violations, or forbidden imports.
argument-hint: "[optional: a layer name, a config map name, or a path]"
groups: ["arch-check"]
---

# Architecture Compliance Check

Read-only. **Never modify a file in this skill.**

## Step 1 — Load the layer maps from config

Read `ai-feature-builder.config.json` at the target root and take:

- `layers` — the primary map: `{ domain, application, infrastructure, presentation, composition, tests }`
- `frontend_layers` — optional second map, same key names, for a layered frontend

Both map a layer name to a **path from the repo root**. Neither is hardcoded here: the same engine
below runs once per map. If `layers` is absent, stop and tell the user the pack is not configured —
do not guess directory names.

Omitted keys are omitted layers: skip every check that names them.

## Step 2 — Resolve the scope

`$ARGUMENTS` selects what to scan:

| Argument | Scan |
|---|---|
| empty | ask the user which of the options below they want, then wait for the answer |
| `all` | every configured map |
| `layers` / `frontend_layers` | that map only |
| a layer name (`domain`, `application`, …) | that layer, in every map that defines it |
| a path | the layers whose path contains it, restricted to that path |

## Step 3 — Build the forbidden matrix from the map

Derive it — do not carry a list of library names. For a map `M`:

| Layer | May reference | Must NOT reference |
|---|---|---|
| `M.domain` | itself; the standard library | every other entry of `M`; **any bare import specifier** |
| `M.application` | `M.domain`; itself | `M.infrastructure`, `M.presentation`, `M.composition` |
| `M.infrastructure` | `M.domain`, `M.application`; itself | `M.presentation` |
| `M.presentation` | `M.application`, `M.domain`, `M.composition`; itself | `M.infrastructure` |
| `M.composition` | everything | — |

**Bare import specifier** = an import whose target is neither relative (`./`, `../`, a
same-package/relative form) nor part of the language's standard library. It is the language-neutral
form of "third-party dependency", and it is what makes the domain check work without knowing which
libraries this project happens to use.

## Step 4 — Run the checks

For each map, for each configured layer:

1. **Direction** — Grep the layer's import statements. Flag any that resolve into a path listed in
   its "must NOT reference" column. Resolve by path prefix against the map's values, so a renamed
   directory changes nothing here.
2. **Domain purity** — inside `M.domain`, flag every bare import specifier, plus any direct use of
   I/O, logging, the clock, or a random source.
3. **Composition root** — flag construction of a behavior-bearing type (repository, gateway, client,
   service, use case) anywhere outside `M.composition`. Data construction inside `M.domain` is
   expected and is not a finding.
4. **Injection** — in `M.application` and `M.presentation`, flag a collaborator that is constructed
   in place rather than received from outside, and any parameter typed as a concrete implementation
   where a contract exists.
5. **Error flow** — flag an external library's error type named outside `M.infrastructure`, and a
   protocol status code or wire error shape named outside `M.presentation`.

Grep-driven throughout: match import statements first, then filter by resolved path. Do not open
every file.

## Step 5 — Report

```
PASS: <check> — <layer> (<map>)
FAIL: <check> — <layer> (<map>) — <file>:<line> — <what was referenced and why it is forbidden>
```

Group findings by map, then by layer. Close with a count per check and, for each failure, the single
smallest fix that restores the direction (usually: declare a contract inward and implement it
outward). Propose it — do not apply it.
