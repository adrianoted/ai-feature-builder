---
name: add-usecase
description: Create a new use case in the application layer with interface, request/response DTOs, implementation, and DI wiring. Use when the user asks to add/create a new use case, application service, or business-logic orchestrator in the Python backend.
argument-hint: "<use-case-name> <description>"
groups: ["backend"]
---

# Add New Use Case

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, **do NOT start creating anything**. Instead, ask the user:

> What use case should I create? Please describe:
> - Use case name (e.g., `RunAgentUseCase`)
> - What it does (brief description)
> - Input data and expected output
> - Which domain interfaces it will need (if known)

Wait for the user's response before proceeding.

---

Create use case for: $ARGUMENTS

## Steps

### 0. Read existing patterns first

Before creating any file, Read at least one existing use case under `{{backend_src}}/core/application/use_cases/` plus its interface and DTOs. This loads the path-scoped application-layer rules into context — they trigger on **Read**, not on Write/create — and grounds the new code in current patterns.

### 1. Define Interface

Add to `{{backend_src}}/core/application/interfaces/use_cases.py`:

```python
class INewUseCase(ABC):
    @abstractmethod
    async def execute(self, request: RequestDTO) -> ResponseDTO:
        pass
```

### 2. Create DTOs

In `{{backend_src}}/core/application/dtos/`:

- Request DTO: `@dataclass` with input fields, optional `to_domain()` method
- Response DTO: `@dataclass` with output fields, factory methods (`create_success`, `create_failure`)

### 3. Implement Use Case

In `{{backend_src}}/core/application/use_cases/`:

```python
class NewUseCase(INewUseCase):
    def __init__(self, dependency: IDomainInterface):
        self.dependency = dependency

    async def execute(self, request: RequestDTO) -> ResponseDTO:
        # 1. Convert DTO → Domain
        # 2. Validate
        # 3. Delegate to injected interface
        # 4. Build response DTO
```

### 4. Wire DI

In `{{backend_src}}/config/dependencies.py`:

- Add `@lru_cache(maxsize=1)` factory function
- Create type alias `NewUseCaseDeps = Annotated[INewUseCase, Depends(get_new_usecase)]`
- Add cleanup to `cleanup_dependencies()`

### 5. Export

Update `__init__.py` files as needed for clean imports.

## Checklist

- [ ] Interface defined in `application/interfaces/`
- [ ] DTOs created with proper factory methods
- [ ] Implementation injects ONLY domain interfaces
- [ ] DI wired with `@lru_cache` singleton
- [ ] Type alias created for controller injection
- [ ] Cleanup registered
