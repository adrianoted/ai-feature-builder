---
name: infrastructure-layer
description: Infrastructure layer rules — implement domain interfaces, mandatory error wrapping, repository/gateway/adapter patterns, and logging conventions.
path-globs:
  - "{{backend_src}}/infrastructure/**"
groups:
  - rules-backend
---

# Infrastructure Layer Rules

## Role: Implement Domain Interfaces
- Every class here implements a domain interface (`IOrderRepository`, `IPaymentGateway`, `INotificationService`)
- Framework-specific code is CONFINED here (ORM, HTTP clients, cloud SDKs)
- This layer is SWAPPABLE — replacing the ORM or DB should only touch this layer

## Error Wrapping is MANDATORY
- NEVER leak driver/SDK exceptions to upper layers
- Wrap external errors: `RepositoryError`, `ConnectionError`, `PaymentDeclinedError`
- Use a shared `_handle_error()` helper on the base adapter
- Include useful context but no SDK internals

## Repository Pattern
- Implement `IOrderRepository` against the concrete store
- Map rows/records ↔ domain entities in a dedicated mapper — never expose ORM models upward
- Keep queries here; the application layer sees only interface methods

## Gateway / Adapter Pattern
- Extend a `BaseAdapter(ABC)` for new external integrations (payment, email, storage)
- Implement the interface methods the domain declares
- Client caching: `self._client` initialized lazily
- A mapper converts between domain types and the external service's format

## Resilience Pattern
- `RetryablePaymentGateway` is a decorator over the concrete gateway with retry + exponential backoff
- The decorator implements the same domain interface — callers stay unaware
- Time out external calls; surface `ConnectionError`/`RepositoryError` on exhaustion

## Logging
- Log external API/DB calls at `debug` level
- Log integration errors at `error` level
- Include the integration name and operation in log context
- NEVER log API keys or request bodies containing sensitive data
