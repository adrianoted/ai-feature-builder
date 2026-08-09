---
name: add-endpoint
description: Add an entry point in the presentation layer end to end — domain types, use case, adapter if needed, wire shapes, failure mapping, and wiring. Use when the user asks to add/create an endpoint, route, API, or handler, or names a method+path pair.
argument-hint: "<endpoint-description>"
groups: ["skills-scaffold"]
---

# Add an Entry Point

## Interactive start (no arguments)

If `$ARGUMENTS` is empty, **create nothing**. Ask:

> What entry point should I create?
> - Protocol address — e.g. `POST {{api_prefix}}/orders`
> - What it does, in one sentence
> - Input and output data
> - Who may call it, and what it must reject

Wait for the answer.

---

Create an entry point for: $ARGUMENTS

## Step 0 — Read a sibling in each layer you will touch (not optional)

Read an existing entry point under `{{presentation_dir}}`, the use case behind it, and the wiring in
`{{composition_dir}}`. That is where the syntax comes from, and it loads the path-scoped layer rules
into context — they trigger on **Read**, not on Write.

If a layer is empty, install the idiom pack for your stack and follow it.

## Build inward-out, in this order

The order matters: each step depends only on the ones before it, so nothing is written against a
signature that does not exist yet.

### 1. Domain — only if the rules change

New types or contracts under `{{domain_dir}}`: immutable, validated at construction, no bare import
specifiers. Use the `{{prefix}}add-entity` skill.

### 2. Application — the use case

Contract, boundary input and outcome types, orchestration-only implementation under
`{{application_dir}}`. Use the `{{prefix}}add-usecase` skill. One entry point calls **one** use case.

### 3. Infrastructure — only if something outside is needed

Implement the contracts the domain declared. Use the `{{prefix}}add-adapter` skill.

### 4. Presentation — the entry point itself

Under `{{presentation_dir}}`:

- Wire shapes for input and output, distinct from the boundary types, following this layer's
  existing naming and serialization conventions.
- The handler: validate shape, translate inward, call the use case, translate the outcome back.
  No business branch, no assembly loop, no call into `{{infrastructure_dir}}`.
- A **total** failure mapping: every outcome the use case can return, plus the unexpected case,
  maps onto exactly one protocol answer. The fallback never leaks an internal message or type name.
- Register the handler wherever this layer collects its entry points.

### 5. Composition — wiring

In `{{composition_dir}}`, construct the concrete collaborators and expose the wired use case to the
handler. Nowhere else.

### 6. Documentation

Update whatever describes the interface — schema or collection, API reference, architecture notes —
in this same change. The core `{{prefix}}update-docs` skill covers this (`add dev-helpers` if it is
not installed).

## Verify before finishing

- [ ] `{{presentation_dir}}` imports nothing from `{{infrastructure_dir}}`
- [ ] Every use-case outcome has a protocol answer, and the fallback exposes nothing internal
- [ ] Rejections issued in the handler are all "malformed"; every "not permitted" comes from inside
- [ ] Wiring exists only in `{{composition_dir}}`
- [ ] Tests: the handler with the use case substituted; the use case with its contracts substituted

## After completion

Summarize the files created and modified, grouped by layer, and name the one use case the entry
point delegates to.
