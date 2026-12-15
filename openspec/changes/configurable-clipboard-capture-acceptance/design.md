# Design: configurable clipboard capture acceptance

## Current-state evidence

The static review of revision `ada7d8b903ff1fe3257ed77b768d7302f7792ba7` found that the capture strategy permits an unverified clipboard owner for Windows Terminal while other processes default to owner PID equality. It also found that a clipboard ownership check can precede a later stable text read, and that empty or temporarily unreadable text may be returned or rejected without using the remaining capture deadline. The reported failure matches the owner-mismatch branch, but runtime process identities were not collected, so the precise runtime cause remains unverified.

## Decisions

### Keep copy strategy independent from acceptance policy

Retain the existing selection strategy for application-specific copy key and whether capture must happen before the menu. Do not use the foreground executable name as the general permission check for fresh clipboard text. Preserve target validation before sending copy and before accepting text.

### Treat clipboard ownership as evidence

Require a clipboard update after the explicit copy action and readable, valid text. Owner identity may be recorded as metadata and may inform whether user review is needed, but a missing or different owner does not alone invalidate the candidate. A matching owner is not proof that the text is the exact selection.

Provide one setting, `allow_unverified_clipboard_owner`, defaulting to `false`. When `true`, fresh otherwise-valid text can proceed under the normal prompt flow even if the owner is missing or differs from the target. When `false`, the existing Review Before Send interaction must confirm the captured text before dispatch. If that confirmation path is unavailable or declined, stop and show a recoverable capture outcome. Do not silently dispatch or add a new confirmation surface.

### Bind evidence to the text candidate

Associate sequence observations and any available owner metadata with the clipboard candidate being read. If the sequence changes during the read, discard that candidate and reassess freshness and ownership evidence for the current candidate before accepting it. This narrows races but does not claim cryptographic or exact source provenance.

### Use one bounded acquisition window

Within the existing capture deadline, continue checking for usable text after empty results and transient clipboard access errors. If the sequence changes during a read, retry against the current candidate within the same deadline. Send the application copy command once per capture attempt; do not unconditionally recopy, add a stabilization sleep, or add an independent nested retry budget. The deadline bounds checks between clipboard operations; an OS clipboard read that blocks cannot be guaranteed to return by a hard real-time deadline.

Whole-document fallback stays off by default. If the user opts in, it may run only after the capture reports `no_clipboard_update`, a final clipboard-sequence check still shows no fresh update, and the original target is still active immediately before the selection-changing command. Recheck the sequence immediately before Ctrl+A to close the gap between timeout classification and fallback. It must not run for a fresh but empty/unreadable candidate, transient read error, uncertain owner, copy failure, or changed/missing target.

### Preserve target identity across menu timing

Capture the invocation target once and carry that identity through both early and deferred capture. Recheck it before sending copy and before accepting a candidate. A changed target is a distinct failure from uncertain clipboard ownership. Do not claim that matching window or process identity proves the same document, tab, or selection remains active.

If the invocation target cannot be identified, preserve that as a failed target context and stop after prompt selection with a recoverable error. Do not treat a zero or missing HWND as permission to resolve the post-menu foreground window.

## Risks and trade-offs

- Allowing uncertain ownership by setting can accept an interleaved clipboard update. Freshness and target checks reduce this risk but cannot prove source provenance; the setting is opt-in.
- Requiring review under the conservative default adds interaction for brokered clipboard hosts. Reuse the current review UI and avoid a second confirmation mechanism.
- Delayed clipboard rendering and host-specific behavior require manual Windows testing. Deterministic fixtures prove decision logic only.
- Clipboard reads may block inside the operating system beyond the application deadline; specification and diagnostics must not promise a hard real-time bound.

## Validation approach

Add deterministic checks for fresh versus stale candidates, missing or mismatched owner under both policy values, sequence changes during reads and at deadline, empty intermediate data, transient read errors, target changes, and no extra copy command. Verify a late clipboard update blocks opt-in whole-document fallback. Manually exercise Windows Terminal and at least one brokered or embedded terminal host where available. Record target/owner process metadata and outcomes only; never log selected text or credentials.
