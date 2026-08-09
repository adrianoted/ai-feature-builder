---
name: boundary-dtos
description: Boundary-type invariants — data carriers that cross a layer boundary, distinct from domain types and from wire types, with translation owned by exactly one side.
path-globs:
  - "{{application_dir}}/**"
  - "{{presentation_dir}}/**"
groups:
  - rules-layers
---

# Boundary Types

A **boundary type** is a plain data carrier that crosses a layer boundary: the input a use case
accepts, the outcome it returns. It exists so that two layers can talk without either one having to
know the other's internal shapes.

## Three shapes, not one

**Invariant**: the wire shape, the boundary shape, and the domain shape are distinct types even when
their fields currently coincide.

| Shape | Lives in | Knows about |
|---|---|---|
| wire | `{{presentation_dir}}` | the protocol: names, encoding, versioning |
| boundary | `{{application_dir}}` | the use case's input and outcome |
| domain | `{{domain_dir}}` | the rules of the business |

**Verify**: collapsing two of them means a protocol rename becomes a domain change. If that is true
today, it is a violation regardless of how convenient it felt.

## Data, not behavior

**Invariant**: a boundary type carries data and, at most, translation. It holds no business rule,
enforces no invariant beyond structure, and has no dependency the domain would not accept.

**Verify**: its only methods build it, or translate it to/from an adjacent shape. Anything that
*decides* belongs in the domain.

## Translation has one owner

**Invariant**: each boundary crossing is translated by exactly one side, and always the same side.

- wire ↔ boundary: owned by `{{presentation_dir}}`
- boundary ↔ domain: owned by `{{application_dir}}`

**Verify**: no wire type is named inside `{{application_dir}}`; no wire type is constructed from a
domain type directly, skipping the boundary shape.

## Outcomes are explicit

**Invariant**: an outcome type can express every result the use case can produce — including partial
success — without the caller inspecting an error to find out what happened.

**Verify**: each outcome is constructed through a named path (succeeded / partially succeeded /
failed) so the reading side never guesses from a null field.

## Structure, not permission

**Invariant**: a boundary type may verify that it is structurally complete. It never decides whether
the operation is allowed.

**Verify**: any check here has an answer of the form "this field is missing / unparseable", never
"this is not permitted".

**Syntax**: from a sibling boundary type already in `{{application_dir}}`. If there is none yet
(greenfield), take it from the idiom pack for your stack.
