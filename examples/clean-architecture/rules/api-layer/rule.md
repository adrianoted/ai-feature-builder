---
name: api-layer
description: API layer rules — HTTP-concerns only, Pydantic schemas, DI via Depends(), error-to-HTTP mapping, SSE streaming, and endpoint modification checklist.
path-globs:
  - "{{backend_src}}/api/**"
groups:
  - rules-backend
---

# API Layer Rules

## Role: HTTP Concerns Only
- Validate HTTP input (Pydantic schemas)
- Convert Pydantic → Application DTOs
- Delegate to use cases (injected via `Depends()`)
- Convert DTOs → Pydantic response
- Map errors to HTTP status codes

## NO Business Logic Here
- Controllers do NOT contain if/else on business rules
- Controllers do NOT call infrastructure directly
- Controllers do NOT manipulate domain entities

## Dependency Injection Pattern
```python
from src.config.dependencies import PlaceOrderDeps

@router.post("/orders")
async def place_order(
    request: Request,
    order_request: PlaceOrderRequest,  # Pydantic schema
    usecase: PlaceOrderDeps,           # Injected use case
) -> PlaceOrderResponse:
```

## Error Mapping
| Exception | HTTP Status |
|-----------|-------------|
| `ValueError` | 422 Unprocessable Entity |
| `NotFoundError` | 404 Not Found |
| `PermissionError` | 403 Forbidden |
| `RateLimitError` | 429 Too Many Requests |
| `ConnectionError` | 503 Service Unavailable |
| `RepositoryError` | 502 Bad Gateway |
| Other `Exception` | 500 Internal Server Error |

## Pydantic Schemas
- Live in `schemas.py` next to `router.py`
- Use `Field(...)` with descriptions for OpenAPI docs
- camelCase for JSON fields (frontend convention): `customerId`, `shippingAddress`
- snake_case internally (Python convention)
- Include `response_model` in route decorators

## Streaming (SSE)
- Use `StreamingResponse` with `media_type="text/event-stream"`
- Headers: `Cache-Control: no-cache`, `Connection: keep-alive`, `X-Accel-Buffering: no`
- Yield events via `format_sse_event()` from streaming DTOs
- Always emit error event on failure before closing stream

## When Modifying Endpoints
1. Update Pydantic schemas in `schemas.py`
2. Update router in `router.py`
3. Update the API collection / OpenAPI spec
4. Update API docs
