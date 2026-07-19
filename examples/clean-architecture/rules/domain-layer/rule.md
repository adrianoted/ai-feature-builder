---
name: domain-layer
description: Domain layer rules — immutable frozen dataclasses, mandatory runtime validation, zero external dependencies, and domain patterns (entities, value objects, enums, errors).
path-globs:
  - "{{backend_src}}/core/domain/**"
groups:
  - rules-backend
---

# Domain Layer Rules

## Immutable by Design
- ALL entities and value objects use `@dataclass(frozen=True)`
- NO mutable state — use factory methods that return new instances (e.g., `with_status()`)

## Runtime Validation is MANDATORY
- Every `__post_init__` MUST validate all fields
- Validate strings are not empty: `if not self.field or not self.field.strip()`
- Validate enums at runtime: `if value not in [s.value for s in SomeEnum]`
- Validate numeric ranges: `if not (0.0 <= self.discount_rate <= 1.0)`
- Validate types explicitly: `if not isinstance(self.field, expected_type)`
- NEVER trust incoming data — always validate

## Zero External Dependencies
- Only import from `dataclasses`, `typing`, `abc`, `enum` (stdlib)
- NO framework imports (FastAPI, Pydantic, SQLAlchemy)
- NO logging — domain is pure logic
- NO side effects

## Interfaces (Contracts)
- Use `ABC` + `@abstractmethod` for interfaces
- Interfaces define WHAT, not HOW
- Type hints reference forward declarations for infra types (e.g., `"OrderRecord"`)
- Interfaces live here, implementations live in infrastructure

## Patterns in This Project
- **Entities**: have identity (`id`), validated in `__post_init__`
- **Value Objects**: no identity, equality by value (e.g., `Money`, `Address`)
- **Enums**: string enums with `.value`
- **Errors**: domain-specific, no infra details
- **Services**: pure domain logic

## Checklist for New Domain Object
1. `@dataclass(frozen=True)`
2. `__post_init__` with full validation
3. Factory method if construction is complex (e.g., `create_initial()`)
4. No imports from outside `core/domain/`
5. No logging, no side effects
