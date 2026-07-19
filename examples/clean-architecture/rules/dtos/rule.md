---
name: dtos
description: DTO rules — data carriers only (not domain entities), @dataclass not Pydantic, request/response/streaming DTO patterns, and layer boundary conventions.
path-globs:
  - "{{backend_src}}/core/application/dtos/**"
groups:
  - rules-backend
---

# DTO Rules

## DTOs are NOT Domain Entities
- DTOs carry data across layer boundaries
- They are `@dataclass` (NOT Pydantic) — Pydantic is for API schemas
- They can reference domain types but are not domain objects

## Request DTOs
- Receive data from presentation layer
- `to_domain()` method to convert to domain entity
- Validate structure (not business rules — that's domain's job)

```python
@dataclass
class PlaceOrderRequestDTO:
    customer_id: str
    items: list[dict]
    ...
    def to_domain(self) -> Order:
        return Order(customer_id=int(self.customer_id), lines=..., ...)
```

## Response DTOs
- Return data to presentation layer
- Factory methods for different outcomes:
  - `create_success(order_id, transaction_id, result, metadata)`
  - `create_partial(order_id, transaction_id, result, failed_items, metadata)`
  - `create_failure(order_id, transaction_id, error_message, partial_result, metadata)`

## Streaming DTOs
- SSE event types (progress): `stream_start`, `update`, `stream_end`, `error`
- `format_sse_event(event)` → `"event: {type}\ndata: {json}\n\n"`
- Each event is a dataclass with `event_type` and `to_dict()`

## Conventions
- Request DTOs use snake_case (Python convention)
- Pydantic schemas use camelCase (JSON/frontend convention)
- Conversion happens in the API layer (`_convert_pydantic_to_dto()`)
