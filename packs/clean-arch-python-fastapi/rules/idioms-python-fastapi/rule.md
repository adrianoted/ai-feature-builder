---
name: idioms-python-fastapi
description: Stack idioms for a layered Python/FastAPI backend — how immutability, validation, dependency injection, error mapping, settings, and async tests are actually written. Companion to the clean-architecture layer rules.
path-globs:
  - "{{backend_src}}/**"
groups:
  - idioms
---

# Python + FastAPI Idioms

This rule answers **how**, never **what**. The `clean-architecture` pack states the invariants;
this one shows the syntax that satisfies them in a Python/FastAPI codebase.

Precedence: **a sibling file in the layer you are editing wins over this rule.** These idioms are for
greenfield code, or for a layer that has no example yet.

## Domain — immutability and validation

```python
from dataclasses import dataclass, replace

@dataclass(frozen=True)
class Order:
    id: str
    customer_id: str
    total_cents: int

    def __post_init__(self) -> None:
        if not self.id or not self.id.strip():
            raise ValueError("id cannot be empty")
        if self.total_cents < 0:
            raise ValueError(f"total_cents must be non-negative, got {self.total_cents}")

    def with_total(self, total_cents: int) -> "Order":
        return replace(self, total_cents=total_cents)
```

- `@dataclass(frozen=True)` for entities and value objects — that is the immutability mechanism.
- `__post_init__` is the construction path: validate **every** field there, raise `ValueError`.
- Transitions return `replace(self, …)` or a new instance; never assign to a field.
- Enums are `str`-valued `Enum`s; validate membership against `[m.value for m in SomeEnum]`.
- Contracts are `ABC` + `@abstractmethod`. Forward-reference outer types as strings in annotations
  rather than importing them.
- Standard library only: `dataclasses`, `typing`, `abc`, `enum`, `datetime`. No `fastapi`, no
  `pydantic`, no ORM, no `logging`.

## Application — use cases and boundary types

```python
@dataclass
class PlaceOrderRequest:
    customer_id: str
    items: list[dict]

    def to_domain(self) -> Order: ...

@dataclass
class PlaceOrderResponse:
    order_id: str | None
    error: str | None = None

    @staticmethod
    def succeeded(order_id: str) -> "PlaceOrderResponse":
        return PlaceOrderResponse(order_id=order_id)

    @staticmethod
    def failed(error: str) -> "PlaceOrderResponse":
        return PlaceOrderResponse(order_id=None, error=error)


class PlaceOrderUseCase(IPlaceOrderUseCase):
    def __init__(self, orders: IOrderRepository) -> None:
        self._orders = orders

    async def execute(self, request: PlaceOrderRequest) -> PlaceOrderResponse:
        order = request.to_domain()
        stored = await self._orders.save(order)
        return PlaceOrderResponse.succeeded(stored.id)
```

- Boundary types are `@dataclass` — **not** Pydantic. Pydantic is the wire shape only.
- Outcome construction goes through named `@staticmethod` factories, one per branch.
- Collaborators arrive in `__init__`, typed as domain contracts, stored on private attributes.
- Use cases are `async def execute(...)`; keep the signature stable.
- `logger = logging.getLogger(__name__)`; entry/exit at `info`, decisions at `debug`, failures at
  `error` with `exc_info=True`.

## Infrastructure — implementations and error wrapping

- One class per contract, named for the technology it wraps (`SqlOrderRepository`,
  `HttpPaymentGateway`).
- Wrap every driver/SDK exception in a shared `_handle_error()` on a base adapter and re-raise the
  contract's failure type (`RepositoryError`, `ConnectionError`, …). No driver exception leaves the
  module.
- Lazily initialize and cache the client on `self._client`.
- A retry/timeout decorator implements the **same** contract as the class it wraps and takes it as
  `inner`.
- Mapping between records and domain types lives in a dedicated `mappers.py`, never inline in a
  query method.

## Presentation — routers, schemas, error mapping

```python
@router.post("/orders", response_model=PlaceOrderSchema)
async def place_order(
    body: PlaceOrderRequestSchema,   # Pydantic — the wire shape
    usecase: PlaceOrderDeps,         # Annotated alias from the composition root
) -> PlaceOrderSchema:
    result = await usecase.execute(_to_request(body))
    if result.error:
        raise HTTPException(status_code=422, detail=result.error)
    return PlaceOrderSchema.from_response(result)
```

- Pydantic schemas live in `schemas.py` beside `router.py`; use `Field(...)` descriptions so the
  generated OpenAPI document is usable.
- camelCase on the wire, snake_case in Python — convert in this layer, in one helper per direction.
- Always set `response_model` on the decorator.

Failure mapping (the default table; extend it per entry point):

| Raised | HTTP status |
|--------|-------------|
| `ValueError` | 422 Unprocessable Entity |
| `NotFoundError` | 404 Not Found |
| `PermissionError` | 403 Forbidden |
| `RateLimitError` | 429 Too Many Requests |
| `ConnectionError` | 503 Service Unavailable |
| `RepositoryError` | 502 Bad Gateway |
| anything else | 500 Internal Server Error |

Streaming: `StreamingResponse` with `media_type="text/event-stream"`, headers
`Cache-Control: no-cache`, `Connection: keep-alive`, `X-Accel-Buffering: no`. Emit an error event
before closing the stream on failure.

## Composition root — dependency wiring

The composition root is the package under `{{composition_dir}}`; import its `dependencies` module
from the presentation layer, never a concrete implementation.

```python
@lru_cache(maxsize=1)
def get_place_order_usecase() -> IPlaceOrderUseCase:
    orders = SqlOrderRepository()
    payments = RetryablePaymentGateway(inner=HttpPaymentGateway())
    return PlaceOrderUseCase(orders=orders, payments=payments)

PlaceOrderDeps = Annotated[IPlaceOrderUseCase, Depends(get_place_order_usecase)]
```

- `@lru_cache(maxsize=1)` factories are the singleton mechanism; the **return type is the contract**.
- Export one `Annotated[…, Depends(factory)]` alias per use case — routers depend on the alias only.
- Register `factory.cache_clear()` in `cleanup_dependencies()`, called from the FastAPI `lifespan`
  shutdown path, together with closing clients and pools.
- Settings: a `BaseSettings` subclass in `settings.py` with `env_file=".env"`, imported from the
  composition package. Nothing else reads the environment.

## Tests

```python
@pytest.mark.asyncio
async def test_should_return_failed_when_payment_declined() -> None:
    ...
```

- `pytest` + `pytest-asyncio`; run with `python -m pytest tests/`.
- `tests/unit/` for in-process tests, `tests/integration/` for anything crossing a boundary.
- Name tests `test_should_<expectation>_when_<condition>`.
- Domain tests use no mocks. Application tests mock domain contracts (`unittest.mock.AsyncMock`).
  Presentation tests use FastAPI's `TestClient` with the use case overridden via
  `app.dependency_overrides`.
