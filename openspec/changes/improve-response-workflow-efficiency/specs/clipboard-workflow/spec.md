# Clipboard workflow

## ADDED Requirements

### Requirement: Reuse captured input

The application MUST capture and validate automatically selected input once and reuse that text for prompt execution. It MUST perform fallback selection only when the initial capture is empty or invalid. Manual-selection workflows MUST continue to capture the user's existing selection.

#### Scenario: Automatic selection succeeds

- **WHEN** automatic selection produces valid text
- **THEN** the same captured text is passed to the prompt without a second copy operation

#### Scenario: Automatic selection needs fallback

- **WHEN** the initial automatic capture is empty or invalid
- **THEN** the existing supported fallback selection is attempted and its result is validated

### Requirement: Preserve clipboard ownership

Clipboard mutations MUST use a short-lived transaction that preserves supported clipboard formats and restores prior contents only while the transaction still owns the clipboard. Input acquisition cleanup MUST finish before review interaction or API execution. Popup generation and cleanup MUST NOT restore an earlier clipboard snapshot over user changes.

#### Scenario: User changes clipboard during generation

- **WHEN** the user copies other content after input acquisition and before the response appears
- **THEN** request completion and popup cleanup leave the user's newer clipboard contents intact

#### Scenario: Review is cancelled

- **WHEN** the user cancels review after input capture
- **THEN** the input clipboard transaction is already complete and all owned temporary state is released

### Requirement: Isolate paste clipboard transaction

Paste output MUST use a separate clipboard transaction whose snapshot is taken immediately before paste. If the target cannot be activated or pasted, the generated result MUST remain recoverable and the failure MUST be reported.

#### Scenario: Paste target activation fails

- **WHEN** the output target cannot be activated
- **THEN** the generated result remains available to the user and the failure is reported without silently losing output
