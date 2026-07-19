---
name: application-layer
description: Application layer rules — orchestration-only use cases, constructor DI via interfaces, DTO patterns, logging conventions, and error handling.
path-globs:
  - "{{backend_src}}/core/application/**"
groups:
  - rules-backend
---

# Application Layer Rules

## Role: Orchestration Only
- Use cases coordinate domain objects and infrastructure via interfaces
- NO business logic here — delegate to domain
- NO direct infrastructure imports — only domain interfaces

## Dependency Injection
- Constructor receives interfaces: `def __init__(self, orders: IOrderRepository)`
- NEVER import concrete classes (e.g., `SqlOrderRepository`)
- Return types are interfaces or DTOs

## Use Case Pattern
```python
class SomeUseCase(ISomeUseCase):
    def __init__(self, dependency: IDomainInterface):
        self.dependency = dependency

    async def execute(self, request: RequestDTO) -> ResponseDTO:
        # 1. Convert DTO → Domain entity
        # 2. Validate via domain
        # 3. Delegate to injected interface
        # 4. Build response DTO
```

## DTOs (Data Transfer Objects)
- DTOs are NOT domain entities — they are data carriers for the boundary
- Use `@dataclass` (not Pydantic) for DTOs
- Factory methods: `create_success()`, `create_failure()`, `create_partial()`
- `to_domain()` method to convert to domain entity

## Logging
- `logger = logging.getLogger(__name__)`
- Log use case entry/exit at `info` level
- Log decisions at `debug` level
- Log errors at `error` level with `exc_info=True`
- NEVER log sensitive data (API keys, tokens, PII)

## Error Handling
- Catch domain errors, add context, re-raise or wrap
- `ValueError` for validation failures
- `RuntimeError` for execution failures
- Always return a result (success/partial/failure) — don't let exceptions leak

## Interfaces
- Use case interfaces live in `application/interfaces/use_cases.py`
- Define `async def execute(self, request: DTO) -> DTO`
- Keep signatures stable — changing them impacts presentation layer
