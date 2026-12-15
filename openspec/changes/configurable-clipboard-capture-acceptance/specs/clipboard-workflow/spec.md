# Clipboard workflow

## ADDED Requirements

### Requirement: Apply configurable acceptance to uncertain clipboard ownership

Capture MUST require fresh readable valid text and a valid target. Owner identity MUST NOT be a universal acceptance gate or proof of source. The `allow_unverified_clipboard_owner` setting MUST default to `false`. When enabled, fresh text with uncertain ownership MAY proceed normally; when disabled, it requires confirmation through the existing Review Before Send interaction. The application MUST NOT use executable identity as the universal ownership policy.

#### Scenario: Explicit setting permits uncertain owner

- **GIVEN** a fresh clipboard update contains readable valid text and the captured target remains valid
- **AND** clipboard owner evidence is missing or differs from the target
- **AND** `allow_unverified_clipboard_owner` is enabled
- **WHEN** capture evaluates the candidate
- **THEN** the text proceeds through normal prompt execution without claiming exact provenance

#### Scenario: Conservative setting routes uncertain owner through review

- **GIVEN** a fresh clipboard update contains readable valid text and the captured target remains valid
- **AND** clipboard owner evidence is missing or differs from the target
- **AND** `allow_unverified_clipboard_owner` is disabled
- **WHEN** capture evaluates the candidate
- **THEN** the existing Review Before Send interaction asks the user to confirm the captured text before dispatch

#### Scenario: Uncertain input is not confirmed

- **WHEN** uncertain-owner text is declined or the existing confirmation path cannot be presented
- **THEN** the application does not dispatch the text and provides a recoverable outcome

#### Scenario: Stale clipboard is never accepted

- **WHEN** the copy action produces no fresh clipboard update
- **THEN** the application does not submit pre-existing clipboard contents, regardless of the owner policy setting

### Requirement: Reassess clipboard evidence for the text being read

The application MUST evaluate freshness and available ownership evidence against the same clipboard candidate that supplies the captured text. If clipboard contents change during a text read, the application MUST discard the candidate and reassess the current update before accepting text. Sequence and owner evidence MUST NOT be described as proof of exact provenance.

#### Scenario: Clipboard changes during a read

- **WHEN** the clipboard sequence changes between the beginning and end of reading a candidate
- **THEN** the candidate is discarded and the new clipboard update is evaluated independently before any text is accepted

#### Scenario: Stable candidate is accepted

- **WHEN** a fresh candidate remains unchanged for the duration of a successful text read and passes the configured acceptance policy
- **THEN** the text from that candidate is used for the request

### Requirement: Read delayed clipboard text within one bounded capture window

After issuing copy, the application MUST continue checking for usable text after empty reads and transient access errors within the existing deadline. Clipboard changes during a read MUST cause reassessment in that same window. The application MUST NOT unconditionally recopy, add a separate retry budget, or add a mandatory stabilization delay. Deadline exhaustion MUST stop dispatch and report a recoverable failure.

#### Scenario: Text becomes available after an empty read

- **WHEN** a fresh update initially yields empty text and usable text becomes readable before the existing deadline
- **THEN** the application accepts the usable text without repeating the copy action

#### Scenario: Clipboard read temporarily fails

- **WHEN** a clipboard read raises a transient access error and the existing capture deadline has not expired
- **THEN** the application retries the read within the same deadline

#### Scenario: Capture deadline expires

- **WHEN** no usable fresh candidate can be read before the existing deadline
- **THEN** capture ends with a visible, recoverable failure and no request is dispatched

### Requirement: Preserve the invocation target through deferred capture

Menu-triggered capture MUST retain the target identified when the user invoked the menu, regardless of whether clipboard acquisition happens before or after menu display. The application MUST validate that target before sending the copy action and before accepting captured text. A target change MUST be reported distinctly from owner uncertainty and MUST NOT cause capture from the newly foreground window.

#### Scenario: Deferred capture keeps the original target

- **WHEN** the prompt menu is opened for target A and capture is deferred until a prompt is chosen
- **THEN** capture validates and uses target A rather than substituting whichever window is then foreground

#### Scenario: Target changes before copy or acceptance

- **WHEN** the original target is no longer valid at a required validation checkpoint
- **THEN** the application stops capture without sending copy to the new foreground target or dispatching captured text

#### Scenario: Invocation target is unavailable

- **WHEN** the menu opens but the invocation target cannot be identified
- **THEN** choosing a prompt reports a recoverable capture failure without capturing from the current foreground window

### Requirement: Restrict whole-document fallback

Whole-document selection MUST be disabled by default. If enabled, it MAY run only when a final sequence check shows no fresh update and the original target is active. Recheck freshness immediately before the selection-changing command. It MUST NOT run after fresh unreadable data, transient read error, uncertain ownership, copy failure, target change, or timeout after a fresh update.

#### Scenario: Opted-in fallback after no clipboard update

- **GIVEN** whole-document fallback is enabled
- **AND** capture observed no fresh clipboard update
- **AND** the original target remains valid
- **WHEN** fallback eligibility is evaluated
- **THEN** the application may select all in the original target and capture once more

#### Scenario: Late clipboard update blocks fallback

- **GIVEN** whole-document fallback is enabled
- **AND** capture initially reports no fresh update
- **WHEN** a fresh clipboard update appears during the final wait or before fallback
- **THEN** the application does not send Ctrl+A and reports a recoverable capture failure

#### Scenario: Fallback is blocked for an invalid capture

- **WHEN** capture observed a fresh but unreadable candidate, uncertain ownership, copy failure, or target change
- **THEN** whole-document fallback does not run
