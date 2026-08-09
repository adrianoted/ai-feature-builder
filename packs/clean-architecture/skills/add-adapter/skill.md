---
name: add-adapter
description: Implement an inner contract in the infrastructure layer — repository, gateway, or client adapter — with the external dependency confined, foreign errors wrapped, and records mapped to domain types. Use when the user asks to add/create a repository, gateway, adapter, client, or integration with an external system.
argument-hint: "<what-it-talks-to> <contract-name>"
groups: ["skills-scaffold"]
---

# Add an Infrastructure Adapter

## Interactive start (no arguments)

If `$ARGUMENTS` is empty, **create nothing**. Ask:

> What should this adapter talk to?
> - The external system (store, service, platform API) and the library used to reach it
> - Which inner contract it implements — or, if none exists yet, what the inner layer needs in its
>   own words
> - The operations needed, and what each returns in domain terms
> - How it fails: not found, rejected, unavailable, timed out

Wait for the answer.

---

Create an adapter for: $ARGUMENTS

## Step 0 — Read a sibling first (not optional)

Read one existing implementation under `{{infrastructure_dir}}` plus the contract it satisfies. That
is where the syntax comes from — how the client is held, how errors are wrapped, how mapping is
organized. It also loads the `infrastructure-layer` and `dependency-rule` rules into context.

If the layer is empty, install the idiom pack for your stack and follow it.

## Step 1 — Find or declare the contract

The contract belongs in `{{domain_dir}}`, phrased in domain vocabulary: what the inner layer needs,
never how it is obtained. `save`, `find_by_id`, `charge` — not `execute_query`, not `post_json`.

If it already exists, implement it as-is. If it does not, declare it inward **first**: a contract
written next to its only implementation inverts nothing and leaves the dependency pointing outward.

## Step 2 — Implement under `{{infrastructure_dir}}`

- One implementation per contract, named for the technology it wraps.
- The external library is named **here and nowhere else** in the repository. No vendor type appears
  in any signature an inner layer can see.
- Every call to the outside is bounded by a timeout with a defined behavior on exhaustion.
- Every foreign error is caught and re-raised as a failure the contract declares, carrying the
  operation and the identifier — never the vendor's payload. Use this layer's shared wrapping
  helper; if there is none, add one, and add it once.

## Step 3 — Map at the edge

Translate records, rows, and payloads into domain types in a dedicated mapper — not inline in the
call methods. No storage or wire shape travels inward: if an inner layer knows a column name or a
wire attribute, the mapping has leaked.

## Step 4 — Cross-cutting behavior, if needed

Retries, caching, and circuit breaking are added by wrapping this implementation in another
implementation of the **same** contract, taking it as an argument. Callers must not be able to tell
which one they hold.

## Step 5 — Wire it

In `{{composition_dir}}`, construct the adapter and hand it to whatever consumes the contract. That
is the only place this construction may appear. Register whatever teardown the composition root
performs (closing clients, draining pools).

## Step 6 — Verify before finishing

- [ ] Grep the external package name across the repository — every hit is under
      `{{infrastructure_dir}}` or `{{composition_dir}}`
- [ ] No foreign error type escapes; each declared failure has a test that provokes it
- [ ] Mapping lives in one place and is tested against a realistic record
- [ ] Every external call has a timeout
- [ ] Nothing under `{{domain_dir}}` or `{{application_dir}}` imports this file
