---
name: add-usecase
description: Create a use case in the application layer — contract, boundary input/outcome types, orchestration-only implementation, and wiring in the composition root. Use when the user asks to add/create a use case, application service, or business-flow orchestrator.
argument-hint: "<use-case-name> <description>"
groups: ["skills-scaffold"]
---

# Add a Use Case

## Interactive start (no arguments)

If `$ARGUMENTS` is empty, **create nothing**. Ask:

> What use case should I create?
> - Name — one thing the system does for someone
> - Input it receives, outcome it returns
> - Every outcome it can produce, including the failures worth distinguishing
> - What it needs from the outside world (storage, a third party, a clock)

Wait for the answer.

---

Create a use case for: $ARGUMENTS

## Step 0 — Read a sibling first (not optional)

Read one existing use case under `{{application_dir}}` together with its contract and its boundary
types. That is where the syntax comes from — how collaborators are received, how outcomes are
constructed, how the layer logs. It also loads the `application-layer`, `boundary-dtos`, and
`dependency-rule` rules into context.

If the layer is empty, install the idiom pack for your stack and follow it.

## Step 1 — Name the contract

Declare the use case's contract in `{{application_dir}}`, mentioning only boundary and domain types.
This is the surface `{{presentation_dir}}` will depend on; keep it stable.

## Step 2 — Boundary types

In `{{application_dir}}`, one input type and one outcome type:

- Input: plain data, plus the translation into domain types. No business rule.
- Outcome: one named construction path per branch (succeeded / partially succeeded / failed), so a
  caller never has to infer what happened from a null field.

Both are distinct from the wire shapes in `{{presentation_dir}}` and from domain types, even if the
fields currently coincide.

## Step 3 — Implement, orchestrating only

The implementation:

- receives every collaborator from outside, typed as a **domain contract** — it constructs none of
  them and names nothing under `{{infrastructure_dir}}`
- reads as translate → ask the domain → call a contract → build the outcome
- delegates each business decision to a domain type; a conditional on a business condition here is a
  rule in the wrong layer
- returns an outcome for every anticipated failure instead of letting it propagate

## Step 4 — What the use case needs from the outside

If it needs something that does not exist yet: declare the **contract in `{{domain_dir}}`** and
implement it under `{{infrastructure_dir}}` (the `{{prefix}}add-adapter` skill does exactly this).
Never the reverse — a contract declared next to its implementation inverts nothing.

## Step 5 — Wire it

In `{{composition_dir}}`, construct the concrete collaborators and hand them to the use case. This
is the only place in the codebase where that may happen. Follow the wiring form already used there,
including whatever teardown the composition root performs on shutdown.

## Step 6 — Verify before finishing

- [ ] The contract names only boundary and domain types
- [ ] The implementation imports nothing from `{{infrastructure_dir}}` or `{{presentation_dir}}`
- [ ] Every outcome branch is reachable and tested, failures included
- [ ] Wiring exists in `{{composition_dir}}` and nowhere else
- [ ] Tests substitute the domain contracts, not concrete implementations
