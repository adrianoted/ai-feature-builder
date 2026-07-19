---
name: config-di
description: Configuration and DI rules — lru_cache factory functions, interface return types, Annotated type aliases, settings via BaseSettings, and lifespan cleanup.
path-globs:
  - "{{backend_src}}/config/**"
groups:
  - rules-backend
---

# Configuration & DI Rules

## Dependency Injection Pattern
- Factory functions with `@lru_cache(maxsize=1)` for thread-safe singletons
- Return types are INTERFACES (not concrete classes)
- Type aliases with `Annotated[Interface, Depends(factory)]` for clean controller signatures

```python
@lru_cache(maxsize=1)
def get_place_order_usecase() -> IPlaceOrderUseCase:
    orders = SqlOrderRepository()
    payments = RetryablePaymentGateway(inner=PaymentGatewayAdapter())
    return PlaceOrderUseCase(orders=orders, payments=payments)

PlaceOrderDeps = Annotated[IPlaceOrderUseCase, Depends(get_place_order_usecase)]
```

## Adding a New Use Case to DI
1. Create factory function with `@lru_cache(maxsize=1)`
2. Wire dependencies (infra → application)
3. Return type = interface
4. Create type alias: `NewUseCaseDeps = Annotated[INewUseCase, Depends(get_new_usecase)]`
5. Add `factory.cache_clear()` to `cleanup_dependencies()`

## Settings (Pydantic BaseSettings)
- Source: `.env` file + environment variables
- `settings.py` uses `BaseSettings` with `env_file=".env"`
- Access via `from src.config.settings import settings`
- Key settings: `HOST`, `PORT`, `DEBUG`, `LOG_LEVEL`, `ALLOWED_ORIGINS`, `REQUEST_TIMEOUT`

## Cleanup
- `cleanup_dependencies()` called on app shutdown (FastAPI lifespan)
- Clears all `@lru_cache` instances
- Cleans up external client and connection-pool resources
