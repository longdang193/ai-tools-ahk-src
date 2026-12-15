# Clipboard workflow

## ADDED Requirements

### Requirement: Reuse captured input

The application MUST capture and validate automatically selected input once and reuse that text for prompt execution. It MUST perform fallback selection only when the initial capture is empty or invalid. Manual-selection workflows MUST continue to capture the user's existing selection.

#### Scenario: Automatic selection succeeds

- **WHEN** automatic selection produces valid text
- **THEN** the same captured text is passed to the prompt without a second copy operation

#### Scenario: Windows Terminal selection is preserved

- **WHEN** the active process is Windows Terminal and the user invokes a prompt with text already selected
- **THEN** the application captures the selection from the invoking window before showing the prompt menu, uses the terminal copy shortcut, and does not replace the selection

#### Scenario: Input capture fails

- **WHEN** selected text cannot be acquired or validated
- **THEN** the application reports the capture failure instead of silently abandoning the prompt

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

### Requirement: Validate the asynchronous output target

Before automatic paste, the application MUST validate captured window and process identity and focused-control or selection identity where reliably available. It MUST NOT paste into a demonstrably changed target or reconstruct a possibly changed selection. Window-handle or process equality alone MUST NOT prove that the original document, tab, cursor, or selection is unchanged.

#### Scenario: Target changes during generation

- **WHEN** the original document, tab, focus, or selection is demonstrably changed before the response is delivered
- **THEN** the application does not paste into that target and makes the generated response recoverable

#### Scenario: Target identity is unverifiable

- **WHEN** the application cannot reliably establish whether the original selection remains active
- **THEN** it follows the configured unverified-target policy and reports the chosen recovery outcome

#### Scenario: Captured target is temporarily not foreground

- **WHEN** the captured target window still exists with matching process, class, and focused control but is not foreground when the response arrives
- **THEN** foreground status alone does not classify the target as changed; when the configured policy permits paste, the application activates the captured target and validates it again before pasting

### Requirement: Define recovery for unverifiable targets

For targets whose selection identity cannot be verified, the application MUST follow a documented, configurable safety policy and preserve generated output through a recovery route.

#### Scenario: Unverified target uses recovery policy

- **WHEN** selection identity cannot be established reliably
- **THEN** the configured policy determines whether output is shown in a response window or copied for recovery, and automatic paste occurs only if that policy explicitly permits it

### Requirement: Make clipboard ownership detection conservative

Sequence numbers MAY signal clipboard interference but MUST NOT alone establish authorship. Input capture MUST confirm that the target remains foreground. Windows Terminal MAY accept a broker-owned or ownerless update after its explicit copy shortcut. Clipboard handling MUST preserve supported formats and MUST NOT restore older contents over intervening changes.

#### Scenario: External update occurs during capture

- **WHEN** another process changes the clipboard during an input-capture transaction
- **THEN** the application detects or conservatively assumes interference and does not overwrite that external content during restoration

#### Scenario: Windows Terminal brokers its copy update

- **WHEN** the Windows Terminal copy shortcut changes the clipboard sequence while the captured terminal remains foreground, but the clipboard owner is a broker process or is unavailable
- **THEN** the terminal selection is accepted; other applications still require clipboard ownership to match their target process
