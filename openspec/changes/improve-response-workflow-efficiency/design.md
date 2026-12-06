# Design: response interaction and runtime efficiency

## Context and evidence

The source currently shows the response GUI with `NoActivate`, saves clipboard text globally in `SelectText()`, captures text again in `PromptHandler()`, waits a fixed 500 ms before response cleanup, and calls `HandleResponse()` within the transport retry `try` block. `CallAPI()` configures asynchronous `ServerXMLHTTP` but blocks in `WaitForResponse()`, and uses four retry delays of 2, 4, 8 and 16 seconds. `GetBodyParams()` already supports prompt-level model and token overrides. `GetSetting()` caches resolved fallback values, and popup rendering reads the stylesheet on each invocation.

These are source observations, not proof of user-visible ActiveX behavior or measured performance. No Windows runtime benchmarks were performed for the review. The proposed model budgets, retry policy values, and timeout values are starting points only and must not become defaults without compatibility evidence.

## Decisions

### Response window owns response interaction

Activate and focus the response viewer when displaying a popup. First rely on native MSHTML selection and accelerators. Add Ctrl+C/Ctrl+A handlers only if Windows validation shows native behavior is insufficient. Any fallback handlers must be scoped to the specific response viewer, copy selected plain text only, and be released when its GUI closes. Preserve read-only rendering, Markdown, Unicode, links, scrolling, resize, and Close behavior.

### Clipboard ownership ends before user interaction

Capture input once and carry validated text forward. Save a full clipboard snapshot only for a short operation that owns clipboard mutation. Restore only while that operation still owns the clipboard, and finish input restoration before review or network work. Paste mode uses a separate snapshot taken at paste time. Popup display and response cleanup must never restore an old clipboard over user copies. Keep compatibility delays only where Windows validation shows they are required.

### One request has one terminal owner

Separate transport success/failure from JSON parsing and rendering so local errors cannot replay a successful generation. Classify retryable transport and HTTP failures, respect provider retry guidance when bounded by one total deadline, and do not blindly replay a request whose provider acceptance is uncertain. Add asynchronous completion only with a request context that owns its target, captured settings, output mode, cancellation state, and resources. Completion, timeout, and cancellation finalize exactly once; stale completions are ignored. Keep one in-flight request.

### Measure before optimizing

Record stage durations and retry/error/cancellation counts in memory, then emit one compact record only when diagnostics are enabled. Never record prompts, selected text, credentials, or raw request/response bodies. Keep review wait separate from processing time. Use representative short and long inputs and error paths before changing budgets, renderer lifetime, or transport details.

Prefer existing mechanisms: compact serialization only after confirming serializer defaults; let HTTP calculate encoded content length; remove unneeded request headers only after provider checks; retain provider-specific authentication; fix fallback caching without a new configuration framework; cache CSS against `A_ScriptDir` and invalidate on explicit settings/style reload if that reload path exists. Reuse an ActiveX instance only if profiling justifies retained resources and independent response windows remain correct.

### Phase optional work by evidence

Streaming is optional and popup-only initially. Preserve complete-response behavior for replace/paste workflows. Do not migrate rendering engines, add worker pools/queues, add persistent response caches, or introduce a database-backed settings system.

## State and failure boundaries

Input acquisition, review, request, response parsing, rendering, paste, and cleanup have distinct ownership boundaries. Validation failure, review cancellation, transport failure, malformed response, rendering failure, timeout, and explicit cancellation must each release resources and clear busy/cursor/tooltip state exactly once. Rendering fallback must use the already received response and must not issue another API request. If paste target activation fails, retain recoverable generated output and report the failure clearly.

## Validation strategy

Use Windows AutoHotkey v2 validation for COM, clipboard formats/ownership, focus, selection, keyboard scope, resize/close, cancellation, and supported providers. Exercise successful and failure paths, overlapping invocation, slow/long requests, and Unicode. Assert one generation request per successful response and no clipboard overwrite after user copy. Compare baseline and changed P50/P95 under equivalent provider/settings and report measured results only. Static review alone cannot satisfy these runtime claims.

## Open design details for implementation

- Select the supported AutoHotkey/Windows mechanism for clipboard ownership detection and asynchronous completion; prove it with boundary checks before relying on it.
- Confirm whether native MSHTML Ctrl+C/Ctrl+A works in the supported Windows versions before adding scoped handlers.
- Confirm the provider's idempotency/retry semantics and `Retry-After` behavior, including the configured 9Router route.
- Agree on settings names and units for any new retry/deadline controls before exposing them.
- Choose prompt-specific output budgets only after reviewing actual prompt requirements and truncation behavior; preserve long-input work.
