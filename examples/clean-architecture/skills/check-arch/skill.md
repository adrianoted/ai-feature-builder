---
name: check-arch
description: Verify Clean Architecture compliance by scanning import boundaries, DI patterns, domain purity, and error flow. Use when the user asks to check/verify architecture, clean architecture compliance, dependency flow, layer violations, or forbidden imports.
argument-hint: "[optional: specific file or directory to check]"
groups: ["backend"]
---

# Architecture Compliance Check

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, ask the user:

> What should I check?
> Options: `all` (backend + frontend), `backend` (entire backend), `frontend` (entire frontend), a backend layer (`domain`, `application`, `infrastructure`, `api`), or a specific path.

Wait for the user's response before proceeding. If the user confirms "entire service" or "all", run both the backend (`{{backend_src}}/`) and frontend (`{{frontend_src}}/`) scans.

---

Target: $ARGUMENTS (or `all` — backend + frontend — if not specified)

## Backend Checks (`{{backend_src}}/`)

### 1. Import Violations
Scan for forbidden imports:

**Domain layer** (`{{backend_src}}/core/domain/`):
- Must NOT import from `application`, `infrastructure`, `api`, `config`
- Must NOT import `fastapi`, `pydantic`, `langgraph`, `langchain`
- Allowed: `dataclasses`, `typing`, `abc`, `enum`, stdlib only

**Application layer** (`{{backend_src}}/core/application/`):
- Must NOT import from `infrastructure`, `api`
- Must NOT import `fastapi`, `langgraph`, `langchain`
- Allowed: domain imports, `logging`, `typing`, stdlib

**Infrastructure layer** (`{{backend_src}}/infrastructure/`):
- Must NOT import from `api`
- Can import from domain and application

**API layer** (`{{backend_src}}/api/`):
- Can import from application (use cases, DTOs)
- Must NOT import directly from infrastructure (except config/dependencies)

### 2. Dependency Injection
- Controllers must use `Depends()` injected interfaces, not concrete classes
- Use cases must receive interfaces in their constructor, not concrete implementations

### 3. Domain Purity
- All entities/VOs are `@dataclass(frozen=True)`
- All have `__post_init__` validation
- No mutable state

### 4. Error Flow
- Domain throws domain errors
- Infrastructure wraps external errors
- API maps to HTTP status codes

## Frontend Checks (`{{frontend_src}}/`)

Same dependency rule (Domain ← Application ← DI ← Presentation). Grep-based:

1. **Domain purity** (`core/domain/`): must NOT import `react`, `dexie`/`Dexie`, or anything from `features/`, `shared/infrastructure/`, `shared/api/`.
   - Grep: `import` lines under `core/domain/` matching `react`, `dexie`, `features/`, `shared/infrastructure`, `shared/api`.
2. **Application purity** (`core/application/`): must NOT import `react` or concrete infrastructure (`DexieDatabase`, `fetch` wrappers / HTTP client classes) — interfaces only.
   - Grep: `import` lines under `core/application/` matching `react`, `DexieDatabase`, `shared/infrastructure`.
3. **Features use DI hooks** (`features/`): components must NOT import use cases or repositories directly — only `useXxxService()` hooks from `core/di/hooks`.
   - Grep: `import` lines under `features/` matching `core/application/use-cases`, `core/application/services`, `shared/infrastructure`, `Repository`.
4. **Shared isolation** (`shared/`): must NEVER import from `features/`.
   - Grep: `import` lines under `shared/` matching `features/`.
5. **Single composition root**: concrete classes instantiated only in `core/di/createServiceContainer.ts`.
   - Grep: `new \w+(` outside `core/di/createServiceContainer.ts` in `core/` (entities/VO construction in domain is allowed; flag use-case/service/repository instantiation elsewhere).

## Output Format
Report findings as:
- PASS: [check description]
- FAIL: [check description] — [file:line] [violation detail]

## How to Run
Use the `Grep` tool to scan imports in each layer and verify compliance. Run the Backend Checks for `backend`/layer scopes, the Frontend Checks for `frontend`, and both for `all`. Read-only — do NOT modify any file.
