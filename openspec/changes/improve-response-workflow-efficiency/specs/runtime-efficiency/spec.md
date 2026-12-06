# Runtime efficiency

## ADDED Requirements

### Requirement: Privacy-preserving stage measurements

When diagnostics are enabled, the application MUST measure input acquisition, request preparation, API round trip and retry time, parsing, rendering, cleanup, and total processing time. Review wait MUST be reported separately. Measurements MUST NOT include credentials, selected text, prompts, or raw request/response bodies.

#### Scenario: Diagnostic request completes

- **WHEN** a request reaches any terminal outcome with diagnostics enabled
- **THEN** one compact record reports applicable stage durations and retry, cancellation, truncation, or error counts without sensitive content

#### Scenario: Review interaction occurs

- **WHEN** the user spends time reviewing a prompt
- **THEN** review duration is distinguishable from processing and provider latency

### Requirement: Evidence-led efficiency changes

Changes to model/output budgets, serialization, headers, configuration caching, stylesheet loading, or renderer lifetime MUST preserve supported providers and existing prompt behavior. Performance improvements MUST be claimed only when equivalent baseline and changed measurements support them.

#### Scenario: Prompt output budget is changed

- **WHEN** a prompt-specific output budget is applied
- **THEN** long-input requirements and provider truncation behavior are validated and incomplete output is not silently used

#### Scenario: Renderer reuse is considered

- **WHEN** a viewer or renderer is reused to reduce setup cost
- **THEN** measured savings justify retained resources and independent visible responses remain correct

#### Scenario: Performance result is reported

- **WHEN** a performance comparison is reported
- **THEN** it uses equivalent provider/settings and representative short, long, and error cases, and separates review, network, inference, and local processing time
