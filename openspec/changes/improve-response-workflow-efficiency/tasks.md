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
- [x] 2.3 Resolve parsed settings only from their candidate snapshot; keep serialization and provider headers unchanged unless compatibility and performance evidence justify optimization under task 6.4.
- [x] 2.4 Profile cold/warm ActiveX setup; reuse a viewer only if measured savings justify resource retention and window independence is preserved.
- [x] 2.5 Compare changed P50/P95, request counts, and failure behavior with the baseline; document results without claiming unmeasured gains. This comparison covers measured viewer create/close and local render-failure request counts; it makes no provider-latency claim.
- [x] 2.6 Start the response wait indicator at API dispatch; preserve separate end-to-end request metrics.

## Phase 3 — Optional measurement-driven work

- [ ] 3.1 Verify configured-provider streaming support and transport suitability.
- [x] 3.2 If justified, add optional popup streaming with cancellation, bounded/batched UI updates, and preserved selection; keep paste/replace complete-response behavior. No first-token/user-facing latency evidence justifies the added partial-response lifecycle.
- [x] 3.3 Reconsider alternative rendering engines only if measured compatibility or performance requirements remain unmet. Existing viewer requirements pass on the available Windows 10 environment and measured reuse resolves the resource issue.

## Refactoring review follow-up

These requirements come from the static review of `e7e8a3292f7bee0394ffcc40efea04b41c617e74`. They are not implementation-complete claims. Resolve the open output-target and reload-policy decisions in `design.md` before implementing dependent behavior.

### Phase 1 — Safety and consistency

- [x] 4.1 Define configurable behavior for demonstrably changed and unverifiable output targets; validate target context immediately before paste and preserve a recovery route.
- [x] 4.2 Keep original source, edited review input, and API-only context separate; preserve the invoked prompt through review and define append-mode source semantics.
- [x] 4.3 Capture all behavior-affecting settings in the request context, including response prefix/suffix, so reloads affect subsequent requests only.
- [x] 4.4 Consolidate configuration loading/normalization and make manual and automatic reload consistent, validated, and safe around active capture, review, requests, and open response windows.
- [x] 4.5 Make wait-cursor replacement opt-in, preserve explicit user preferences, and clean up only acquired cursor resources on orderly shutdown.
- [x] 4.6 Correct menu validation so malformed entries do not hide unrelated valid entries, accelerator collisions resolve deterministically or remain mouse-selectable, diagnostics are actionable, and review never silently changes prompt identity.
- [x] 4.7 Make clipboard ownership detection conservative; treat sequence-number changes as interference evidence, not proof of ownership.
- [x] 4.8 Capture the selected text before showing the menu, accept Windows Terminal brokered or ownerless copy updates while it remains foreground, and report capture failures visibly.
- [x] 4.9 Add existing busy/capture guards around menu-triggered capture and verify overlap causes no copy while reload defers and the guard releases on every outcome.
- [x] 4.10 Pass target context into the copy operation, verify target foreground before sending and before acceptance, and test that a target change prevents unintended copy or dispatch.
- [x] 4.11 Keep pending input, target, acquisition timing, and failure reason in one small capture context; verify menu cancellation clears it and `PromptHandler()` records the actual capture duration.
- [x] 4.12 Read clipboard text after fresh updates within the existing deadline, tolerate multiple publications without requiring distinct text, and verify the copy command is sent once.
- [x] 4.13 Rename the Terminal owner exception to describe unverified ownership, verify it does not claim broker identity, and retain other application owner policy pending a demonstrated compatibility case.
- [x] 4.14 Add `allow_select_all_fallback` defaulting to false; verify whole-document fallback only runs when opted in after eligible empty capture, never after target change or rejected capture.
- [x] 4.15 Capture before the menu only for strategies that require it, use the existing short deadline, and verify other menus do not wait on clipboard capture; record menu-open latency separately.
- [x] 4.16 Verify explicit process selection mappings override built-in strategy defaults while generic class, title, and line fallbacks preserve a Terminal selection.
- [x] 4.17 Perform and record a manual Windows Terminal menu-to-prompt integration check for selected text, `G`/`E` prompt shortcuts, one dispatch, and no whole-document fallback.
- [x] 4.18 Verify clipboard copy/restoration boundaries and document that input capture may replace prior clipboard contents while stale snapshots never overwrite newer contents.

### Phase 2 — Provider, viewer, and automation

