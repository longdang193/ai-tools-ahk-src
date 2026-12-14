# Response viewer

## ADDED Requirements

### Requirement: Focused selectable response

The response popup MUST be read-only and allow mouse selection, double-click word selection, Ctrl+C for selected text, and Ctrl+A for all rendered response text. Displaying a popup MUST give its viewer keyboard focus. Shortcuts MUST be scoped to the active response viewer and MUST NOT affect other applications or response windows.

#### Scenario: Copy selected response text

- **WHEN** the user selects response text and presses Ctrl+C while that response viewer is active
- **THEN** the selected text is copied, preserving Unicode and meaningful line breaks
- **AND** no other response window or application receives the shortcut action

#### Scenario: Copy with no selection

- **WHEN** the user presses Ctrl+C in the response viewer with no selected text
- **THEN** the user's clipboard remains unchanged

#### Scenario: Select all

- **WHEN** the user presses Ctrl+A while the response viewer is active
- **THEN** the entire rendered response is selected without making it editable

#### Scenario: Close response viewer

- **WHEN** a response viewer closes
- **THEN** any viewer-scoped keyboard bindings and owned resources are released

### Requirement: Preserve response presentation

Selectable response behavior MUST preserve Markdown appearance, Unicode, meaningful line breaks, links, scrolling, resizing, and the existing Close behavior. A rendering failure MUST provide access to the already received response without repeating the API request.

#### Scenario: Render response content

- **WHEN** a response containing headings, paragraphs, lists, code, links, or non-ASCII text is displayed
- **THEN** its existing presentation and navigation remain usable and its content can be selected as text

### Requirement: Release viewer resources on every path

The response viewer MUST track each acquired GUI, browser, event, and hotkey resource individually. Normal close and partial initialization failure MUST release every acquired resource exactly once. Reuse or pooling MUST NOT be introduced unless repeated-operation measurements justify retained resources; multiple independently open responses MUST remain supported by default.

#### Scenario: Viewer initialization fails partway through

- **WHEN** creation fails after one or more viewer resources have been acquired
- **THEN** all acquired resources are released and no viewer hotkey remains registered

#### Scenario: Repeated viewers are opened and closed

- **WHEN** response viewers are opened and closed repeatedly
- **THEN** their callbacks, hotkeys, browser objects, and handles do not accumulate after close

### Requirement: Treat generated response HTML as untrusted

Before changing the renderer, the application MUST verify how generated Markdown is converted to HTML, whether active content can execute, and whether external resources can load. Renderer changes MUST preserve safe display behavior and MUST NOT claim a confirmed vulnerability without evidence.

#### Scenario: Response contains active or external content

- **WHEN** generated content includes markup that could execute or request external resources
- **THEN** the renderer's behavior is covered by a documented security check and content does not gain capabilities beyond the accepted display policy
