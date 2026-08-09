# Conventions (frozen contract)

This document freezes the **contract** that every canonical source, adapter, and script in this builder
follows. Nothing here changes without bumping `manifest.json` `version`.

## 1. Placeholder set (frozen)

Canonical sources (`src/skills/<id>/skill.md`, `src/rules/<id>/rule.md`, `packs/<pack>/…`) and
extracted scripts contain **neutral placeholders**. The generator resolves each one from the target's
`ai-feature-builder.config.json` at install time. No other placeholder tokens are allowed — a token outside this set
is a bug and is rejected by `check.sh`.

Placeholders are split into two classes. **Core-used** placeholders may appear anywhere (core `src/`
and packs). **Pack-only** placeholders may appear **only** in `packs/<pack>/` sources — never under
`src/` — because they encode assumptions (a backend/frontend split, an HTTP API) that the agnostic core
does not make. This split is **true by construction**: the core skills and scripts carry
none of the pack-only placeholders, so their config keys are optional for a core-only install.

**Core-used placeholders** (may appear in core `src/` and in packs):

| Placeholder         | `ai-feature-builder.config.json` key   | Meaning                                             | Example resolved value |
| ------------------- | ------------------------ | --------------------------------------------------- | ---------------------- |
| `{{prefix}}`        | `prefix`                 | Skill-name prefix in the target agent               | `ai-fb-`                |
| `{{spec_dir}}`      | `paths.spec_dir`         | Spec-driven workflow docs root                      | `docs/implementation`  |
| `{{base_branch}}`   | `git.base_branch`        | Default git base branch for MRs / branching         | `main`                 |
| `{{trello_board}}`  | `trello.board`           | Trello board name for card/archive skills           | `Development`          |
| `{{trello_prefix}}` | `trello.prefix`          | Ticket-id prefix in card titles — no trailing separator; skills render `{{trello_prefix}}-<n>` | `TASK`                 |

**Pack-only placeholders** (may appear **only** in `packs/<pack>/` — banned under `src/`):

| Placeholder         | `ai-feature-builder.config.json` key   | Meaning                                             | Example resolved value |
| ------------------- | ------------------------ | --------------------------------------------------- | ---------------------- |
| `{{backend_src}}`   | `paths.backend_src`      | Backend source root (relative to target repo)       | `src/backend`          |
| `{{frontend_src}}`  | `paths.frontend_src`     | Frontend source root (relative to target repo)      | `web/ui`               |
| `{{api_prefix}}`    | `api.prefix`             | HTTP API route prefix                               | `/api`                 |
| `{{domain_dir}}`        | `layers.domain`         | Directory that **is** the domain layer          | `src/backend/core/domain`      |
| `{{application_dir}}`   | `layers.application`    | Directory that **is** the application layer     | `src/backend/core/application` |
| `{{infrastructure_dir}}`| `layers.infrastructure` | Directory that **is** the infrastructure layer  | `src/backend/infrastructure`   |
| `{{presentation_dir}}`  | `layers.presentation`   | Directory that **is** the presentation layer    | `src/backend/api`              |
| `{{composition_dir}}`   | `layers.composition`    | Composition root — where concretes are wired    | `src/backend/config`           |
| `{{tests_dir}}`         | `layers.tests`          | Test root for the layered module                | `src/backend/tests`            |

**Layer topology (`layers.*`) — paths from the repo root**

The six `layers.*` values are paths **from the repo root**, never relative to `backend_src`. That is
deliberate: it is what lets a frontend-only, single-module, or non-`src/` project use a layered pack
at all. A pack targets a layer with `{{domain_dir}}/**`, so the target's directory names are its own
business — only the *mapping* is shared. A pack that also wants a coarse "anywhere in the backend"
glob still uses `{{backend_src}}/**`; the two are independent.

**`scopes` — a core config map (not a substituted placeholder)**

The core `inspect` skill supports **named scopes**. These are **not** a `{{…}}` placeholder: the skill
reads the optional `scopes` object from `ai-feature-builder.config.json` at runtime, mapping a scope name to a path or
glob (`{ "<name>": "<glob>" }`). `all` and any literal path always resolve without an entry. Because
`scopes` is read at runtime, it needs no generator resolver and no token in the skill body — a core
project that defines no `scopes` map still gets `all` + literal-path scoping.

**Rules for placeholders**
- Delimiters are exactly `{{` and `}}` with no inner spaces: `{{prefix}}`, never `{{ prefix }}`.
- A placeholder may appear in frontmatter values and in the body.
- Pack-only placeholders (`{{backend_src}}`, `{{frontend_src}}`, `{{api_prefix}}`, and the six
  `layers` tokens) must never appear under `src/`. The core-purity gate (`test/e2e.sh` +
  `test/core-purity-markers.txt`) greps `src/` for them (and the frozen Clean-Arch marker terms) and
  fails on any hit. **Adding a pack-only placeholder without adding it to the marker file leaves the
  gate green while silently allowing that token to leak into `src/` from then on** — update the
  marker file in the same change that adds the placeholder.
- After generation, **zero** `{{…}}` tokens may remain in emitted output. The installer fails loudly
  on any residue, and `test/e2e.sh` asserts it end to end.

