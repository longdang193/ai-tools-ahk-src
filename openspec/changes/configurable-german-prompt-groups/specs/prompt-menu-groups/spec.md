# Spec Delta

## Purpose

Organizes prompt actions into reusable, settings-driven menus while keeping the same executable prompts available to keyboard navigation and Review Before Send.

## ADDED Requirements

### Requirement: Configure prompt groups

The menu configuration MUST allow an ordered top-level menu to reference either an executable prompt or a prompt group. A group MUST have a display label and an ordered list of executable prompt references; invalid references MUST NOT dispatch a different prompt.

#### Scenario: Load a valid group
- **WHEN** a configured menu references a group whose prompt references exist
- **THEN** the group is displayed as a submenu containing those prompts in configured order

#### Scenario: Encounter an invalid group reference
- **WHEN** a group or one of its prompt references is missing or malformed
- **THEN** the invalid entry is skipped with a diagnostic and no other entry dispatches in its place

### Requirement: Navigate grouped prompts sequentially

Selecting a group accelerator MUST open its submenu without executing a prompt. Each submenu accelerator MUST select exactly one prompt, and Escape MUST cancel menu navigation without sending a request.

#### Scenario: Open and select a grouped prompt
- **WHEN** the user opens the prompt menu, presses the group accelerator, then presses one child accelerator
- **THEN** exactly the prompt assigned to that child accelerator is executed once

#### Scenario: Cancel a submenu
- **WHEN** the user presses Escape while a prompt group is open
- **THEN** no prompt is executed and the selected source text is unchanged

#### Scenario: Conflicting accelerators
- **WHEN** two entries in the same menu level declare the same keyboard accelerator
- **THEN** the conflict is reported and an ambiguous accelerator MUST NOT execute an arbitrary prompt

### Requirement: Preserve flat menu configurations

Existing configurations containing only prompt entries, comments, and separators MUST retain their order and execution behavior when prompt groups are supported.

#### Scenario: Load a flat menu
- **WHEN** a configuration contains no group references
- **THEN** all existing prompt entries and separators remain usable with their configured or automatically assigned accelerators

### Requirement: Share prompt choices with Review Before Send

Review Before Send MUST offer executable prompts from both top-level entries and groups in visible menu order, omit group headers, and retain the invoked prompt as the initial selection.

#### Scenario: Review a grouped prompt
- **WHEN** Review Before Send opens after a grouped prompt is invoked
- **THEN** the prompt list contains the group's executable prompts and the invoked prompt's template is initially selected

### Requirement: Provide German rewrite levels by default

The default settings MUST provide natural German, B1–B2 German, and B2–C1 German as distinct rewrite prompts in one German submenu; each MUST preserve the input's meaning and factual details and return only rewritten German text. German Explanation MUST remain a direct top-level prompt on the `E` accelerator with explicit popup routing.

#### Scenario: Choose a German rewrite level
- **WHEN** the user selects one of the three German rewrite prompts
- **THEN** the result follows that level's defined language target: idiomatic natural German, accessible B1–B2 German, or precise and nuanced B2–C1 German

#### Scenario: Open German Explanation with its shortcut
- **WHEN** the default prompt menu is loaded
- **THEN** `E` selects German Explanation as a direct top-level prompt and its output is explicitly configured for popup display

### Requirement: Preserve existing personal settings

Installing or adopting the default German prompt configuration MUST NOT overwrite an existing personal `settings.ini`; migration of existing settings MUST remain user-controlled.

#### Scenario: Existing installation adopts German prompts
- **WHEN** an existing installation is updated to use the German prompt feature
- **THEN** its current settings remain intact until the user manually adds or changes the documented prompt and menu entries
