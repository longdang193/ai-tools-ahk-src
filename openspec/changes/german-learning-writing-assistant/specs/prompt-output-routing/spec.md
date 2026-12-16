# Spec Delta

## Purpose

Applies the existing explicit-popup routing contract to all five German learning and writing prompts.

## ADDED Requirements

### Requirement: Show German learning and writing responses in the viewer

Each German submenu prompt MUST explicitly request popup output regardless of the global popup preference. Response formatting MUST NOT prepend the original selection. The prompt MUST NOT automatically paste, replace, or append text in the source application; the user may copy the response and paste it manually.

#### Scenario: Use a German prompt with the global popup preference disabled

- **GIVEN** one of the five German submenu prompts is selected and global popup display is disabled
- **WHEN** a response is generated
- **THEN** the response is displayed in a separate window
- **AND** the source selection is not modified
- **AND** the response does not contain an application-prepended duplicate of the original selection

#### Scenario: Use a German prompt with the global popup preference enabled

- **GIVEN** one of the five German submenu prompts is selected and global popup display is enabled
- **WHEN** a response is generated
- **THEN** the same explicit popup behavior is used
- **AND** the source selection is not modified

#### Scenario: The explicit response window fails

- **GIVEN** a German learning or writing prompt requires popup output
- **WHEN** its response window cannot be displayed
- **THEN** the existing clipboard recovery and notification behavior is used
- **AND** the response is never automatically pasted into the source application

### Requirement: Preserve explicit-popup recovery for German prompts

If the response viewer cannot be displayed for a German learning or writing prompt, the existing explicit-popup clipboard recovery and notification behavior MUST be used, without automatic paste into the source application.

#### Scenario: Recover a response when the viewer is unavailable

- **GIVEN** a German learning or writing prompt requires popup output
- **WHEN** the response viewer cannot be displayed
- **THEN** the response is made available through the existing clipboard recovery behavior
- **AND** the source application is not automatically modified
