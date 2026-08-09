---
name: testing
description: Testing invariants for a layered codebase — what each layer's tests prove, what may be substituted at each level, and naming that states the expectation.
path-globs:
  - "{{tests_dir}}/**"
groups:
  - rules-layers
---

# Testing

The layer under test determines what the test proves and what may be substituted. Get that pairing
wrong and the suite is either slow and flaky or green and meaningless.

## What each layer's tests prove

| Layer under test | Proves | May be substituted |
|---|---|---|
| domain | rules hold; invalid construction fails; transitions produce the right next state | **nothing** — if a domain test needs a substitute, the domain is not pure |
| application | the use case sequences correctly and returns the right outcome per branch | the domain contracts it depends on |
| infrastructure | mapping is faithful and foreign errors are wrapped into contract failures | the external system (or a disposable real instance) |
| presentation | translation in and out, and the failure mapping | the use case |

**Verify**: a domain test with a substitute in it is a bug in the domain, not in the test.

## One reason to fail

**Invariant**: a test exercises one behavior and fails for one reason. Setup that spans several
layers means the test is really an integration test and belongs with them.

**Verify**: the assertion block names one outcome.

## The name states the expectation

**Invariant**: a test's name says what should happen and under which condition, in domain
vocabulary — readable without opening the body.

**Verify**: the name contains an expectation and a condition. "works", "test 2", or a bare method
name fail this.

**Syntax**: follow the naming pattern already used in `{{tests_dir}}`. Do not introduce a second one.

## Failure paths are tested first-class

**Invariant**: every anticipated failure has a test. Rejected input, missing record, external
outage, and partial success are behaviors, not edge cases.

**Verify**: each branch of a use case's outcome type appears in at least one test.

## Fast tests and slow tests are separated

**Invariant**: tests that touch nothing outside the process are separated from tests that do, so the
fast set can run on every change.

**Verify**: the split is visible in the directory layout or the test selection mechanism, and the
fast set has no external dependency.

## Determinism

**Invariant**: no test depends on the wall clock, a random seed, network availability, execution
order, or leftover state from another test.

**Verify**: time and randomness arrive as injected values; each test builds and disposes of its own
state.

**Syntax**: the runner, the substitution mechanism, and the asynchronous-test form all come from the
existing suite under `{{tests_dir}}`. If the suite is empty, take them from the idiom pack for your
stack.