- [x] 5.1 Validate provider request/response contracts: supported parameter serialization, consistent Gemini model resolution, final-answer part extraction, provider/proxy authentication, and consistent numeric validation; preserve configured models and inference values.
- [x] 5.2 Track response-viewer resources individually and verify cleanup after partial initialization and repeated open/close operations.
- [x] 5.3 Audit generated Markdown/HTML handling and external resource loading; record evidence without presuming an existing vulnerability.
- [x] 5.4 Add deterministic Windows CI syntax and regression checks using fixtures/local mock transport; keep desktop-dependent GUI checks outside flaky hosted gates.
- [x] 5.5 Replace broad release archive globs with an explicit allowlist and verify package contents exclude private settings, credentials, tests, and development metadata.
- [x] 5.6 Align first-run provider choices, template defaults, and README instructions; publish setup only after its provider mode and credential are verified, leaving failed setup retryable without replacing an existing settings file.

### Phase 3 — Measured optimization

- [ ] 6.1 Establish action-boundary baseline measurements for selection/capture, request stages, outcomes, local latency, idle CPU, and repeated viewer memory/handle counts; report sample counts, median, and P95.
- [x] 6.2 Reuse normalized selection mappings and avoid unnecessary window metadata queries where regression checks confirm existing priority and case behavior.
- [x] 6.3 Change fixed waits, clipboard timeout/consumption windows, or polling intervals only after representative editor/provider measurements show a safe improvement. Existing clipboard timing was left intact; the viewer uses a bounded readiness check on cold initialization and measured body replacement on reuse.
- [x] 6.4 Optimize serialization, headers, configuration parsing, or viewer reuse only after compatibility/performance evidence; preserve independent response windows by default. Viewer reuse is supported by cold/warm timing and resource measurements; other wire-shape changes were not made.
- [x] 6.5 Reassess streaming or renderer replacement only if measured user needs and compatibility evidence justify the added complexity. No remaining measured need supports either change.

## Acceptance

- [x] A response remains read-only and supports mouse selection, selected-text copy, select-all, Unicode, Markdown, scrolling, resizing, links, and Close; shortcuts do not affect unrelated windows.
- [x] Input capture requires fresh readable text; user clipboard changes are never overwritten by stale restoration; popup display/cleanup does not mutate clipboard; paste behavior remains recoverable on target activation failure. Input copy may replace prior clipboard contents.
- [x] Each successful generation produces one request; local parsing/rendering failures do not retry transport; retries and total duration are bounded; cancellation cannot trigger retries or stale completion effects.
- [x] Busy state, cursor, tooltip, timers, GUI-scoped bindings, and COM resources are released on every terminal path exactly once.
- [x] Menu capture does not overlap an active request, does not block unrelated menus on clipboard timeouts, and releases pending capture context on cancellation.
- [x] Manual Windows Terminal selection reaches the chosen prompt once; deterministic GUI-control tests are not treated as proof of terminal integration.
- [x] OpenAI-compatible, Azure, Gemini, and configured 9Router request contracts are checked where applicable; 12,000-character input and output pass local fixtures without client truncation. Live provider/network behavior remains untested.
- [x] Telemetry contains no sensitive text or credentials; any performance claim is supported by equivalent baseline and changed measurements.
- [x] Automatic paste never targets a demonstrably changed document/selection; unverifiable targets follow a documented user-configurable policy and retain response recovery.
- [x] Request output uses captured settings; review-only context is not inserted into source text, and review retains the invoked prompt identity.
- [x] Reload uses validated, consistent configuration and does not interrupt or discard active capture, review, requests, or open response content.
- [x] Default wait indication does not replace system cursors, and acquired viewer/cursor resources are released on all ordinary terminal paths.
- [x] Provider correctness checks preserve configured models and inference settings and cover supported endpoint/proxy contracts.
- [x] Selection mapping priority and process/title/class case behavior remain compatible while metadata queries are skipped when not needed.
- [x] First-run provider choices and the documented manual template path remain accurate, and an injected setup write failure can be retried without replacing a pre-existing settings file.
- [x] Windows CI is deterministic and credential-free; release archives match the explicit distribution manifest.

## Verification record

