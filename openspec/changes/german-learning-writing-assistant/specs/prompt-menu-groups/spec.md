# Spec Delta

## Purpose

Extends the existing German submenu from three rewrite prompts to five educational language-learning and writing prompts while retaining the existing group navigation and German Explanation action.

## REMOVED Requirements

### Requirement: Provide German rewrite levels by default

The previous default provided three German rewrite prompts (Natural German, B1–B2, and B2–C1) and required only rewritten German text. This rewrite-only contract is replaced by the five-mode educational contract below.

## ADDED Requirements

### Requirement: Provide five German learning and writing options by default

The default German submenu MUST contain, in order, Natural German, Learn German B1–B2, Learn German B2–C1, Writing B1–B2, and Writing B2–C1. The submenu MUST use the existing `group_german` group with unique sequential accelerators `G` then `1`–`5`. Existing prompt identifiers for the first three modes MUST remain unchanged. German Explanation MUST remain a direct top-level `E` action and MUST NOT be duplicated in the submenu.

#### Scenario: Navigate the expanded German submenu

- **WHEN** the user opens the prompt menu, selects `G`, then selects one of `1` through `5`
- **THEN** exactly the corresponding German learning or writing prompt is selected
- **AND** Escape cancels without dispatching a prompt
- **AND** `E` continues to select German Explanation directly

#### Scenario: Preserve custom settings during migration

- **WHEN** an existing user manually adopts the expanded German submenu
- **THEN** the migration instructions identify only the German group and prompt entries to add or replace
- **AND** unrelated settings and custom prompt identities remain unchanged
