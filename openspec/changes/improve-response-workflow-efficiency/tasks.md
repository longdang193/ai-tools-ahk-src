# Tasks

## Phase 1 — Correctness and immediate efficiency

- [ ] 1.1 Record baseline stage timings and request counts for representative short German explanation, rewrite, long code, and error scenarios.
- [ ] 1.2 Validate popup focus, mouse selection, Ctrl+C, and Ctrl+A on supported Windows versions; implement only the smallest scoped fallback needed.
- [x] 1.3 Define clipboard ownership boundaries and implement one-pass input acquisition, early input restoration, and an independent paste-time clipboard transaction.
- [x] 1.4 Remove the popup's deferred clipboard restore and fixed 500 ms cleanup delay; centralize terminal cleanup for validation, cancellation, network, and rendering failures.
- [x] 1.5 Separate transport retry from parsing/rendering, define bounded retryable failures and an overall deadline, and prevent replay after successful transport or uncertain provider acceptance.
- [x] 1.6 Preserve existing per-prompt output settings and surface provider-reported truncation before incomplete text is used.

## Phase 2 — Responsiveness and measured refinements

- [x] 2.1 Implement one-in-flight asynchronous completion and cancellation with a request context and exactly-once terminal cleanup.
- [x] 2.2 Cache response CSS using an absolute script-rooted path and move response-window construction into the UI ownership layer if this reduces coupling.
- [ ] 2.3 Correct fallback cache semantics and optimize serialization/headers only after serializer and provider compatibility checks.
- [ ] 2.4 Profile cold/warm ActiveX setup; reuse a viewer only if measured savings justify resource retention and window independence is preserved.
- [ ] 2.5 Compare changed P50/P95, request counts, and failure behavior with the baseline; document results without claiming unmeasured gains.

## Phase 3 — Optional measurement-driven work

- [ ] 3.1 Verify configured-provider streaming support and transport suitability.
- [ ] 3.2 If justified, add optional popup streaming with cancellation, bounded/batched UI updates, and preserved selection; keep paste/replace complete-response behavior.
- [ ] 3.3 Reconsider alternative rendering engines only if measured compatibility or performance requirements remain unmet.

## Acceptance

- [ ] A response remains read-only and supports mouse selection, selected-text copy, select-all, Unicode, Markdown, scrolling, resizing, links, and Close; shortcuts do not affect unrelated windows.
- [ ] Clipboard formats survive input capture; user clipboard changes during review/generation are not overwritten; popup interaction never mutates clipboard; paste behavior remains recoverable on target activation failure.
- [ ] Each successful generation produces one request; local parsing/rendering failures do not retry transport; retries and total duration are bounded; cancellation cannot trigger retries or stale completion effects.
- [ ] Busy state, cursor, tooltip, timers, GUI-scoped bindings, and COM resources are released on every terminal path exactly once.
- [ ] OpenAI-compatible, Azure, Gemini, and configured 9Router behavior is checked where applicable; long input/output is not silently truncated.
- [ ] Telemetry contains no sensitive text or credentials; any performance claim is supported by equivalent baseline and changed measurements.

## Verification record

- AutoHotkey v2 `tests/runtime-checks.ahk`: passed missing-setting fallback, JSON parsing, retry classification and `Retry-After`, numeric bounds, compact serialization, clipboard ownership, and busy-state checks.
- `tests/request-lifecycle-check.ahk` against a loopback HTTP responder: passed 429 then 200 with one retry and two requests; passed cancellation with an aborted connection and one terminal cancellation record. The retry scenario also changed global target/output settings while pending and confirmed the request retained its captured values.
- `openspec validate improve-response-workflow-efficiency --strict`: passed.
- Native response mouse selection, double-click, Ctrl+C/Ctrl+A, no-selection clipboard behavior, resize/links/Unicode, configured-provider compatibility, and equivalent baseline/P50/P95 measurements remain unverified. Keep the corresponding acceptance items open and make no measured performance claim.
