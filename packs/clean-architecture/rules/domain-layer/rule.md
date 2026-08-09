---
name: domain-layer
description: Domain layer invariants — immutability, validation at construction, purity (no bare imports, no I/O), and contracts declared here but implemented outside.
path-globs:
  - "{{domain_dir}}/**"
groups:
  - rules-layers
---

# Domain Layer

The innermost layer: the rules of the business, expressed in the language itself and nothing else.
Every invariant below is stated as **what must hold**, **how to check it**, and **where the syntax
comes from** — the syntax is your project's, not this rule's.

## Immutability

**Invariant**: once constructed, domain state never changes. A transition returns a **new** instance
rather than mutating the current one.

**Verify**: no setters; no assignment to a field outside the constructor; a transition method's
return type is the domain type itself, not `void`/`None`.

**Syntax**: take it from a sibling already in this layer. Do not invent a second immutability
mechanism beside the one in use.

## Validation at construction

**Invariant**: an invalid instance must not be constructible. Validation lives on the construction
path, so no caller can hold a broken object.

**Verify**: every field is checked (emptiness, range, allowed set, type); constructing with invalid
input fails loudly; no caller re-validates what construction already guarantees.

**Syntax**: whatever the layer already uses to run code at construction time.

## Purity

**Invariant**: the domain imports nothing outside the language itself.

**Verify**: **no bare import specifiers** — every import in this layer is either relative to this
layer or part of the standard library. A bare (non-relative, non-standard-library) specifier is a
third-party or outer-layer dependency and is a violation, whatever it is called. This one check
replaces any list of forbidden library names.

Also absent from this layer:

- I/O of any kind — no network, no filesystem, no database, no console
- logging
- reading the clock or a random source directly (pass the value in instead — otherwise the layer is
  untestable and its behavior is not reproducible)
- framework or serialization annotations

## Identity vs. value

**Invariant**: a type either has identity (two instances with the same id are the same thing) or is
compared by its contents. Pick one per type and be consistent.

**Verify**: types with identity carry an id and compare by it; types without identity compare field
by field and carry no id.

## Contracts

**Invariant**: the domain **declares** what it needs from the outside world and never implements it.
The declaration names only domain types.

**Verify**: every contract declared here has zero implementations inside this layer, and no
declaration mentions a type defined outside the domain.

## Errors

**Invariant**: domain errors express a rule that was broken, in domain vocabulary. They never carry
a status code, a driver error, or a serialized payload.

**Verify**: error types defined here are constructible from domain values alone.

## Checklist for a new domain type

- [ ] Immutable, with transitions returning new instances
- [ ] Invalid construction fails; every field validated
- [ ] No bare import specifiers; no I/O, logging, clock, or randomness
- [ ] Identity or value semantics chosen deliberately
- [ ] Contracts declared, not implemented
- [ ] Exported the way this layer already exports things