## 2. Config schema

`ai-feature-builder.config.example.json` is the template; a target copies it to `ai-feature-builder.config.json` and edits values.

**Core-required keys** — a core-only install needs exactly these:

```json
{
  "prefix": "ai-fb-",
  "agents": ["claude", "cursor"],
  "paths": { "spec_dir": "..." },
  "git": { "base_branch": "..." },
  "trello": { "board": "...", "prefix": "..." }
}
```

**Optional keys**:

- `scopes` — `{ "<name>": "<glob>", … }`, read at runtime by the `inspect` skill (see §1). Absent → only `all` + literal paths.
- `frontend_layers` — `{ "domain": "<path>", … }`, **pack-only and runtime-only**: the same key set as
  `layers`, pointing at a layered *frontend*. Read at runtime by the `clean-architecture` pack's
  `check-arch` skill, which runs one parametric engine over `layers` and again over `frontend_layers`.
  Like `scopes` it has **no placeholder and no resolver** — rules bake their globs at generate time
  and therefore target `layers` only. Absent → `check-arch` scans the backend map alone.
- `git.commit_generated` — boolean, **default `false`**. Read at runtime by `aifb.sh` (like `scopes`, it has no placeholder). When `false`, every `init`/`add`/`remove`/`update` rewrites a delimited `# >>> ai-feature-builder … <<<` block in the target's `.gitignore` that excludes each builder-managed path — the exact files the ledger records (never a shared dir, so a user's own `.claude/rules` / `.cursor/rules` files are untouched), plus `ai-feature-builder.config.json` and `.ai-feature-builder/`. Set `true` to drop the block and commit the generated files instead. Removing an item prunes its lines; emptying the ledger leaves only `ai-feature-builder.config.json` + `.ai-feature-builder/`.
- `paths.backend_src`, `paths.frontend_src`, `api.prefix`, `layers.*` — **pack-only**. Required only when installing a pack whose skills or rules use the matching pack-only placeholder (e.g. `clean-architecture` needs all six `layers` keys; `clean-arch-python-fastapi` needs `paths.backend_src`). A core-only project omits them; `run-spec.sh` resolves `paths.*`/`api.prefix` to `""` and skips the stack-specific stages with a logged notice.
- `trello.board`, `trello.prefix` — **opt-out, not omit**. A project with no Trello board sets both to
  `""`: `run-spec.sh` then resolves them to `""` and disables its card moves silently, and the
  `trello` group is simply never installed. **Keep the keys.** They stay required at *generation*
  time — `{{trello_board}}`/`{{trello_prefix}}` appear in the core `implement` and `cleanup` skills,
  and §1's fail-loud rule makes a missing key abort `aifb.sh add`. Empty string is a value; absent is
  not.

Notes:
- `agents` selects which adapters run (`claude`, `cursor`; `generic` is experimental/stubbed in v1).
- Every placeholder in §1 maps to exactly one key here. The reverse no longer holds: `scopes` is a
  config key with no placeholder (the skill consumes it at runtime), and the pack-only keys are
  consumed only when their pack is installed.
- The shipped `ai-feature-builder.config.example.json` is a **core-only** config: `paths` carries only `spec_dir`,
  and the pack-only keys sit in clearly labelled `//pack:clean-architecture` blocks that a user merges
  into `paths` / `api` / `layers` / `frontend_layers` only when installing that pack.

## 3. Canonical file format

Each skill/rule is a single Markdown file with **neutral YAML frontmatter** + a body containing
placeholders. Frontmatter keys are agent-agnostic; adapters translate them to each agent's dialect.

### Neutral frontmatter keys

| Key             | Applies to    | Purpose                                                                 |
| --------------- | ------------- | ----------------------------------------------------------------------- |
| `name`          | skill, rule   | Neutral base id (no prefix). Adapter prepends `{{prefix}}` for skills.   |
| `description`   | skill, rule   | One-line trigger description (drives auto-invocation).                   |
| `argument-hint` | skill         | Optional. Hint string for skill arguments.                              |
| `groups`        | skill, rule   | List of manifest group ids this item belongs to.                        |
| `path-globs`    | rule          | List of globs; rule auto-loads when a matching file is in context.      |

### Adapter translation (frozen expectations)

- **Claude skill** → `.claude/skills/<prefix><name>/SKILL.md` with `name` (prefixed), `description`,
  `argument-hint`.
- **Claude rule** → `.claude/rules/<name>.md` with `paths:` (from `path-globs`).
- **Cursor skill** → `.cursor/skills/<prefix><name>/SKILL.md` with `name` (prefixed) + `description`.
- **Cursor rule** → `.cursor/rules/<name>.mdc` with `globs:` (from `path-globs`) + `alwaysApply:`
  (`true` only when `path-globs` is empty/absent; else `false`).

### Script items (`type: "script"`)

