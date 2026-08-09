# Flow Examples

Three end-to-end flows covering common install and update scenarios. All examples assume:
- The builder is cloned to `~/tools/ai-feature-builder`
- Your project lives at `~/projects/my-app`

---

## Flow 1 — Core-only install (Python + Cursor project)

You have a Python project and use Cursor. You want the spec-driven workflow skills: `analysis`,
`spec`, `implement`, and `cleanup`. No architecture-specific pack needed.

### 1. Create the config

```bash
~/tools/ai-feature-builder/aifb.sh init --target ~/projects/my-app
# init: wrote ~/projects/my-app/ai-feature-builder.config.json
```

### 2. Edit `ai-feature-builder.config.json`

Open `~/projects/my-app/ai-feature-builder.config.json` and fill in your project values. A core-only install
only needs the core-required keys — no pack-only paths required.

```json
{
  "prefix": "my-",
  "agents": ["cursor"],
  "paths": {
    "spec_dir": "docs/specs"
  },
  "git": { "base_branch": "main" },
  "trello": { "board": "Engineering", "prefix": "TASK" }
}
```

Only `cursor` is listed in `agents` — no Claude files are generated.
The `prefix` `"my-"` means skills appear as `my-spec`, `my-implement`, etc.

### 3. Add the group

```bash
~/tools/ai-feature-builder/aifb.sh add spec-workflow --target ~/projects/my-app
# add: analysis  (2 file(s))
# add: spec      (2 file(s))
# add: implement (2 file(s))
# add: cleanup   (2 file(s))
```

### 4. Output files

```
my-app/
├── .cursor/
│   └── skills/
│       ├── my-analysis/SKILL.md
│       ├── my-spec/SKILL.md
│       ├── my-implement/SKILL.md
│       └── my-cleanup/SKILL.md
└── .ai-feature-builder/
    └── installed.json
```

Inside each `SKILL.md`, placeholder values are already resolved:
`{{spec_dir}}` → `docs/specs`, `{{base_branch}}` → `main`, `{{prefix}}` → `my-`, etc.

---

## Flow 2 — Install the clean-architecture pack

You have a layered project — in any language — and you want the layer rules, the scaffolding
skills, and the compliance check for both Claude and Cursor.

### 1. Init and configure

```bash
~/tools/ai-feature-builder/aifb.sh init --target ~/projects/my-app
```

Edit `ai-feature-builder.config.json`. Add the core-required keys plus the `layers` map for the
`clean-architecture` pack (copy from the `//pack:clean-architecture` blocks in the example config):

```json
{
  "prefix": "ca-",
  "agents": ["claude", "cursor"],
  "paths": { "spec_dir": "docs/implementation" },
  "git": { "base_branch": "main" },
  "api": { "prefix": "/api/v2" },
  "layers": {
    "domain":         "app/domain",
    "application":    "app/usecases",
    "infrastructure": "app/adapters",
    "presentation":   "app/http",
    "composition":    "app/wiring",
    "tests":          "app/tests"
  },
  "trello": { "board": "Engineering", "prefix": "ENG" }
}
```

The directory names are **yours** — the pack only needs the mapping. Values are paths from the repo
root, not relative to a source root. All six keys are required: a rule's globs are baked at generate
time, so generation fails loudly on a missing key rather than emitting a rule that matches nothing.
`api.prefix` is used by `add-endpoint` alone.

### 2. Install the pack

```bash
~/tools/ai-feature-builder/aifb.sh add rules-layers skills-scaffold arch-check \
    --pack clean-architecture --target ~/projects/my-app
# add: dependency-rule       (2 file(s))
# add: domain-layer          (2 file(s))
# add: application-layer     (2 file(s))
# add: infrastructure-layer  (2 file(s))
# add: presentation-layer    (2 file(s))
# add: boundary-dtos         (2 file(s))
# add: testing               (2 file(s))
# add: add-entity            (2 file(s))
# add: add-usecase           (2 file(s))
# add: add-adapter           (2 file(s))
# add: add-endpoint          (2 file(s))
# add: check-arch            (2 file(s))
```

### 3. Output files

```
my-app/
├── .claude/
│   ├── skills/
│   │   ├── ca-add-endpoint/SKILL.md
│   │   ├── ca-add-entity/SKILL.md
│   │   ├── ca-add-adapter/SKILL.md
│   │   ├── ca-add-usecase/SKILL.md
│   │   └── ca-check-arch/SKILL.md
│   └── rules/
│       ├── dependency-rule.md
│       ├── domain-layer.md
│       ├── application-layer.md
│       ├── infrastructure-layer.md
│       ├── presentation-layer.md
│       ├── boundary-dtos.md
│       └── testing.md
├── .cursor/
│   ├── skills/
│   │   ├── ca-add-endpoint/SKILL.md
│   │   └── …
│   └── rules/
│       ├── domain-layer.mdc
│       └── …
└── .ai-feature-builder/
    └── installed.json
```

Inside every generated file, `{{domain_dir}}` resolves to `app/domain` and `{{api_prefix}}` to
`/api/v2`. No hardcoded paths remain.

### 4. Verify the rules actually load

The one failure mode worth checking by hand: a glob that matches nothing produces a rule that never
fires, and nothing reports it. Open a file under each configured layer and confirm the matching rule
comes into context. If it does not, the `layers` value is pointing at the wrong directory.

```bash
~/tools/ai-feature-builder/aifb.sh list --target ~/projects/my-app
# add-endpoint       skill  clean-architecture  2 file(s)
# add-entity         skill  clean-architecture  2 file(s)
# add-adapter        skill  clean-architecture  2 file(s)
# add-usecase        skill  clean-architecture  2 file(s)
# check-arch         skill  clean-architecture  2 file(s)
```

### 5. Greenfield? Add the idioms for your stack

The skills all start with "read a sibling in this layer first" — that is what makes them
stack-agnostic. On an empty layer there is no sibling, so install the idiom pack matching your
stack; it supplies the syntax and nothing else:

```bash
~/tools/ai-feature-builder/aifb.sh add idioms --pack clean-arch-python-fastapi --target ~/projects/my-app
# add: idioms-python-fastapi  (2 file(s))
```

It needs `paths.backend_src` (its glob) and `layers.composition` (named in its wiring section).
A sibling file always wins over it.

---

## Flow 3 — Update after pulling a new builder version

You installed skills previously. The builder has new improvements. Pull and re-generate in one step.

### 1. Pull the new builder

```bash
cd ~/tools/ai-feature-builder
git pull
```

### 2. Re-generate all installed items

```bash
~/tools/ai-feature-builder/aifb.sh update --target ~/projects/my-app
# add: analysis   (2 file(s))
# add: spec       (2 file(s))
# add: implement  (2 file(s))
# add: cleanup    (2 file(s))
```

`update` reads the ledger at `my-app/.ai-feature-builder/installed.json`, replays `add` for every tracked item
with the current canonical sources and your existing `ai-feature-builder.config.json`, and overwrites only the
builder-managed files. Your own `.claude/` or `.cursor/` content is never touched. Items installed
from a pack are re-resolved against the correct pack automatically — no `--pack` flag needed.

### 3. Update a single item

If you only need to refresh one skill after editing its canonical source:

```bash
~/tools/ai-feature-builder/aifb.sh add implement --target ~/projects/my-app
# add: implement  (2 file(s))
```

`add` on an already-installed item regenerates and overwrites it — no need to `remove` first.
