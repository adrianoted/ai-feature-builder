---
name: dependency-rule
description: The single invariant every layer obeys — source dependencies point inward only, toward the domain. Loads for any file inside a layer directory.
path-globs:
  - "{{domain_dir}}/**"
  - "{{application_dir}}/**"
  - "{{infrastructure_dir}}/**"
  - "{{presentation_dir}}/**"
  - "{{composition_dir}}/**"
groups:
  - rules-layers
---

# The Dependency Rule

One invariant governs every other rule in this pack. If a change would break it, the change is
wrong — not the rule.

**Invariant**: source-code dependencies point **inward only**. An inner layer never names an outer
one: not in an import, not in a type annotation, not in a string that is later resolved to an outer
symbol.

```
presentation ─┐
              ├─► application ─► domain
infrastructure┘
                   composition ──► every layer (the only place that may)
```

| Layer | Directory | May depend on | Must never depend on |
|---|---|---|---|
| domain | `{{domain_dir}}` | nothing outside the language itself | every other layer |
| application | `{{application_dir}}` | domain | infrastructure, presentation, composition |
| infrastructure | `{{infrastructure_dir}}` | domain, application | presentation |
| presentation | `{{presentation_dir}}` | application, domain | infrastructure |
| composition | `{{composition_dir}}` | all of them | — |

## Crossing inward without depending outward

**Invariant**: when an inner layer needs work done by an outer one, the inner layer **declares the
contract** and the outer layer implements it. The dependency is then inverted: the implementation
points inward at the declaration.

**Verify**: every outer-layer class that does real work for an inner layer implements a contract
declared in that inner layer. A contract that lives beside its only implementation is not inverted —
it is decoration.

## The composition root

**Invariant**: `{{composition_dir}}` is the **only** place a concrete implementation is constructed
and handed to the code that uses it. Everywhere else, dependencies arrive from outside (constructor,
factory argument, injected parameter) and are typed as contracts.

**Verify**: grep for construction of a repository / gateway / client / use case outside
`{{composition_dir}}`. Constructing domain values inside the domain is fine and expected — this is
about wiring, not about data.

## Error-flow direction

**Invariant**: errors travel **outward**, translated at each boundary, and never carry an inner
detail further out than the layer that understands it.

- domain raises meaning ("this transition is not allowed")
- infrastructure wraps whatever the outside world threw into a contract-level failure
- presentation maps that failure onto its own protocol's vocabulary

**Verify**: no external library's error type is named outside `{{infrastructure_dir}}`; no protocol
status code appears outside `{{presentation_dir}}`.

## Where syntax comes from

This pack states invariants, not syntax. For **how** your stack expresses a contract, an injection,
or an error mapping, read a sibling file already in the layer you are editing and follow it. If the
layer is empty (greenfield), install the matching idiom pack — for example
`add idioms --pack clean-arch-python-fastapi` — and follow that instead. Do not invent a second
style beside an existing one.
