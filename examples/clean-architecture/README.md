# Clean Architecture Pack

A worked example of an architecture-specific AI Feature Builder pack. Ships 5 backend skills and 7
backend layer rules for projects following the Clean Architecture pattern.

> This pack doubles as a template: the section [Authoring your own pack](#authoring-your-own-pack)
> walks you through building a pack for any other pattern (hexagonal, DDD, MVC, …) by following the
> same structure.

## What this pack ships

| Group | Items | Purpose |
|-------|-------|---------|
| `backend` | `add-endpoint`, `add-entity`, `add-usecase`, `add-provider`, `check-arch` | Guided skill commands for adding Clean-Arch constructs |
| `rules-backend` | `domain-layer`, `application-layer`, `infrastructure-layer`, `api-layer`, `config-di`, `dtos`, `testing` | Auto-loading layer rules for the backend |

## Prerequisites

These pack-only config keys must be present in `ai-feature-builder.config.json` before installing:

```json
{
  "paths": {
    "backend_src": "src/backend",
    "frontend_src": "src/frontend"
  },
  "api": { "prefix": "/api" }
}
```

The shipped `ai-feature-builder.config.example.json` includes these under `//pack:clean-architecture` comment
blocks. Merge the values into your `paths` and `api` objects, then run `init` and `add`.

## Installing

```bash
# Core skills alongside the pack (typical setup)
./ai-feature-builder/aifb.sh add spec-workflow --target /my/project
./ai-feature-builder/aifb.sh add backend rules-backend --pack clean-architecture --target /my/project
```

`remove`, `update`, and `list` need no `--pack` flag — each installed item records its origin in
the ledger and the commands look it up automatically.

## Pack layout

```
examples/clean-architecture/
├── manifest.json
├── skills/
│   ├── add-endpoint/skill.md
│   ├── add-entity/skill.md
│   ├── add-usecase/skill.md
│   ├── add-provider/skill.md
│   └── check-arch/skill.md
└── rules/
    ├── domain-layer/rule.md
    ├── application-layer/rule.md
    ├── infrastructure-layer/rule.md
    ├── api-layer/rule.md
    ├── config-di/rule.md
    ├── dtos/rule.md
    └── testing/rule.md
```

Source paths in `manifest.json` are relative to this pack root (`examples/clean-architecture/`).
The generator (`generate.mjs`) is unchanged — only the installer's source resolution differs.

## Manifest contract

A pack manifest is **identical in schema** to the core manifest:

```json
{
  "version": 1,
  "description": "…",
  "groups": {
    "<group-name>": ["<item-id>", "…"]
  },
  "items": {
    "<item-id>": {
      "type": "skill",
      "src": "skills/<id>/skill.md",
      "agents": ["claude", "cursor"]
    }
  }
}
```

The only difference from the core manifest: `src` paths are relative to the **pack root**
(`examples/<name>/`), not the builder root.

## Placeholders used

Pack skills and rules use the same placeholder set as the core, plus the three pack-only
placeholders (see `docs/00-conventions.md` §1):

| Placeholder | Config key | Example resolved value |
|-------------|------------|----------------------|
| `{{prefix}}` | `prefix` | `ca-` |
| `{{spec_dir}}` | `paths.spec_dir` | `docs/implementation` |
| `{{base_branch}}` | `git.base_branch` | `main` |
| `{{trello_board}}` | `trello.board` | `Development` |
| `{{trello_prefix}}` | `trello.prefix` | `TASK` |
| `{{backend_src}}` | `paths.backend_src` | `src/backend` |
| `{{frontend_src}}` | `paths.frontend_src` | `src/frontend` |
| `{{api_prefix}}` | `api.prefix` | `/api` |

No hardcoded names, paths, or branch names appear in any canonical source. The de-branding guard
(`check.sh`) enforces this: `check.sh --allow-placeholders examples/clean-architecture` must exit 0.

## How the skills and rules were extracted

The skills and rules in this pack originated in a single-project configuration and were extracted
by:

1. **Identifying architecture-coupled content** — any skill that referenced specific layer paths
   (`domain/`, `application/`, `infrastructure/`, `api/`), framework names, or architecture
   decision rules was deemed pack-only and moved out of core.
2. **Replacing hardcoded values with placeholders** — source paths became `{{backend_src}}` /
   `{{frontend_src}}`, API prefixes became `{{api_prefix}}`.
3. **Stripping project-specific context** — references to specific entity names, service names,
   or business logic were removed; skills describe the *pattern*, not the project.
4. **Moving to `examples/clean-architecture/`** — items valid for any project following the same
   pattern landed here; items too project-specific were discarded.

## Authoring your own pack

Use this pack as a starting point. The checklist below applies to any architecture pattern.

### Checklist

- [ ] Create `examples/<your-pack>/` with the same directory layout as this pack.
- [ ] Write `manifest.json` with the same schema as the core manifest. Set `src` paths relative
      to your pack root, not the builder root.
- [ ] For each skill, create `skills/<id>/skill.md` with neutral YAML frontmatter (`name`,
      `description`, `groups`) and a Markdown body that uses only the approved placeholder set
      (see `docs/00-conventions.md` §1). No hardcoded project names, paths, or branch names.
- [ ] To ship auto-loading layer rules too, create `rules/<id>/rule.md` with `name`,
      `description`, `path-globs`, and a Markdown body. Rules auto-load when a file matching
      `path-globs` is in the agent context.
- [ ] If your pack needs project-specific paths not already in the placeholder set, confirm with
      the builder maintainer before adding new placeholders — the set is frozen per manifest version.
      Pack-only placeholders (`{{backend_src}}`, `{{frontend_src}}`, `{{api_prefix}}`) are
      available for reuse by any pack that makes the same assumptions.
- [ ] Run `check.sh --allow-placeholders examples/<your-pack>` — must exit 0 (no banned tokens,
      only expected `{{…}}` placeholders in source files).
- [ ] Add your pack's groups and items to the test matrix in `test/e2e.sh` so the CI gate covers
      them on every push.
- [ ] Document the pack in its own `examples/<your-pack>/README.md` following the structure of
      this file: what it ships, prerequisites, layout, manifest contract, placeholders used.
