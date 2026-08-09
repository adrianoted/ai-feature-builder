---
name: add-entity
description: Create a domain type — an entity, a value object, or an enumeration — immutable and validated at construction, with no dependency outside the language. Use when the user asks to add/create an entity, value object, VO, enum, or domain model.
argument-hint: "<entity-or-vo-name> <fields-description>"
groups: ["skills-scaffold"]
---

# Add a Domain Type

## Interactive start (no arguments)

If `$ARGUMENTS` is empty, **create nothing**. Ask:

> What domain type should I create?
> - Name
> - Identity (two instances with the same id are the same thing) or value (compared by contents)?
> - Fields and their types
> - What makes an instance invalid — per field, and across fields

Wait for the answer.

---

Create: $ARGUMENTS

## Step 0 — Read a sibling first (not optional)

Read at least one existing type under `{{domain_dir}}`. This is where the **syntax** comes from:
how immutability is expressed, how construction-time validation is written, how errors are raised,
how the layer exports its types. It also loads the path-scoped `domain-layer` and `dependency-rule`
rules into context — they trigger on **Read**, not on Write.

If the layer is empty, install the idiom pack for your stack (for example
`add idioms --pack clean-arch-python-fastapi`) and follow it instead of inventing a style.

## Step 1 — Decide identity or value

- **Identity**: carries an id; two instances are equal when the ids match; it has a lifecycle.
- **Value**: no id; equal when every field is equal; replaced rather than changed.

Getting this wrong is expensive later. If the thing is meaningful only as "the current state of
something that persists", it has identity.

## Step 2 — Write it

Under `{{domain_dir}}`, in whichever grouping the layer already uses (entities, value objects,
enumerations, errors — follow what is there; do not create a new taxonomy).

Every one of these holds:

- Immutable: no setter, no assignment outside the constructor; a transition returns a new instance.
- Invalid construction fails: every field validated on the construction path — emptiness, range,
  allowed set, type — plus any cross-field rule.
- Pure: **no bare import specifiers** (nothing non-relative and outside the standard library), no
  I/O, no logging, no clock, no randomness.
- Errors raised here speak in domain terms, not in protocol or driver terms.

## Step 3 — Verify before finishing

- [ ] Constructing with each invalid input raises — check one per rule, not just the happy path
- [ ] No bare import specifier in the new file
- [ ] Every transition returns a new instance
- [ ] Identity/value semantics match Step 1
- [ ] Exported the way this layer already exports things
- [ ] A test exists per validation rule (see the `testing` rule: domain tests use no substitutes)
