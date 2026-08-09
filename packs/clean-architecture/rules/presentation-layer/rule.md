---
name: presentation-layer
description: Presentation layer invariants — protocol concerns only, translate in and out, map failures onto the protocol's vocabulary, and never reach past the application layer.
path-globs:
  - "{{presentation_dir}}/**"
groups:
  - rules-layers
---

# Presentation Layer

Where the system meets whoever is calling: an HTTP route, a message consumer, a CLI command, a
screen. The protocol changes; the invariants do not.

## Protocol concerns only

**Invariant**: this layer validates the shape of what arrived, translates it inward, hands it to one
use case, translates the outcome back, and describes failures in the protocol's own vocabulary.
That is the whole job.

**Verify**: an entry point reads as translate → delegate → translate. A branch on a business
condition means a rule leaked out of the domain; a loop assembling a result means orchestration
leaked out of the application layer.

**Syntax**: from a sibling entry point in this layer.

## Reach exactly one layer inward

**Invariant**: this layer talks to `{{application_dir}}` and to domain types. It never touches
`{{infrastructure_dir}}`.

**Verify**: no bare import specifier here resolves into `{{infrastructure_dir}}`. The one legitimate
adjacency is `{{composition_dir}}`, which supplies the already-wired use case — that is wiring, not
a dependency on infrastructure.

## Shape validation, not rule validation

**Invariant**: this layer checks that the input *is what it claims to be* — present, well-typed,
parseable. Whether it is *allowed* is the domain's decision.

**Verify**: rejections issued here are all of the "malformed" kind; every "not permitted" or
"impossible" answer comes back from inside as an outcome and is translated, not decided.

## Failure mapping is total

**Invariant**: every failure the use case can return, plus the unexpected case, maps onto exactly
one protocol-level answer. The mapping is declared in one place per entry point, not scattered.

**Verify**: enumerate the outcomes of the use case being called — each has a mapping; the fallback
answer never exposes an internal message, type name, or stack trace.

## The wire shape is this layer's business

**Invariant**: naming conventions, serialization, pagination envelopes, and streaming framing belong
here and stop here. Inner layers keep their own conventions.

**Verify**: no inner layer contains a wire-format name; conversion happens in this layer, once per
direction.

## Long-lived responses

**Invariant**: a streamed or incremental response is still a translation of use-case output. Any
failure mid-stream is emitted to the client in the stream's own error form before the stream closes
— never left to a silent disconnect.

**Verify**: every stream has an error path that emits before closing, and a close path that runs on
both success and failure.

## When you change an entry point

1. Update the input and output shapes together.
2. Update the failure mapping for any new outcome.
3. Update whatever documents the interface (schema, collection, reference doc) in the same change —
   an entry point whose contract is undocumented is a regression.
