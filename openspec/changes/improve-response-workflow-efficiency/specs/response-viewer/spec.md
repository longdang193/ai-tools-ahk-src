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
