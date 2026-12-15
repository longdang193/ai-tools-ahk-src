# Configurable clipboard capture acceptance

## Why

The December 15, 2026 static review of revision `ada7d8b903ff1fe3257ed77b768d7302f7792ba7` found that fresh clipboard text can be rejected solely because its owner PID differs from the target or cannot be determined. The current exception is tied to `WindowsTerminal.exe`, so terminal integrations and other clipboard bridges can fail despite successfully copying selected text. The screenshots and source identify the rejection branch, but the actual foreground and clipboard-owner processes were not captured; the runtime root cause remains to be confirmed.

The review also found that clipboard owner evidence is checked separately from a later text read, and that empty or transiently unreadable clipboard data may fail before the existing capture deadline. This can both reject usable delayed text and associate a prior ownership decision with newer clipboard contents.

## What changes

- Separate application copy mechanics from clipboard-owner acceptance.
- Treat owner identity as evidence and diagnostics, not proof of clipboard provenance or a universal acceptance gate.
- Define a lightweight configurable policy for fresh text with uncertain ownership, using the existing review interaction and a conservative default.
- Keep freshness and target checks, and evaluate clipboard evidence against the same candidate update whose text is read.
- Continue bounded reads of empty or transiently unavailable text within the existing deadline, without resending the copy command or adding mandatory stabilization delays.
- Preserve the original invocation target through deferred capture and report target changes distinctly from ownership uncertainty.

## Scope and non-goals

This change covers acceptance and acquisition of clipboard input. It does not redesign the selection subsystem, add per-application broker registries, create additional capture pipelines or background workers, guarantee exact clipboard provenance, change model/provider behavior, or change output-paste restoration. Whole-document fallback remains disabled by default. When explicitly enabled, it is limited to a capture with no fresh clipboard update and a still-valid original target; uncertain ownership, a fresh but unreadable update, and target changes never trigger it.

## Evidence and limits

- Static source review of commit `ada7d8b903ff1fe3257ed77b768d7302f7792ba7` maps the reported owner-mismatch message to the owner-acceptance branch.
- Source review identifies a Windows Terminal executable-specific exception and a stable-read path that does not fully use the capture deadline.
- The review did not execute the script or identify the actual target and clipboard-owner processes. The cross-process ownership explanation is a leading hypothesis, not a confirmed runtime trace.
- Windows clipboard sequence changes establish that clipboard contents changed; they do not prove which application produced the data or that it came from the selected text.

## Impact

Likely ownership is in `lib/Selection.ahk`, configuration defaults, clipboard workflow checks, and the existing Review Before Send flow. Manual Windows validation is required for real terminal hosts and clipboard bridges; deterministic checks can validate policy and deadline behavior but cannot prove Windows clipboard provenance.
