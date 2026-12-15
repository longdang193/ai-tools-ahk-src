# Tasks

## 1. Policy and configuration

- [x] 1.1 Add and document `allow_unverified_clipboard_owner`, defaulting to `false`, without coupling it to executable-specific copy strategies.
- [x] 1.2 Route uncertain-owner text through the existing Review Before Send confirmation when the setting is disabled; ensure decline or unavailable review never dispatches.
- [x] 1.3 Keep owner and sequence metadata diagnostic only and ensure logs never include captured text.

## 2. Candidate and target correctness

- [x] 2.1 Bind freshness and owner evidence to the exact clipboard candidate that is read; reassess when the sequence changes during a read.
- [x] 2.2 Use one deadline-aware read loop that handles empty candidates and transient clipboard access errors without unconditional recopy or a second retry budget.
- [x] 2.3 Carry the original invocation target through deferred menu capture and report target changes separately from owner uncertainty.
- [x] 2.4 Keep whole-document fallback disabled by default; permit it only after `no_clipboard_update` when opted in, a final and immediately-pre-fallback sequence check show no update, and the original target is revalidated.
- [x] 2.5 Ensure a missing menu invocation target returns a recoverable failure instead of recapturing from the post-menu foreground window.

## 3. Verification

- [x] 3.1 Add deterministic regression checks for owner policy, stale clipboard, sequence changes including at deadline, delayed text, transient read errors, target changes, safe opt-in fallback eligibility, and copy count.
- [ ] 3.2 Manually verify Windows Terminal and a brokered or embedded terminal workflow where available; record target/owner metadata and outcome without content.
- [x] 3.3 Verify the OpenSpec change and update verification evidence with any unverified platform limitations.

## Verification record

- `.github/scripts/Invoke-CiChecks.ps1` passed 20/20 checks: 12 AutoHotkey syntax validations and 8 deterministic regression checks. CI skipped interactive ActiveX focus/selection and real keystroke checks.
- `openspec validate configurable-clipboard-capture-acceptance --strict` passed.
- `git diff --check` passed; Git reported only the repository's existing LF-to-CRLF working-copy normalization warnings.
- Read-only ChatGPT Web review found no remaining actionable production issues after correcting the late-update and empty-read test fixtures.
- Manual Windows Terminal and brokered/embedded-terminal validation remains outstanding. The available Windows computer-use policy prohibits automating terminal applications, so no terminal UI interaction or live API dispatch was performed.
