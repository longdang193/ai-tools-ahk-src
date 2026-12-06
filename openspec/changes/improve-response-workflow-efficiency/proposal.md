# Improve response interaction and runtime efficiency

## Why

The current response workflow can prevent users from focusing and copying popup text, repeat selection capture, restore stale clipboard contents after generation, and retry a successful API request when local response handling fails. Long retry waits and the absence of stage measurements also make delays difficult to bound or diagnose. These behaviors affect everyday use and can risk user data or duplicate billable requests.

The repository review is static. ActiveX keyboard behavior, clipboard ownership details, provider compatibility, and performance impact still require Windows validation and measurement.

## What changes

- Make popup responses readable, selectable, and copyable with response-window-scoped interaction.
- Give input capture and paste output separate, short-lived clipboard ownership; reuse successfully captured input.
- Isolate transport retry from parsing and display, and bound retry behavior by an end-to-end deadline.
- Add request lifecycle ownership for asynchronous completion and cancellation after defining safe terminal cleanup.
- Measure pipeline stages before claiming performance gains; apply low-risk serialization, configuration, and rendering improvements only with compatibility evidence.
- Use existing prompt-level model and output settings where suitable, and surface provider-reported truncation.

## Capabilities

### New capabilities
- `response-viewer`: focused, selectable and copyable read-only popup responses.
- `clipboard-workflow`: safe input capture, clipboard restoration, and paste output lifecycle.
- `api-request-lifecycle`: bounded retries, response-processing isolation, asynchronous completion and cancellation.
- `runtime-efficiency`: privacy-preserving measurements and evidence-led local overhead reductions.

### Modified capabilities
- None. No maintained OpenSpec specifications exist yet in this repository.

## Impact

Likely implementation owners are `lib/API.ahk`, `lib/Selection.ahk`, `lib/UI.ahk`, `lib/Config.ahk`, `AI-Tools.ahk`, `settings.ini.default`, and `res/style.css`. Preserve provider routing, prompt formats, hotkeys, Review Before Send, output modes, and the lightweight AutoHotkey/ActiveX architecture. Do not treat proposed model budgets or timeout values in the review as approved defaults.

## Delivery order

Establish a baseline and implement correctness/data-safety changes first. Then address responsiveness and measured local overhead. Consider streaming or renderer replacement only after compatibility and measurement justify them.
