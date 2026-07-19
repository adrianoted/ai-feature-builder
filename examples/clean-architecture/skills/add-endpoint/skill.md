---
name: add-endpoint
description: Guided creation of a new FastAPI endpoint following Clean Architecture layers (Domain, Application, Infrastructure, API, DI). Use when the user asks to add/create a new endpoint, route, or API, or mentions method+path pairs like POST/GET/PUT/DELETE under the API prefix.
argument-hint: "<endpoint-description>"
groups: ["backend"]
---

# Add New Endpoint

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, **do NOT start creating anything**. Instead, ask the user:

> What endpoint should I create? Please describe:
> - HTTP method and path (e.g., `POST {{api_prefix}}/agents/{id}/run`)
> - What it does (brief description)
> - Input/output data (if known)

Wait for the user's response before proceeding.

---

Create a new endpoint for: $ARGUMENTS

## Step-by-Step Process (follow this order strictly)

### 0. Read existing layer patterns first

Before creating any file, Read at least one existing sibling file in each layer you will touch (e.g. an existing entity, use case, router, and `{{backend_src}}/config/dependencies.py`). This loads the path-scoped layer rules into context — they trigger on **Read**, not on Write/create — and grounds the new code in current patterns.

### 1. Domain Layer (if needed)

- New entities/value objects in `{{backend_src}}/core/domain/entities/` or `value_objects/`
- New interfaces in `{{backend_src}}/core/domain/interfaces/`
- All with `@dataclass(frozen=True)` and `__post_init__` validation

### 2. Application Layer

- **DTO Request**: `{{backend_src}}/core/application/dtos/` — dataclass with `to_domain()` if needed
- **DTO Response**: same directory — with factory methods `create_success()`, `create_failure()`
- **Use Case Interface**: add to `{{backend_src}}/core/application/interfaces/use_cases.py`
- **Use Case Implementation**: `{{backend_src}}/core/application/use_cases/` — inject domain interfaces

### 3. Infrastructure Layer (if needed)

- Implement any new domain interfaces
- Wire into existing providers/orchestrators

### 4. API Layer

- **Pydantic Schema**: `{{backend_src}}/api/<module>/schemas.py` — camelCase fields for JSON
- **Router**: `{{backend_src}}/api/<module>/router.py` — endpoint with DI, error mapping
- Register router in `{{backend_src}}/app.py` if new module

### 5. DI Wiring

- Factory function in `{{backend_src}}/config/dependencies.py` with `@lru_cache(maxsize=1)`
- Type alias: `NewUseCaseDeps = Annotated[INewUseCase, Depends(get_new_usecase)]`
- Add cleanup to `cleanup_dependencies()`

### 6. Documentation Updates

- Update the project's API client collection (the core `{{prefix}}update-docs` skill covers this —
  install it with `add dev-helpers` if it is not present)
- Update the project's API reference doc
- Update the architecture summary timestamp

## After Completion

Provide a concise summary of all files created/modified, grouped by layer.
