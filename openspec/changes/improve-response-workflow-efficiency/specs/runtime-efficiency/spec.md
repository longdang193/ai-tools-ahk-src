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

#### Scenario: Request wait indicator starts at API dispatch

- **WHEN** selection capture or prompt-menu interaction finishes before the API request is sent
- **THEN** the "Generating response" elapsed time starts at API dispatch and excludes earlier selection and menu time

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

### Requirement: Use one validated configuration snapshot

The application MUST load, normalize, and validate settings, prompts, menu entries, modes, and selection mappings through one authoritative boundary. Consumers MUST use a coherent configuration generation. Parsed menus and normalized selection mappings MUST NOT be repeatedly rebuilt during normal request execution.

#### Scenario: Configuration is loaded

- **WHEN** the application starts or accepts a settings reload
- **THEN** configuration is normalized and validated once and its consumers observe the same generation

### Requirement: Preserve caller-specific defaults

Missing-key defaults MUST remain correct for each caller and MUST NOT depend on which consumer first requested the key.

#### Scenario: An optional key is absent

- **WHEN** multiple consumers request a missing setting with different defaults
- **THEN** each receives its own declared default without a cached value from another consumer

### Requirement: Apply settings reload consistently

Manual and automatic settings reload MUST use one consistent lifecycle and MUST NOT leave hotkeys, diagnostics, automatic-reload behavior, menu checks, or configuration consumers in a mixed generation. Candidate settings MUST be validated before replacing the active configuration. Reload MUST be deferred while capture, review, or a request owns mutable state, and MUST NOT silently discard unfinished review content or open response content.

#### Scenario: Candidate settings are invalid

- **WHEN** a reload candidate fails validation
- **THEN** the active configuration remains usable and the user receives actionable diagnostics

#### Scenario: Reload is requested during owned work

- **WHEN** capture, review, or a request is active
- **THEN** reload is deferred or rejected without interrupting or discarding that work

### Requirement: Keep the wait indicator local by default

The application MUST NOT replace system-wide cursors by default. Users MAY explicitly select a cursor wait indicator for compatibility. If cursor replacement is enabled, the application MUST track ownership and restore only resources it acquired on normal cleanup and shutdown; startup MUST NOT unconditionally overwrite cursors owned by another process or session.

#### Scenario: Default wait indication

- **WHEN** no wait-indicator preference is configured
- **THEN** the application uses a local tooltip/tray indication or no indication and does not alter system cursors

#### Scenario: Cursor indication is explicitly enabled

- **WHEN** a user explicitly configures cursor replacement
- **THEN** the application restores the acquired cursor state on normal request completion and orderly shutdown

### Requirement: Measure complete application overhead

Request measurements MUST begin at the user action boundary and include applicable selection/input-capture, review, preparation, API, parsing, rendering, delivery, and cleanup stages, including early-return outcomes. Review duration MUST be reported separately from machine processing. Measurements MUST include outcome and sample count for comparisons and MUST remain bounded and metadata-only by default.

#### Scenario: Request exits before API dispatch

- **WHEN** capture, validation, review, or cancellation ends a request before dispatch
- **THEN** its measurements record the elapsed applicable stages and truthful terminal outcome

#### Scenario: Input is captured before menu selection

- **WHEN** a target strategy captures input before showing a prompt menu and the user later selects a prompt
- **THEN** the request reports the actual input-capture duration once and keeps menu wait separate from API processing time

#### Scenario: Baseline is compared with a change

- **WHEN** an efficiency improvement is claimed
- **THEN** baseline and changed measurements use equivalent inputs, providers, settings, and output routes and report sample counts, median, and P95