Manifest items of type `script` bypass the generator entirely: the installer copies the source
file **verbatim** (exec bit preserved) to `<target>/scripts/ai-feature-builder/<basename>` and records
it in the ledger like any other item — so `remove`/`update`/`purge` and the managed `.gitignore`
block cover it with no extra machinery. Scripts carry **no placeholders and no `agents` key**
(the schema forbids it); every project-specific value is read from `ai-feature-builder.config.json` at run
time. The `{{…}}` fail-loud guard applies to generated output only, never to script copies.

### Body

- Markdown. Uses placeholders from §1 for any project-specific value.
- No hardcoded project names, paths, models, branches, boards, or prefixes.

## 4. Banned-token list (used by `check.sh`)

`check.sh` scans **canonical sources and generated output** and fails on any occurrence of a
project-identifying value. A hit means de-branding is incomplete.

The token list is **configuration, not code** — every project bans its own values:

| File | Role |
|------|------|
| `banned-tokens.example.txt` | Shipped generic examples + format docs. Fallback when no local list exists; `test/e2e.sh` pins it so CI stays deterministic. |
| `banned-tokens.txt` | Your local list (gitignored). `cp banned-tokens.example.txt banned-tokens.txt`, then add your values. |
| `check.sh --tokens FILE` / `$AI_FEATURE_BUILDER_BANNED_TOKENS` | Explicit per-run override. |

Format: one entry per line; `#` comments and blank lines ignored. A plain entry is a
**case-insensitive substring** match; a `word:` prefix makes it a **whole-word** match
(`word:develop` catches the hardcoded branch name while letting "Development" pass).

What to ban — anything that identifies your project and should have been a placeholder or
config value instead:
- company / product / codebase names
- internal hostnames, ports, default model names
- hardcoded branch names — use `{{base_branch}}`
- hardcoded route prefixes — use `{{api_prefix}}`
- hardcoded source roots — use `{{backend_src}}` / `{{frontend_src}}`

The guard also fails on any residual `{{…}}` in **generated** output (unresolved placeholder),
independent of the token list.

## 5. Packs

The builder separates **architecture-agnostic** material from **pattern-specific** material.

- **Core** (`src/`, root `manifest.json`) ships only skills/rules that make no assumption about a
  target's architecture: dev-helpers, git, spec-workflow, trello.
- **Packs** (`packs/<name>/`) are opt-in bundles of skills/rules that *do* assume a specific
  architecture or pattern. Shipped: `packs/clean-architecture/` — five skills and seven layer rules
  stating the invariants of a layered architecture, with topology taken from the config `layers`
  map — and `packs/clean-arch-python-fastapi/`, one rule carrying the Python/FastAPI idioms the base
  pack deliberately omits.

**Base pack vs idiom pack.** A pattern splits into content that survives a change of language
(dependency direction, layer responsibilities, boundary types) and content that does not (how
immutability, injection, or error mapping are written). The first belongs in the base pack as prose;
the second is **extracted**, not diluted — "make it immutable" without saying how guides no agent
anywhere. An idiom pack ships **one rule with a pack-unique id** (the id becomes the generated
filename, so a shared id means one pack silently overwrites the other) and a coarse glob, so it
loads alongside whichever layer rule matched instead of restating the topology.

### Pack layout

```
packs/<name>/
├── manifest.json          # same schema as the core manifest
├── skills/<id>/skill.md   # canonical sources, src paths relative to the pack root
└── rules/<id>/rule.md
```

### Manifest contract

A pack manifest is **identical in schema** to the core manifest (`version`, `groups`, `items`).
The only difference: every item's `src` is resolved against the **pack root**
(`packs/<name>/`), not the builder root. A pack therefore is just a second source root — the
generator (`generate.mjs`) is unchanged; only the installer's source resolution differs.

### Installing a pack

```
aifb.sh add <group|id>… --pack <name>   # resolves against packs/<name>/manifest.json
```

`--pack` is valid on `add` only. Each installed item records its originating pack in the
`.ai-feature-builder/installed.json` ledger, so `remove`, `update`, and `list` stay ledger-driven and take **no**
`--pack` flag: `update` re-resolves every item against its recorded pack, and `list` prints a pack
column (`core` for core items). Without `--pack`, `add` uses the core manifest and never touches
`packs/`.

### Placeholders and de-branding

Packs follow the **same** placeholder set (§1) and the **same** banned-token rules (§4). `check.sh`
scans `packs/` exactly as it scans `src/` (canonical-scan mode keeps `--allow-placeholders`).
The precise core-vs-pack classification of each placeholder is finalized in §1: core-used placeholders
(`{{prefix}}`, `{{spec_dir}}`, `{{base_branch}}`, `{{trello_board}}`, `{{trello_prefix}}`) plus the
runtime `scopes` map may appear in core; the pack-only placeholders (`{{backend_src}}`,
`{{frontend_src}}`, `{{api_prefix}}`, and the six `layers` tokens) appear only under `packs/`.

**Rules cannot read config at run time; skills can.** A rule's `path-globs` are resolved at generate
time, so any topology a rule needs must arrive as a placeholder. A skill is prose the agent executes,
so it can read a config map directly — `check-arch` reads `layers`/`frontend_layers`, the core
`inspect` skill reads `scopes`. Put topology that must vary at run time (or that is optional) in a
skill; put topology that decides *when a rule loads* in a placeholder.