- AutoHotkey v2 `tests/runtime-checks.ahk`: passed missing-setting fallback, JSON parsing, retry classification and `Retry-After`, numeric bounds, compact serialization, clipboard ownership, and busy-state checks.
- `tests/request-lifecycle-check.ahk` against a loopback HTTP responder: passed 429 then 200 with one retry and two requests; passed cancellation with an aborted connection and one terminal cancellation record. The retry scenario also changed global target/output settings while pending and confirmed the request retained its captured values.
- `openspec validate improve-response-workflow-efficiency --strict`: passed.
- .github/scripts/Invoke-CiChecks.ps1 under PowerShell 7: 16 checks passed (10 AHK syntax validations and 6 deterministic regression scenarios, including local mock HTTP retry/cancellation).
- .github/scripts/New-ReleaseArchive.ps1 with private-file exclusion under PowerShell 7: the script distribution compiled and validated; the archive matched its 18-file allowlist and excluded private/test/development files.
- The prompt-output-routing fixture now enables debug=true for assertions that require the diagnostic log; the integrated CI run passed the check.
- First-run setup now writes to a temporary file, verifies the chosen mode and credential, then publishes the completed file. Documentation and a paragraph-scoped regression check cover the separate wizard/template paths; runtime first-launch and injected write-failure behavior still need interactive Windows proof.
- Selection mapping reuse is covered by regression checks for priority, case handling, and lazy metadata lookup; the agent-reported integrated CI run passed 20 checks.
- Parsed configuration lookup no longer falls back to live INI data when a candidate snapshot lacks a section or key; the regression test demonstrated the leak before the fix and the integrated CI run passed 20 checks afterward.
- Task 5.3 source tracing found raw response HTML and Markdown link/image attributes reaching `Shell.Explorer`. `tests/markdown-output-safety-check.ahk` reproduced raw `<script>` markup and link-attribute injection before the fix. The renderer now escapes raw tags, rejects unsafe link/image schemes, escapes attribute values, validates image dimensions, and allows HTTPS images only. The focused check and current CI pass; Windows-control payload execution was not claimed or tested.
- Manual Windows Terminal validation on Windows 10 used a disposable application copy, isolated terminal, and loopback mock transport. Selected text reached the `E` prompt and `G` then `1` prompt once each, with one request per selection and no whole-document fallback. The viewer's selection, copy, select-all, Unicode/Markdown, shortcut isolation, scrolling, resizing, internal anchor, loopback HTTP link, and Close behavior were checked. Windows 11 behavior and external-browser handoff remain unverified. After pooling exposed a blank-document race, the source now waits for the `about:blank` navigation to complete before writing. The repository GUI test passed fresh-content/no-stale-content assertions, independent windows, partial-failure cleanup, 30 warm open/close cycles, pool high-water bound, and shutdown cleanup.
- On Windows 10, create/destroy ActiveX baseline (cold n=10) had median 201.73 ms / P95 223.58 ms and close median 37.66 ms / P95 60.99 ms; warm n=29 creation was 81.95 ms / P95 95.24 ms and close 34.98/41.47 ms. Destroying the control leaked about one USER object per close (118 over 120 warm cycles); six per-destroy alternatives did not fix it. The first reuse implementation rendered blank because asynchronous navigation could overwrite `document.write` (28/30 failures). A disposable harness verified the readiness wait and body replacement; final code waits only when initializing a new host and uses body replacement on pooled hosts. A final QPC profile on Windows 10 / AutoHotkey 2.0.19 (n=60 warm cycles) measured create median/P95 46.34/52.86 ms and close 6.94/15.67 ms, with USER 45→44 and GDI 41→41. The repository GUI regression passed 30 reuse cycles with fresh content, no stale content, independent windows, partial-failure cleanup, pool high-water bound, and shutdown cleanup. These measurements cover the local response viewer only, not request-stage latency.
- The viewer comparison above supplies changed/baseline P50/P95 for the local render lifecycle. The output-routing mock verifies one transport request after renderer failure and recovery without replay; manual Windows Terminal checks recorded one request for each selected prompt. Provider generation/request-stage timing is not included in this comparison.
- First-run failure injection corrupted the temporary credential before verification; the existing settings fixture remained byte-for-byte unchanged, the temporary file was removed, and a fresh retry published the expected mode and key. The focused AutoHotkey fixture passed.
- Selection debug telemetry no longer reads or records the window title when title matching was not used. Regression coverage requires the debug record to omit the title and selected text while retaining non-content decision metadata.
- Streaming documentation was checked for OpenAI, Azure, and Gemini. The current transport waits for completion before reading the response; 9Router streaming remains unverified. No streaming or renderer replacement is justified without measured first-token or compatibility evidence.
- The request-context fixture now verifies a 12,000-character input in the serialized request and a 12,000-character OpenAI-compatible response through the delayed paste path. Its assertion failed against the earlier short response fixture (27 characters), then passed after the fixture was extended; the full CI runner passed 22 checks afterward.
- Remaining measurement/platform evidence is open: comparable baseline/changed request-stage P50/P95 and request counts for representative prompts, a full action-boundary/idle-CPU sample, Windows 11 popup behavior, and runtime streaming behavior of the configured 9Router proxy. No live provider credentials or user settings were accessed, and no provider-end-to-end latency improvement is claimed.
- GitHub-hosted workflow execution remains pending. Interactive response viewer and native-menu dispatch, real editor clipboard/focus behavior, live provider compatibility, and equivalent baseline/P50 measurements remain unverified.
- At the earlier implementation verification, ChatGPT Web review was unavailable. A later GPT-5.6-Sol and GPT-6.2 static optimization review covered published revision `e73597cf21b5894ac1961fd571669ebbfbd10532`; its output was treated as review input, not runtime proof. The additional first-run configuration inconsistency is recorded in `design.md` and `provider-compatibility`.
