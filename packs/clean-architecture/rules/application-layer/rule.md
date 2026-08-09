---
name: application-layer
description: Application layer invariants — use cases orchestrate and never decide, dependencies arrive as contracts, boundary types in and out, and failures returned rather than leaked.
path-globs:
  - "{{application_dir}}/**"
groups:
  - rules-layers
---

# Application Layer

One use case = one thing the system does for someone. It sequences work; it does not know the rules
of the business (that is the domain) and it does not know how anything is actually done (that is
infrastructure).

## Orchestration only

**Invariant**: a use case coordinates. Every business decision is delegated to a domain type; every
technical action is delegated through a contract.

**Verify**: the body reads as a sequence of steps — translate input, ask the domain, call a
contract, build output. A conditional on a *business* condition is a rule that belongs in the
domain. A conditional on a *flow* outcome (it succeeded / it did not) is fine here.

**Syntax**: from a sibling use case in this layer.

## Dependencies arrive as contracts

**Invariant**: a use case receives its collaborators from outside and knows them only as contracts
declared in the domain. It never constructs one and never names a concrete implementation.

**Verify**: no bare import specifier resolving into `{{infrastructure_dir}}`, `{{presentation_dir}}`,
or `{{composition_dir}}`; every collaborator is typed as a domain contract; nothing here is
constructed that has behavior rather than data.

## Boundary types in, boundary types out

**Invariant**: a use case takes and returns **boundary types** (see the `boundary-dtos` rule), not
the outer world's request/response objects and not raw domain entities.

**Verify**: the signature names only boundary types or domain types. No protocol object, no
serialization type, no framework type appears in it.

## Failures are results, not surprises

**Invariant**: a use case returns an outcome — success, partial, failure — for every situation it
anticipated. It lets only genuinely unexpected errors propagate.

**Verify**: anticipated failures (not found, rejected, declined, unavailable) come back as a value
the caller can inspect; the outcome type covers every branch the use case can take.

## Stable signatures

**Invariant**: use-case signatures are the layer's public surface. Changing one is a change to
`{{presentation_dir}}` and to every test that names it.

**Verify**: before altering a signature, grep for its uses and update them in the same change.

## Observability

**Invariant**: this layer may record *what happened* (entry, outcome, timing). It never records the
data itself when that data could be sensitive — no credentials, no tokens, no personal data.

**Verify**: every logged value is either a domain identifier or a status.

**Syntax**: from a sibling. Do not add a second logging mechanism beside the one in use.
