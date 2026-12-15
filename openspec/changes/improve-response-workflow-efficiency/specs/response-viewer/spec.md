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

### Requirement: Release active viewer bindings

The response viewer MUST track each acquired GUI, browser, event, and hotkey resource individually. Normal close and partial initialization failure MUST release active hotkey bindings, callbacks, and viewer registry entries exactly once.

#### Scenario: Viewer initialization fails partway through

- **WHEN** creation fails after one or more viewer resources have been acquired
- **THEN** active callbacks and hotkeys are released and the partial host is either safely pooled for reuse or destroyed

### Requirement: Bound measured ActiveX reuse

A closed ActiveX host MAY remain hidden for reuse only when repeated-operation measurements show that destroying it leaks operating-system resources. Pooled content MUST be cleared, the pool MUST remain bounded by peak simultaneous viewers, application shutdown MUST destroy pooled hosts, and multiple independently open responses MUST remain supported.

#### Scenario: Repeated viewers are opened and closed

- **WHEN** response viewers are opened and closed repeatedly
- **THEN** their callbacks and hotkeys do not remain active and operating-system resource counts do not grow per cycle; any retained pool remains bounded by peak simultaneous viewer count

#### Scenario: A pooled viewer is reused

- **WHEN** a new response is shown in a previously closed viewer
- **THEN** the new response is rendered, the prior response is cleared, and other open response windows remain unchanged

### Requirement: Render generated Markdown safely

The renderer MUST treat response content as untrusted, display raw HTML as text, escape generated attribute values, and limit Markdown links to HTTP(S), mailto, fragment, or relative destinations. Unsupported links MUST display as labels.

#### Scenario: Response contains raw HTML or active URL schemes

- **WHEN** generated content includes raw HTML, attribute-like Markdown URLs, or non-allowlisted schemes
- **THEN** raw tags display as text and unsafe destinations do not become HTML attributes or resource requests
- **AND** safe Markdown links remain usable

#### Scenario: Response contains an HTTPS Markdown image

- **WHEN** generated content includes an HTTPS image destination
- **THEN** the image is rendered with escaped attributes and only validated numeric dimensions
- **AND** no other external resource type is loaded by the Markdown renderer

### Requirement: Limit Markdown image resources

The renderer MUST load only HTTPS Markdown images and MUST accept only numeric width and height attributes.

#### Scenario: Response contains an unsupported image destination

- **WHEN** a Markdown image uses a non-HTTPS destination or invalid dimensions
- **THEN** it displays as alt text or without the invalid dimensions
