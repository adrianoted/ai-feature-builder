---
name: testing
description: Testing rules — pytest/pytest-asyncio setup, unit vs integration separation, naming convention, async test pattern, and per-layer test focus.
path-globs:
  - "{{backend_src}}/../tests/**"
groups:
  - rules-backend
---

# Testing Rules

## Framework
- `pytest` + `pytest-asyncio` for async tests
- Run from backend root: `python -m pytest tests/`
- Unit tests: `tests/unit/`
- Integration tests: `tests/integration/`

## Unit Tests (Domain + Application)
- Pure unit tests for domain — NO mocks needed (pure logic)
- Mock domain interfaces for application layer tests
- Test all validation rules and edge cases
- Test error paths explicitly

## Integration Tests (Infrastructure + API)
- Test full API endpoints via FastAPI TestClient
- Test external integrations (may need a test DB or sandbox credentials)
- Test the main flow end-to-end

## Naming Convention
```python
def test_should_[expected]_when_[condition]():
    ...

# Examples:
def test_should_raise_value_error_when_customer_id_empty():
def test_should_return_partial_when_payment_declined():
def test_should_place_order_successfully():
```

## Async Tests
```python
import pytest

@pytest.mark.asyncio
async def test_should_place_order():
    ...
```

## What to Test per Layer
| Layer | Focus | Mocks? |
|-------|-------|--------|
| Domain | Validation, business rules, entity behavior | None |
| Application | Use case orchestration, error handling | Domain interfaces |
| Infrastructure | External calls, error mapping, mapping to entities | External SDKs |
| API | HTTP status codes, request/response format | Use cases |
