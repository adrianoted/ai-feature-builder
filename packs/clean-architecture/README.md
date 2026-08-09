# Clean Architecture Pack

Layered-architecture guidance that survives a change of language. Ships 4 scaffolding skills, 1
compliance-check skill, and 7 layer rules that state **what must hold** — never how a particular
stack writes it.

> This pack doubles as a template: [Authoring your own pack](#authoring-your-own-pack) walks through
> building one for any other pattern (hexagonal, DDD, MVC, …).

## The split this pack is built on

| Tier | Agnostic? | Example | Where it lives |
|---|---|---|---|
| **Invariants** | fully | "dependencies point inward"; "the domain imports nothing outside the language" | **here**, prose only |
| **Topology** | concept yes, paths no | *which directory is* the domain layer | your `layers` config map |
| **Idioms** | **no** | how immutability, injection, and error mapping are written | a separate idiom pack |

Diluting tier 3 into "make it immutable" guides no agent anywhere, so it is not diluted — it is
extracted. Two mechanisms replace the inlined snippets:

1. **Derive from siblings.** Every skill opens by reading an existing file in the layer. That is the
   agnostic mechanism, and it is the foundation, not a footnote.
2. **Idiom packs**, for greenfield work where there is no sibling to read:
   [`clean-arch-python-fastapi`](../clean-arch-python-fastapi/README.md).

## What this pack ships

| Group | Items | Purpose |
|-------|-------|---------|
| `rules-layers` | `dependency-rule`, `domain-layer`, `application-layer`, `infrastructure-layer`, `presentation-layer`, `boundary-dtos`, `testing` | Auto-loading rules, one per layer, plus the invariant that governs all of them |
| `skills-scaffold` | `add-entity`, `add-usecase`, `add-adapter`, `add-endpoint` | Guided construction, inward-out |
| `arch-check` | `check-arch` | Read-only compliance scan, driven by your layer map |

## Prerequisites

### Required directory layout — read this first

Rules bake their globs at **generate time**: a rule whose glob matches no file in your project
**never loads**, silently. So the `layers` map is not decoration — it is the contract that makes the
pack work at all.

```json
{
  "layers": {
    "domain":         "src/backend/core/domain",
    "application":    "src/backend/core/application",
    "infrastructure": "src/backend/infrastructure",
    "presentation":   "src/backend/api",
    "composition":    "src/backend/config",
    "tests":          "src/backend/tests"
  }
}
```

- Values are paths **from the repo root**, not relative to `backend_src`. That is what lets a
  frontend-only, single-module, or non-`src/` project use the pack.
- All six keys are required: generation fails loudly on a missing one rather than emitting a rule
  that quietly matches nothing.
- Your directories may be named anything. Only the mapping is shared.
- Verify after installing: open a file in each layer and confirm the matching rule loads.

### Optional keys

| Key | Needed by | Why |
|-----|-----------|-----|
| `api.prefix` | `add-endpoint` | Renders the example protocol address in the interactive prompt |
| `frontend_layers` | `check-arch` | A second layer map, same keys, for a layered frontend. Read at **run time** — no placeholder, no generator step. Absent → `check-arch` scans the backend map only |

### Getting the keys into your config

The shipped `ai-feature-builder.config.example.json` carries all of these under a
`_pack_clean_architecture` suffix, which keeps them inert for a project that never installs the
pack. `init --pack` promotes them for you:

```bash
./ai-feature-builder/aifb.sh init --pack clean-architecture --target /my/project
```

It is additive and never clobbers: a value your config already sets wins, and is reported as kept.
So this also works on a config written before the pack existed — run it whenever you adopt a pack,
not just on a fresh project.

Then replace every `CHANGE-ME` with your real directory. Those values are deliberately not
plausible paths: nothing in this repo can know your layout, and a shipped value that *looks* right
is the one failure mode worth designing against — the rule installs, matches nothing, and never
loads. `add` and `update` report any `layers` path that does not exist in the target.

## Installing

```bash
# config first — promote the pack's keys, then edit the CHANGE-ME values
./ai-feature-builder/aifb.sh init --pack clean-architecture --target /my/project

# core skills alongside the pack (typical setup)
./ai-feature-builder/aifb.sh add spec-workflow --target /my/project

# the pack itself
./ai-feature-builder/aifb.sh add rules-layers skills-scaffold arch-check \
    --pack clean-architecture --target /my/project

# greenfield, or a stack whose layers are still empty: add the idioms too
./ai-feature-builder/aifb.sh add idioms --pack clean-arch-python-fastapi --target /my/project
```

`remove`, `update`, and `list` need no `--pack` — each installed item records its origin in the
ledger and the commands look it up.

## Pack layout

```
packs/clean-architecture/
├── manifest.json
├── skills/
│   ├── add-endpoint/skill.md
│   ├── add-entity/skill.md
│   ├── add-adapter/skill.md
│   ├── add-usecase/skill.md
│   └── check-arch/skill.md
└── rules/
    ├── dependency-rule/rule.md
    ├── domain-layer/rule.md
    ├── application-layer/rule.md
    ├── infrastructure-layer/rule.md
    ├── presentation-layer/rule.md
    ├── boundary-dtos/rule.md
    └── testing/rule.md
```

Source paths in `manifest.json` are relative to this pack root. The generator (`generate.mjs`) is
unchanged — only the installer's source resolution differs.

## Manifest contract

Identical in schema to the core manifest:

```json
{
  "version": 1,
  "description": "…",
  "groups": { "<group-name>": ["<item-id>", "…"] },
  "items": {
    "<item-id>": { "type": "skill", "src": "skills/<id>/skill.md", "agents": ["claude", "cursor"] }
  }
}
```

The only difference: `src` paths resolve against the **pack root** (`packs/<name>/`), not the
builder root.

## Placeholders used

| Placeholder | Config key | Used by |
|-------------|------------|---------|
| `{{prefix}}` | `prefix` | skills that reference a sibling skill by name |
| `{{domain_dir}}` | `layers.domain` | `domain-layer`, `dependency-rule`, scaffolding skills |
| `{{application_dir}}` | `layers.application` | `application-layer`, `boundary-dtos`, `dependency-rule`, skills |
| `{{infrastructure_dir}}` | `layers.infrastructure` | `infrastructure-layer`, `dependency-rule`, skills |
| `{{presentation_dir}}` | `layers.presentation` | `presentation-layer`, `boundary-dtos`, `dependency-rule`, skills |
| `{{composition_dir}}` | `layers.composition` | `dependency-rule`, skills |
| `{{tests_dir}}` | `layers.tests` | `testing` |
| `{{api_prefix}}` | `api.prefix` | `add-endpoint` only |

`check-arch` uses **no** placeholder: it is a skill, so it reads `layers` and `frontend_layers` from
`ai-feature-builder.config.json` at run time and derives its forbidden-import matrix from them.

Canonical sources carry no **banned** token — no company, product, host, branch, or route value that
should have been a placeholder. The guard enforces it:
`check.sh --allow-placeholders packs/clean-architecture` must exit 0. (Ordinary technical words are
not banned; the list is per-project configuration, see `docs/00-conventions.md` §4.)

## How the content was derived

1. **Sorted every statement by tier.** Anything still true after a rewrite in another language is an
   invariant and stayed. Anything naming a language, framework, library, or decorator is an idiom
   and moved to `packs/clean-arch-python-fastapi/`.
2. **Replaced the hardcoded layout with the `layers` map.** Globs were
   `<backend-root>/core/domain/**`; a project without that directory got a rule that never fired.
3. **Replaced the library blacklist with a derived check.** `check-arch` listed forbidden package
   names by hand — unmaintainable, and it leaked the codebase the pack came from. The rule is now
   "no **bare import specifier** in the domain": language-independent, greppable, and it needs no
   list.
4. **Rewrote each rule as invariant → how to verify → where the syntax comes from.** A reviewer who
   knows only one language can still act on every line.

## Authoring your own pack

### Checklist

- [ ] Create `packs/<your-pack>/` with the same directory layout as this pack.
- [ ] Write `manifest.json` with the same schema as the core manifest; `src` paths relative to your
      pack root.
- [ ] For each skill, `skills/<id>/skill.md` with neutral frontmatter (`name`, `description`,
      `groups`) and a body using only the approved placeholder set (`docs/00-conventions.md` §1).
- [ ] For auto-loading rules, `rules/<id>/rule.md` with `name`, `description`, `path-globs`, body.
      **Choose globs your target actually has** — a non-matching glob fails silently, which is worse
      than failing loudly.
- [ ] Split by tier before writing a line: invariants in the base pack, idioms in a companion pack
      with a pack-unique item id (the id becomes the generated filename, so a shared id means one
      pack overwrites the other).
- [ ] Rules bake their globs at generate time and cannot read config; **skills can** (as `check-arch`
      reads `layers`, and the core `inspect` skill reads `scopes`). Put topology that must vary at
      run time in a skill.
- [ ] New placeholder? The set is frozen per manifest version. It must be added in **five** places at
      once — `RESOLVERS` in `generate.mjs`, both tables in `docs/00-conventions.md` §1,
      `ai-feature-builder.config.example.json`, `test/core-purity-markers.txt` if pack-only, and a
      `manifest.json` `version` bump. Skipping the marker file leaves the purity gate green while
      letting the token leak into `src/`.
- [ ] `check.sh --allow-placeholders packs/<your-pack>` exits 0.
- [ ] Add your pack's groups and items to the matrix in `test/e2e.sh`.
- [ ] Document it in `packs/<your-pack>/README.md`: what it ships, prerequisites (including the
      directory layout it assumes), layout, manifest contract, placeholders used.
