---
name: add-entity
description: Create a new domain entity or value object with a frozen dataclass and full runtime validation in __post_init__. Use when the user asks to add/create a new entity, value object, VO, enum, or domain model in the Python backend.
argument-hint: "<entity-or-vo-name> <fields-description>"
groups: ["backend"]
---

# Add New Domain Entity / Value Object

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, **do NOT start creating anything**. Instead, ask the user:

> What entity or value object should I create? Please describe:
> - Name (e.g., `AgentConfig`, `ExecutionResult`)
> - Type: Entity (has identity/id) or Value Object (equality by value)?
> - Fields and their types
> - Validation rules (e.g., non-empty strings, numeric ranges, allowed enum values)

Wait for the user's response before proceeding.

---

Create: $ARGUMENTS

## Step 0 — Read existing patterns first

Before creating any file, Read at least one existing entity or value object under `{{backend_src}}/core/domain/` (e.g. a file in `value_objects/`). This loads the path-scoped domain-layer rules into context — they trigger on **Read**, not on Write/create — and grounds the new code in current patterns.

## Template

```python
"""
[Name] - Domain Layer
[Description of what this represents]
"""
from dataclasses import dataclass
from typing import Optional

@dataclass(frozen=True)
class NewEntity:
    """
    Immutable [entity/value object] representing [description].

    Attributes:
        field1: Description
        field2: Description
    """
    field1: str
    field2: int
    optional_field: Optional[str] = None

    def __post_init__(self):
        """Validate all fields on initialization."""
        # String validation
        if not self.field1 or not self.field1.strip():
            raise ValueError("field1 cannot be empty")

        # Numeric range validation
        if self.field2 < 0:
            raise ValueError(f"field2 must be non-negative, got {self.field2}")

        # Enum validation (if applicable)
        # valid_values = [v.value for v in SomeEnum]
        # if self.field not in valid_values:
        #     raise ValueError(f"Invalid value '{self.field}'. Must be one of: {valid_values}")

    # Factory method (if construction is complex)
    @staticmethod
    def create(field1: str, field2: int) -> "NewEntity":
        return NewEntity(field1=field1, field2=field2)
```

## Placement

- **Entity** (has identity/id): `{{backend_src}}/core/domain/entities/`
- **Value Object** (no identity, equality by value): `{{backend_src}}/core/domain/value_objects/`
- **Enum**: `{{backend_src}}/core/domain/enums/`

## Checklist

- [ ] `@dataclass(frozen=True)` — immutable
- [ ] `__post_init__` validates ALL fields
- [ ] Strings: not empty, stripped
- [ ] Numbers: valid ranges
- [ ] Enums: runtime validation against allowed values
- [ ] Types: `isinstance()` checks where needed
- [ ] No external imports (only stdlib)
- [ ] No logging, no side effects
- [ ] Update `__init__.py` for exports
