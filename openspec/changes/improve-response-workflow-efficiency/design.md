# Design: response interaction and runtime efficiency

## Context and evidence

The source currently shows the response GUI with `NoActivate`, saves clipboard text globally in `SelectText()`, captures text again in `PromptHandler()`, waits a fixed 500 ms before response cleanup, and calls `HandleResponse()` within the transport retry `try` block. `CallAPI()` configures asynchronous `ServerXMLHTTP` but blocks in `WaitForResponse()`, and uses four retry delays of 2, 4, 8 and 16 seconds. `GetBodyParams()` already supports prompt-level model and token overrides. `GetSetting()` caches resolved fallback values, and popup rendering reads the stylesheet on each invocation.

These are source observations, not proof of user-visible ActiveX behavior or measured performance. No Windows runtime benchmarks were performed for the review. The proposed model budgets, retry policy values, and timeout values are starting points only and must not become defaults without compatibility evidence.

## Decisions

### Response window owns response interaction

Activate and focus the response viewer when displaying a popup. First rely on native MSHTML selection and accelerators. Add Ctrl+C/Ctrl+A handlers only if Windows validation shows native behavior is insufficient. Any fallback handlers must be scoped to the specific response viewer, copy selected plain text only, and be released when its GUI closes. Preserve read-only rendering, Markdown, Unicode, links, scrolling, resize, and Close behavior.

### Clipboard capture and paste restoration have separate lifetimes

Capture input once and carry validated text forward. The copy command may replace the user's prior clipboard; input capture does not promise to restore that prior content. Paste mode uses a separate full-format snapshot taken immediately before the paste and restores it only while that transaction still owns the clipboard. Popup display and response cleanup must never restore an old clipboard over user copies. Keep compatibility delays only where Windows validation shows they are required.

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

## Refactoring and optimization review follow-up

The static review of revision `e7e8a3292f7bee0394ffcc40efea04b41c617e74` identifies additional requirements and hypotheses. These are specification inputs, not verified runtime defects or measured gains. Preserve the existing INI format, native menus, one-request-at-a-time behavior, asynchronous HTTP transport, provider/model selection, and inference settings.

### Configuration and reload ownership

Load, normalize, and validate settings through one configuration boundary and publish a coherent snapshot for menus, prompts, selection mappings, and provider settings. Missing-key fallback behavior must remain caller-correct. A request captures all behavior-affecting values at creation; reloads apply to later requests only. Prefer a validated restart-based reload while idle if it can safely preserve or defer around active capture, review, requests, and open response windows. Do not discard unfinished review content or silently replace user settings. Keep the existing per-prompt `confirm_before_send` capability; a false global default is a user preference recommendation, not an approved migration or default change.

### Safe output target and source text

Capture a lightweight editing-target context (window, process, focused control where available, and selection identity only where reliably obtainable) and validate it immediately before paste. A changed target must never receive automatic paste. For unverifiable targets, define an explicit configurable policy with recoverable response-window or clipboard paths; HWND/process equality alone is insufficient proof of selection identity. Keep original input, edited/review input, and API-only extra context distinct. Define which source text append-style output uses before implementation.

### Input latency, clipboard, and wait indicator

Measure selection/capture and paste stages before changing fixed waits. Keep clipboard restoration conservative and separate from capture acceptance: a user copy may replace current clipboard contents, and an older snapshot must never overwrite newer or uncertain contents. Treat sequence changes and owner identity as evidence, not proof of exact provenance. Cache normalized selection mappings and avoid unnecessary metadata queries only where compatibility is preserved. Make global cursor replacement opt-in, retain explicitly configured cursor behavior, and restore only resources the application acquired.

### Provider and transport boundaries

Refactor incrementally around configuration, request lifecycle, transport, provider wire formats, selection, and UI ownership; create modules only when they reduce coupling. Validate current provider correctness findings against supported contracts: configured model must agree between Gemini endpoint and body, applicable Gemini final text parts must be combined without internal/reasoning content, supported OpenAI-compatible parameters must be serialized or unused options removed, authentication headers must match provider/proxy requirements, and numeric settings must be validated consistently. Do not change model selection or inference tuning. Preserve bounded retries, one deadline, `Retry-After`, and no blind replay after ambiguous acceptance; harden malformed retry guidance and timeout bounds without adopting unverified values.

### Viewer resources and delivery automation

Track each response-viewer resource as it is acquired so partial initialization failures and close paths release exactly what was registered. Audit rendered AI text and external resource loading as a security review item, not as a confirmed vulnerability. Measure cold/warm initialization and repeated-operation resource use before considering viewer reuse; keep multiple independent response windows by default. Add deterministic Windows CI checks using fixtures and a local mock endpoint, with interactive GUI checks outside flaky hosted gates. Package only an explicit distribution allowlist and verify archive contents; exclude private settings, credentials, development metadata, and tests.

