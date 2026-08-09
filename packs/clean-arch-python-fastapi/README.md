# Clean Architecture — Python/FastAPI idiom pack

An **idiom pack**: it carries no architectural rule of its own. It answers the one question the
stack-agnostic [`clean-architecture`](../clean-architecture/README.md) pack deliberately refuses to
answer — *how is this invariant written in my stack?*

| | Base pack | This pack |
|---|---|---|
| Says | dependencies point inward; the domain is immutable and pure | `@dataclass(frozen=True)`, `__post_init__`, `@lru_cache` factories, `Annotated[…, Depends(…)]` |
| Survives a language change | yes | no — that is the point |
| Needed when | always | greenfield code, or a layer with no sibling to copy from |

## What it ships

| Group | Item | Type |
|-------|------|------|
| `idioms` | `idioms-python-fastapi` | rule |

One rule, one pack-unique id. That id is what keeps it collision-free: rules generate to
`.claude/rules/<name>.md` / `.cursor/rules/<name>.mdc`, so a second idiom pack for another stack
installs alongside this one without either overwriting the other in the ledger.

Its glob is coarse (`{{backend_src}}/**`) on purpose: the rule loads for **any** backend file, next
to whichever layer rule matched, instead of duplicating the layer topology a second time.

## Prerequisites

```json
{
  "paths": { "backend_src": "src/backend" },
  "layers": { "composition": "src/backend/config" }
}
```

`backend_src` scopes the glob; `composition` is named in the body so the DI section points at your
actual composition root instead of a hardcoded import path. Installing the base pack already
requires the full `layers` map, so in practice you have both.

## Installing

```bash
# base pack first — the invariants
./ai-feature-builder/aifb.sh add rules-layers skills-scaffold arch-check \
    --pack clean-architecture --target /my/project

# then the idioms for this stack
./ai-feature-builder/aifb.sh add idioms --pack clean-arch-python-fastapi --target /my/project
```

`remove`, `update`, and `list` take no `--pack` — each ledger entry records its own origin.

## Precedence

The rule states it in its own body, and it matters: **a sibling file in the layer you are editing
wins over this pack.** These idioms are the fallback when there is nothing to copy from — they must
never be used to argue a working codebase into a different style.

## Writing an idiom pack for another stack

Copy this one and replace the content. The contract is short:

- [ ] `packs/clean-arch-<stack>/` with `manifest.json` (same schema as the core manifest) and one
      rule under `rules/idioms-<stack>/rule.md`.
- [ ] The item id **is** the generated filename — make it stack-unique (`idioms-ts-nest`,
      `idioms-angular`), never a base-pack name.
- [ ] One group, `idioms`, so the install line reads the same for every stack.
- [ ] Coarse glob only. Layer topology belongs to the base pack; repeating it here means two rules
      disagree the first time a project moves a directory.
- [ ] Tier 3 only. If a sentence would still be true after a rewrite in another language, it belongs
      in the base pack, not here.
- [ ] `check.sh --allow-placeholders packs/clean-arch-<stack>` exits 0, and the pack is added to the
      matrix in `test/e2e.sh`.
