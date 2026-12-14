# API request lifecycle

## ADDED Requirements

### Requirement: Isolate transport from response processing

The application MUST NOT repeat a successful API generation because local JSON parsing, content extraction, or rendering failed. Rendering fallback MUST use the received response. HTTP and transport failures MUST be classified before retrying.

#### Scenario: Local parsing fails after successful response

- **WHEN** the server returns a successful response that cannot be parsed
- **THEN** the application reports the local response error without sending another generation request

#### Scenario: Rendering fails after successful response

- **WHEN** a successful response cannot be rendered in the popup
- **THEN** a local fallback presents or preserves the received content without another API request

### Requirement: Bound retries and request duration

Retries MUST be limited to explicitly classified retryable failures and one end-to-end deadline MUST bound request attempts and backoff. Authentication and other non-retryable client errors MUST fail without retry. A timeout after possible provider acceptance MUST NOT be blindly replayed unless the provider supports safe idempotency. Provider retry guidance MUST be honored only within the configured deadline.

#### Scenario: Non-retryable HTTP response

- **WHEN** the provider returns an authentication or other non-retryable client error
- **THEN** the error is surfaced without another request attempt

#### Scenario: Retry budget expires

- **WHEN** attempts and backoff reach the request deadline
- **THEN** the request stops, reports the terminal outcome, and releases request resources

#### Scenario: Provider acceptance is uncertain

- **WHEN** transport times out after the provider may have accepted the generation
- **THEN** the application reports an uncertain outcome and does not replay without safe idempotency support

### Requirement: Own asynchronous request completion

The application MUST permit at most one in-flight request initially. Each request MUST capture the target, resolved settings, input, output mode, timestamps, and cancellation state needed to complete independently of later configuration changes. Completion, timeout, and cancellation MUST finalize exactly once; late completion for a terminal request MUST have no user-visible side effect.

#### Scenario: User cancels active request

- **WHEN** the user cancels an active request
- **THEN** active work is aborted where supported, no retry occurs, and late completion is ignored

#### Scenario: Overlapping invocation

- **WHEN** a second invocation occurs while a request is active
- **THEN** it does not clear or corrupt the active request's busy state, clipboard ownership, target, or resources

#### Scenario: Terminal cleanup

- **WHEN** a request completes, times out, is cancelled, or fails
- **THEN** timers, COM references, tooltip, cursor, and busy state are released exactly once

### Requirement: Surface truncation

When a provider indicates that generated output was truncated, the application MUST make that condition visible and MUST NOT silently treat incomplete text as a complete replacement.

#### Scenario: Provider reports truncated output

- **WHEN** provider metadata indicates output truncation
- **THEN** the user is informed before incomplete content is pasted or replaces selected text

### Requirement: Freeze request settings

Each request MUST capture settings that affect its prompt, formatting, provider request, and output route. A settings reload MUST affect subsequent requests only.

#### Scenario: Settings reload during a request

- **WHEN** settings are reloaded after a request has started
- **THEN** that request completes using its captured settings and later requests use the reloaded settings

#### Scenario: Invoked prompt is absent from popup configuration

- **WHEN** a valid direct-hotkey prompt opens Review Before Send but is not present in the popup menu
- **THEN** the review flow retains that prompt and does not fall back to the first menu item

### Requirement: Separate source text from API context

The request MUST distinguish original source text, edited review input, and API-only extra context. API-only context MUST NOT enter document output incidentally through append-style formatting.

#### Scenario: Review changes the submitted input

- **WHEN** the user edits review text or adds context before sending
- **THEN** output formatting uses the explicitly defined source-text value and excludes API-only context