### Performance evidence

Attach timing/outcome data to the request context from action invocation, including capture and early terminal paths. Keep user review duration separate from machine processing. Emit bounded metadata-only diagnostics, with no prompt, selected text, generated content, credential, or raw body by default. Compare pinned baseline and changed revisions under equivalent settings using sample counts, median, and P95; use local mock transport to isolate application overhead and real editor workflows for end-to-end safety. Do not claim percentage improvements before measurement.

### Unresolved design choices

- Define the policy for a target whose exact selection identity cannot be verified, including default and user-configurable recovery behavior.
- Define append-style output semantics when Review Before Send changes input or adds API-only context.
- Choose restart-based versus transactional reload after accounting for open response windows and unsaved review state.
- Validate supported provider/proxy header and Gemini response-part contracts before changing wire behavior.
- Establish baseline scenarios, sampling counts, and practical acceptance thresholds before claiming local performance improvement.

### Clipboard capture reliability and minimality

The Windows Terminal clipboard reviews cover revision `26a1299` and follow-up revision `14b94a2`. The latter fixes the reported Terminal shortcut/menu-selection path but has not been verified in a live Terminal session. Source inspection confirms the generic `Ctrl+A` fallback can still amplify rejected capture, the regular menu path lacks the existing busy/capture guard, the eager menu capture can wait for the full two-second deadline, target focus is checked after rather than before `Send`, and early-capture timing is overwritten in `PromptHandler()`. Intermediate clipboard publication remains an unverified runtime hypothesis.

Decisions:

- Keep `GetSelectionStrategy()` as the one strategy abstraction, with an explicit `captureBeforeMenu` decision. Early capture is enabled only for targets that require it (currently Windows Terminal); use `CLIPBOARD_WAIT_SHORT` for that pre-menu capture so other menu invocations do not wait on clipboard I/O.
- Protect menu capture with the existing `_running` and `_captureActive` guards. Set and release `_captureActive` around capture using `try/finally`, so configuration reload defers and capture failures cannot strand the guard.
- Capture the target before the copy command, verify it is still foreground immediately before `Send`, and recheck before accepting text. Pass target identity directly into the capture call rather than reading a mutable global to choose the target.
- Name the Terminal owner exception as unverified-owner acceptance. A fresh copy plus unchanged target can permit an unknown owner for the Terminal strategy; this does not prove a broker, authorize clipboard restoration, or justify a process allowlist. Keep other strategies' existing owner policy until another compatibility failure is demonstrated.
- If a fresh update is temporarily unreadable, continue reads only within the same deadline. Bracket each text read with sequence observations and retry that read if the clipboard changes during it. Tolerate multiple normal publications and repeated identical text; do not require one exact sequence increment, resend the copy command, or add a stabilization sleep.
- Keep the capture context small and consume or discard it as one unit: text, target, elapsed time/start, and a concise failure reason. Preserve actual acquisition timing when passing pre-captured text into `PromptHandler()`; do not build a general capture state machine.
- Disable generic whole-document fallback by default. Allow it only through the explicit `allow_select_all_fallback` setting, and never after target change or rejected/ambiguous capture. Preserve an explicit process-specific selection mapping as the user's override; generic class, title, and line fallbacks must not defeat Terminal's preserve-selection behavior.
- Do not add a separate confirmation dialog, multiple capture policies, or eager capture for every application. Existing Review Before Send remains the user review path when enabled.
- A copy operation may replace the user's prior clipboard. Do not claim unconditional clipboard preservation; only restore a snapshot for an owned mutation while ownership is still attributable.
- Keep deterministic tests for strategy, simulated publication, guards, state cleanup, fallback, and metrics separate from a manual Windows Terminal end-to-end check. A GUI edit-control test is not evidence that the actual terminal shortcut or clipboard owner works.

Risks and trade-offs:

- Accepting fresh readable text without exact clipboard provenance can accept an interleaved clipboard update. Restrict acceptance to a recent explicit copy, a fresh update, and an unchanged target; document that Windows does not prove exact selection provenance.
- Disabling whole-document fallback by default may require users who depend on it to enable the setting. Keep the setting explicit and verify its default in `settings.ini.default`.
- Early capture can still delay the Windows Terminal menu up to the short deadline when copying fails. Measure menu-open time separately and avoid adding any post-copy stabilization wait.
- Additional polling could add latency. Reuse the existing capture deadline and complete immediately when usable text is available.
