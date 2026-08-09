---
name: infrastructure-layer
description: Infrastructure layer invariants — implement inner contracts, confine every external dependency, wrap foreign errors, and map records to domain types at the edge.
path-globs:
  - "{{infrastructure_dir}}/**"
groups:
  - rules-layers
---

# Infrastructure Layer

Everything the outside world forces on you lives here: storage, network, third-party services,
platform APIs. This layer is the **swappable** one — replacing a database or a vendor must not touch
any other layer.

## Implements, never defines

**Invariant**: every unit of behavior here implements a contract declared in `{{domain_dir}}`. This
layer adds no contract of its own that an inner layer must know about.

**Verify**: each class here names an inner contract it satisfies; nothing in `{{domain_dir}}` or
`{{application_dir}}` imports a type defined here.

## Confinement

**Invariant**: an external dependency (driver, client, SDK, ORM, protocol library) is named **only**
inside this layer. Its types never appear in a signature that an inner layer can see.

**Verify**: grep the external package name across the repository — every hit is under
`{{infrastructure_dir}}` or `{{composition_dir}}`. If an inner layer knows the vendor's name, the
abstraction has already failed.

## Error wrapping is mandatory

**Invariant**: no foreign error escapes this layer. Every error from an external dependency is
caught and re-raised as a failure the contract declares, with enough context to diagnose and nothing
that only the vendor understands.

**Verify**: every external call site is inside a handler; no inner layer catches a foreign error
type; wrapped errors carry the operation and the identifier, not the vendor's stack payload.

**Syntax**: from the shared error-wrapping helper this layer already has. If none exists yet, add
one — one, not one per adapter.

## Mapping at the edge

**Invariant**: records, rows, and payloads are translated into domain types **here**, in a dedicated
mapper. A storage or wire shape never travels inward.

**Verify**: no inner layer names a column, field key, or wire attribute; a change to the external
shape touches only its mapper.

## Cross-cutting behavior is a wrapper

**Invariant**: retries, timeouts, caching, and circuit breaking are added by wrapping an
implementation in another implementation of the **same** contract. Callers stay unaware.

**Verify**: the wrapper's declared contract equals the wrapped one's; no inner layer knows whether
it holds a plain or a wrapped instance.

## Every external call is bounded

**Invariant**: an external call has a timeout and a defined behavior on exhaustion. Nothing waits
forever.

**Verify**: each client construction or call site sets a bound, and exhaustion surfaces as a
contract-level failure.

## Observability

**Invariant**: log the call (target, operation, outcome), never the payload when it could carry
credentials or personal data.
