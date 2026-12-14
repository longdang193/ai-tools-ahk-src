# Improve response interaction and runtime efficiency

## Why

The current response workflow can prevent users from focusing and copying popup text, repeat selection capture, restore stale clipboard contents after generation, and retry a successful API request when local response handling fails. Long retry waits and the absence of stage measurements also make delays difficult to bound or diagnose. These behaviors affect everyday use and can risk user data or duplicate billable requests.

The repository reviews are static. Safe target identity, reload behavior, clipboard ownership details, provider compatibility, CI behavior, ActiveX resource cleanup, and performance impact require implementation evidence and Windows validation. No performance gains have been measured.

## What changes

- Make popup responses readable, selectable, and copyable with response-window-scoped interaction.
- Give input capture and paste output separate, short-lived clipboard ownership; reuse successfully captured input.
- Isolate transport retry from parsing and display, and bound retry behavior by an end-to-end deadline.
- Add request lifecycle ownership for asynchronous completion and cancellation after defining safe terminal cleanup.
- Validate the original editing target before automatic paste and preserve recoverable output when the target is changed or cannot be verified.
- Load and normalize configuration consistently on startup/reload, and freeze behavior-affecting values for each active request.
- Keep original source text separate from API-only context and preserve the invoked prompt identity through review.
- Measure pipeline stages before claiming performance gains; apply configuration, selection, polling, serialization, provider, and rendering changes only with compatibility evidence.
- Make wait-cursor replacement opt-in while preserving explicit user choices; release any acquired resources on normal shutdown.
- Add deterministic Windows CI coverage for script checks and regression tests, and package releases from an explicit allowlist.
- Use existing prompt-level model and output settings where suitable, and surface provider-reported truncation.

## Capabilities

### New capabilities
- `response-viewer`: focused, selectable and copyable read-only popup responses.
- `clipboard-workflow`: safe input capture, clipboard restoration, and paste output lifecycle.
- `api-request-lifecycle`: bounded retries, response-processing isolation, asynchronous completion and cancellation.
- `runtime-efficiency`: privacy-preserving measurements and evidence-led local overhead reductions.
- `provider-compatibility`: correct, validated provider wire behavior without changing model selection or inference settings.
- `release-validation`: deterministic Windows regression gates and an explicit, verified distribution manifest.

### Modified capabilities
- None. This change adds its capability specifications; no model-selection or inference-setting changes are included.

## Impact

Likely implementation owners are `lib/API.ahk`, `lib/Selection.ahk`, `lib/UI.ahk`, `lib/Config.ahk`, `AI-Tools.ahk`, `settings.ini.default`, `.github/workflows/`, release packaging, and `res/style.css`. Preserve provider routing, prompt formats, hotkeys, Review Before Send, output modes, existing model selection and inference settings, and the lightweight AutoHotkey/ActiveX architecture. Do not silently change existing user preferences or treat proposed model budgets, timeout values, or polling intervals as approved defaults.

## Delivery order

Establish a baseline and implement correctness/data-safety changes first, including target validation, request/configuration ownership, and reload consistency. Then address responsiveness and measured local overhead. Add CI/release safeguards. Consider streaming, viewer reuse, polling changes, or renderer replacement only after compatibility and measurement justify them.
