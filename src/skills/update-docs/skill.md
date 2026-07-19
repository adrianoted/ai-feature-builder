---
name: update-docs
description: Sync documentation artifacts after backend code changes — API client collection, API reference, architecture summary, layer-specific docs, and framework guides. Use when the user asks to update docs, sync documentation, refresh the API collection, or after adding/removing endpoints, entities, use cases, or providers.
argument-hint: "[optional: what changed]"
groups: ["dev-helpers"]
---

# Update Documentation Artifacts

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, ask the user:

> What changed? Please describe briefly (e.g., "added a POST /agents/run endpoint", "updated AgentConfig entity").
> This helps me update only the relevant parts of the documentation.

If the user says "everything" or "all", perform a full sync of all artifacts.

---

Changes made: $ARGUMENTS

## Artifacts to Update

> Paths below are **conventional examples**. Discover the actual locations in the target project
> before editing (see the Search Strategy below) — do not assume a fixed layout.

### 1. API Client Collection

**File**: the project's API client collection (e.g. a Postman/Insomnia export such as `postman/collection.json`).

- Add/update/remove endpoints as needed
- Update request body schemas
- Update response examples
- Verify environment variables

### 2. API Reference Documentation

**File**: the project's API reference doc (e.g. an `api-reference.md` under the docs directory).

- Update endpoint descriptions
- Update request/response schemas
- Update error codes
- Add examples for new endpoints

### 3. Architecture Summary

**File**: the project's architecture summary doc (e.g. `ARCHITECTURE_SUMMARY.md`).

- Update the `Last Updated: YYYY-MM-DD` timestamp to today
- Update endpoint summary if endpoints changed
- Update component list if new components were added

### 4. Layer-Specific Docs

Search the project's documentation directory for content affected by the change, and update only
the relevant files. Typical categories (map to whatever the project actually has):

| Category | Update when |
|----------|-------------|
| Architecture overview | Architecture changes, new layers |
| Domain layer | New entities, value objects, interfaces |
| Application layer | New use cases, DTOs |
| Infrastructure layer | New providers, executors, orchestrators |
| API layer | New endpoints, schemas |
| Dependency injection | DI wiring changes |
| API reference | Any API change (see §2 above) |
| Deployment / configuration | Config/env changes |
| Framework/runtime guides | Request-flow, graph, checkpointer, streaming, or error-handling changes |

### 5. Rules (`.claude/rules/` and `.cursor/rules/`)

Grep both rule directories for the changed component/pattern name. Update any rule file whose
documented pattern changed. When a rule changes on one side, mirror the equivalent file on the
other side (`.claude/rules/*.md` ↔ `.cursor/rules/*.mdc`).

### 6. Archived/Research Docs

These are planning docs. When a feature is **removed**, add a deprecation note at the top of affected
files. Do **not** rewrite content.

```markdown
> **Archived**: This document describes implementation as of YYYY-MM-DD. Since then, [feature] has been removed/changed. See the current documentation directory for up-to-date docs.
```

### 7. OpenAPI Verification

- If the framework auto-generates an OpenAPI schema (e.g. FastAPI `/docs`) — verify schemas are correct
- Check that request/response models have proper field descriptions

## Search Strategy

Before updating, search for the changed component name across ALL `.md` files using the `Grep` tool:

```
Grep pattern="<component_name>" glob="**/*.md"
```

This ensures no doc file is missed, regardless of location.

## Process

1. Run a broad grep for the changed symbol/endpoint across all `.md` files
2. Read each file that has a match
3. Update only the affected parts — don't rewrite entire docs
4. Report what was updated

## Important

- Only update what actually changed — don't rewrite entire docs
- Keep the existing format and style
- Update timestamps where present
- For archived docs: prefer deprecation notes over full rewrites
