# Clipboard workflow

## ADDED Requirements

### Requirement: Reuse captured input

The application MUST capture and validate automatically selected input once and reuse that text for prompt execution. Whole-document fallback MUST be disabled by default and run only when explicitly enabled. A rejected capture or target change MUST NOT trigger broader selection. Manual-selection workflows MUST preserve the user's existing selection.

#### Scenario: Automatic selection succeeds

- **WHEN** automatic selection produces valid text
- **THEN** the same captured text is passed to the prompt without a second copy operation

#### Scenario: Windows Terminal selection is preserved

- **WHEN** the active process is Windows Terminal and the user invokes a prompt with text already selected
- **THEN** the application captures the selection from the invoking window before showing the prompt menu, uses the terminal copy shortcut, and does not replace the selection

#### Scenario: Explicit process mapping takes precedence

- **WHEN** a user has configured a process-specific selection command for Windows Terminal
- **THEN** that explicit command takes precedence over the built-in preservation behavior, while generic class, title, and line-selection fallbacks do not alter the selection

#### Scenario: Input capture fails

- **WHEN** selected text cannot be acquired or validated
- **THEN** the application reports the capture failure instead of silently abandoning the prompt

#### Scenario: Automatic selection needs fallback

- **WHEN** the initial automatic capture produces no readable text and whole-document fallback is explicitly enabled
- **THEN** the existing supported fallback selection is attempted and its result is validated

#### Scenario: Rejected capture does not broaden selection

- **WHEN** a copy update is rejected because the target changed or capture evidence is insufficient
- **THEN** the application does not send a broader selection command and does not submit input to the provider

### Requirement: Keep clipboard restoration separate from input acceptance

Clipboard input acceptance and clipboard restoration MUST be independent decisions. Copying selected input MAY replace existing clipboard contents. The application MUST restore an earlier snapshot only when it can attribute the current clipboard to its own short-lived mutation, and MUST NOT overwrite newer or uncertain clipboard contents.

#### Scenario: User changes clipboard during generation

- **WHEN** the user copies other content after input acquisition and before the response appears
- **THEN** request completion and popup cleanup leave the user's newer clipboard contents intact

#### Scenario: Review is cancelled

- **WHEN** the user cancels review after input capture
- **THEN** cancellation does not restore an obsolete clipboard snapshot or overwrite newer clipboard contents

### Requirement: Isolate paste clipboard transaction

Paste output MUST use a separate clipboard transaction with a full-format snapshot taken immediately before paste. The snapshot MUST be restored only while that transaction still owns the clipboard. If the target cannot be activated or pasted, the generated result MUST remain recoverable and the failure MUST be reported.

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

### Requirement: Accept fresh clipboard text without exact provenance

Automatic input capture MUST require a fresh readable clipboard update and verify the captured target before copying and before accepting text. Clipboard owner identity MAY inform acceptance; permission to accept an unverified owner MUST be scoped to a target strategy and MUST NOT be described as proof of broker identity. Unchanged pre-existing clipboard text MUST NOT be submitted as newly captured input.

#### Scenario: Terminal strategy permits an unverified owner

- **WHEN** the Windows Terminal copy command produces fresh readable text while the captured terminal remains foreground, but its clipboard owner differs from the terminal or is unavailable
- **THEN** the application accepts the text under the Terminal strategy without claiming that the owner is a known broker

#### Scenario: Clipboard has not changed

- **WHEN** a copy command produces no fresh clipboard update
- **THEN** the application rejects the pre-existing clipboard text and reports capture failure

#### Scenario: Target changes during capture

- **WHEN** the captured target changes before fresh text is accepted
- **THEN** the application rejects the capture and does not submit the clipboard contents

#### Scenario: Target changes before the copy command

- **WHEN** the captured target is no longer foreground immediately before the copy command
- **THEN** the application does not send the copy command to the newly foreground application

### Requirement: Bound clipboard text acquisition

After a fresh clipboard update, the application MUST allow bounded attempts to read usable text within the existing capture deadline. It MUST issue the copy command once per attempt, retry the read if the clipboard visibly changes during that read, and MUST NOT add a mandatory stabilization delay or retry the copy unconditionally.

#### Scenario: Fresh clipboard text becomes readable

- **WHEN** a fresh clipboard update is observed before readable text is available, and text becomes readable before the existing deadline
- **THEN** the application accepts the readable text without sending another copy command or waiting beyond the deadline

#### Scenario: Clipboard publishes multiple updates

- **WHEN** a copy operation publishes multiple clipboard updates before readable text is available
- **THEN** the application continues within the same deadline and accepts usable text without requiring exactly one sequence change or distinct text from the prior clipboard

#### Scenario: Clipboard changes while text is being read

- **WHEN** the clipboard changes between the start and end of a text read
- **THEN** the application retries reading the current clipboard within the existing deadline instead of accepting potentially replaced text

### Requirement: Limit capture before showing the prompt menu

The prompt menu MUST NOT wait for clipboard capture unless the target's selection strategy requires capture before focus changes. Early capture MUST use the existing short clipboard deadline.

#### Scenario: Target requires early capture

- **WHEN** a target strategy requires preserving selection before the menu changes focus
- **THEN** the application captures before showing the menu using the short clipboard deadline

#### Scenario: Target does not require early capture

- **WHEN** the target strategy does not require selection capture before the menu
- **THEN** the menu appears without waiting for clipboard acquisition

### Requirement: Guard menu-triggered capture

Menu-triggered clipboard capture MUST use the existing request and capture guards. A busy invocation MUST NOT issue a copy command or alter pending capture state, and configuration reload MUST wait until active capture completes.

#### Scenario: Menu invoked while busy

- **WHEN** a prompt menu hotkey is invoked during an active request or another capture
- **THEN** the application reports the busy state without starting another capture

#### Scenario: Configuration reload during capture

- **WHEN** configuration reload is requested during menu-triggered capture
- **THEN** reload is deferred until capture ends and the capture guard is released on success or failure

#### Scenario: Menu is cancelled

- **WHEN** the user dismisses the prompt menu without choosing a prompt
- **THEN** pending input, target context, and capture timing are discarded together
