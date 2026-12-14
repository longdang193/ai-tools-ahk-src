# Spec Delta

## Purpose

Defines how prompt-specific display preferences interact with the global response setting and how the application protects source text when a required response window is unavailable.

## ADDED Requirements

### Requirement: Honor prompt-specific popup routing

A prompt explicitly configured with `response_type=popup` MUST display its response in a separate window regardless of the global popup preference. The explicit routing intent MUST remain associated with the request through asynchronous completion.

#### Scenario: Explicit popup with global display disabled
- **GIVEN** a prompt has `response_type=popup` and the global popup preference is disabled
- **WHEN** its response is ready
- **THEN** the response is displayed in a separate window

#### Scenario: Global settings change during a request
- **GIVEN** a request was started by a prompt explicitly configured for popup output
- **WHEN** the global popup preference or settings are changed before the request completes
- **THEN** the request retains its captured explicit popup routing intent

#### Scenario: German explanation default
- **WHEN** the default German Explanation prompt is selected
- **THEN** its response uses explicit popup routing even when the global popup preference is disabled

### Requirement: Prevent source modification when explicit popup fails

If a response window cannot be initialized or rendered for a prompt explicitly configured for popup output, the application MUST NOT paste the response into the source application. It MUST copy the full generated response to the clipboard and notify the user that the response is available there; if copying fails, it MUST report that failure without pasting.

#### Scenario: Explicit popup rendering fails
- **GIVEN** a prompt is explicitly configured for popup output
- **WHEN** its response window cannot be displayed
- **THEN** the source application remains unchanged, the full response is copied to the clipboard, and the user is notified

#### Scenario: Explicit popup recovery copy fails
- **GIVEN** a prompt is explicitly configured for popup output
- **WHEN** the response window and clipboard recovery both fail
- **THEN** the application reports the recovery failure and does not paste into the source application

### Requirement: Preserve global popup fallback behavior

When a response window is requested only by the global display preference and the prompt has no explicit popup requirement, a window failure MUST preserve the existing fallback behavior.

#### Scenario: Global-only popup rendering fails
- **GIVEN** the global popup preference requests a window and the prompt has no explicit popup requirement
- **WHEN** the response window cannot be displayed
- **THEN** the existing fallback behavior is used
