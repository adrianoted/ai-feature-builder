---
name: add-provider
description: Add a new LLM provider by extending BaseProvider, integrating the SDK, registering it in ProviderFactory, and wiring error handling. Use when the user asks to add/integrate a new LLM provider, model backend, or SDK (e.g., Mistral, Cohere, Groq, Ollama, etc.).
argument-hint: "<provider-name>"
groups: ["backend"]
---

# Add New LLM Provider

## Interactive Start (No Arguments)

If `$ARGUMENTS` is empty, **do NOT start creating anything**. Instead, ask the user:

> Which LLM provider should I add? Please specify:
> - Provider name (e.g., `Mistral`, `Cohere`, `Groq`)
> - SDK package name (e.g., `mistralai`, `cohere`)
> - Supported model identifiers (e.g., `mistral-large`, `mistral-small`)

Wait for the user's response before proceeding.

---

Add provider: $ARGUMENTS

## Steps

### 0. Read existing patterns first

Before creating any file, Read an existing provider under `{{backend_src}}/infrastructure/providers/` plus `base_provider.py` and `provider_factory.py`. This loads the path-scoped infrastructure-layer rules into context — they trigger on **Read**, not on Write/create — and grounds the new code in current patterns.

### 1. Create Provider Class

In `{{backend_src}}/infrastructure/providers/`:

```python
"""
[Provider] Provider - Infrastructure Layer
Implements ILLMProvider for [Provider] models.
"""
import logging
from typing import AsyncGenerator, List, Optional

from .base_provider import (
    BaseProvider, GenerationConfig, Message, ModelInfo,
    ProviderResponse, UsageInfo, ValidationResult,
)

logger = logging.getLogger(__name__)

class NewProvider(BaseProvider):
    @property
    def name(self) -> str:
        return "provider_name"

    @property
    def supported_models(self) -> List[str]:
        return ["model-1", "model-2"]

    async def validate_credentials(self, model: str) -> ValidationResult:
        try:
            # Minimal test request
            ...
            return ValidationResult(valid=True, provider=self.name, model=model)
        except Exception as e:
            self._handle_error(e, self.name)

    async def generate(self, messages, model, config=None) -> ProviderResponse:
        try:
            formatted = self._format_messages(messages)
            # Call SDK
            ...
            return ProviderResponse(content=..., usage=..., model=model, provider=self.name)
        except Exception as e:
            self._handle_error(e, self.name)

    async def stream_generate(self, messages, model, config=None) -> AsyncGenerator[str, None]:
        try:
            # Stream from SDK
            ...
            yield chunk
        except Exception as e:
            self._handle_error(e, self.name)

    def _format_messages(self, messages: List[Message]):
        # Provider-specific message formatting
        ...
```

### 2. Register in ProviderFactory

In `{{backend_src}}/infrastructure/providers/provider_factory.py`:

- Add to `_PROVIDER_MAP`: `"provider_name": NewProvider`
- Add model prefixes to `_MODEL_PREFIXES`

### 3. Add SDK Dependency

- Add SDK to the backend dependency manifest (e.g. `requirements.txt` / `pyproject.toml`)
- Run `pip install` to verify

### 4. Test

- Add unit test for message formatting
- Add integration test for credential validation

## Checklist

- [ ] Extends `BaseProvider`
- [ ] All abstract methods implemented
- [ ] `_handle_error()` used for all SDK exceptions
- [ ] Registered in `ProviderFactory`
- [ ] SDK added to the dependency manifest
- [ ] Client lazily initialized
- [ ] `close()` cleans up resources
