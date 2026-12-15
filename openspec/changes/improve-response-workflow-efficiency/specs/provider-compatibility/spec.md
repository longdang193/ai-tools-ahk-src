# Provider compatibility

## ADDED Requirements

### Requirement: Preserve configured model and inference behavior

Provider correctness changes MUST preserve the user's configured model selection and inference parameters. They MUST NOT silently retune token limits, sampling settings, reasoning budgets, or select a different model. Provider adapters MAY normalize wire formats while retaining the configured values.

#### Scenario: Provider request is normalized

- **WHEN** a request is prepared for OpenAI-compatible, Azure, Gemini, or a configured proxy endpoint
- **THEN** the selected model and inference values match the active configuration

### Requirement: Keep provider model resolution consistent

The resolved model used to construct a provider endpoint MUST match the model represented in the corresponding request configuration. Numeric settings MUST be validated consistently before serialization. Existing supported settings MUST either be serialized when supported by that endpoint or be reported as unsupported rather than silently ignored.

#### Scenario: Gemini model is configured

- **WHEN** a Gemini request is prepared
- **THEN** the endpoint and request configuration use the same resolved model

#### Scenario: Optional request parameter is unsupported

- **WHEN** a configured parameter is not supported by the selected provider or endpoint
- **THEN** the application reports or documents the unsupported setting instead of silently implying it was applied

### Requirement: Parse provider response content according to its contract

Response extraction MUST preserve applicable final-answer text parts in provider order and MUST exclude internal or reasoning-only content. Provider parsing changes MUST be validated against representative response fixtures and MUST NOT cause a successful generation to be replayed.

#### Scenario: Gemini response has multiple parts

- **WHEN** a Gemini response contains multiple text parts including non-final or internal content
- **THEN** only applicable user-facing final-answer text is returned in the provider-defined order

### Requirement: Send provider-appropriate authentication

Authentication headers MUST match the selected provider and endpoint. Compatibility with explicitly configured proxy endpoints MUST be preserved and covered by deterministic request-shape checks.

#### Scenario: Request targets a supported provider or proxy

- **WHEN** transport builds authentication headers
- **THEN** it sends the headers required by that provider or configured proxy without leaking credentials to unrelated endpoints

### Requirement: Keep first-run provider setup consistent

First-run provider choices, the default settings template, and setup documentation MUST describe compatible configuration paths. A failed first-run configuration write MUST remain distinguishable from a completed setup so the user can retry without overwriting a pre-existing settings file.

#### Scenario: Provider is selected during first-run setup

- **WHEN** the user chooses a provider in the first-run setup
- **THEN** the resulting `default_mode` and credential field match that provider and the setup instructions describe the available choices

#### Scenario: Settings are configured from the template

- **WHEN** the user copies and edits `settings.ini.default` without using first-run setup
- **THEN** the documentation identifies the template's actual default provider and explains how to select another configured provider

#### Scenario: First-run configuration fails after template creation

- **WHEN** setup creates a settings file but fails before writing the selected provider and required credential
- **THEN** the next launch can safely resume or retry setup and does not treat the incomplete file as a completed configuration
- **AND** an existing user-authored settings file is not deleted or replaced
