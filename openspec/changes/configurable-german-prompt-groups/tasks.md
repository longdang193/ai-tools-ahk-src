# Tasks

## 1. Parse and validate grouped menu configuration

- [x] 1.1 Add a shared normalized menu reader for flat prompts, separators, and one-level `group_*` sections with ordered prompt references; verify valid ordering, missing references, malformed groups, accelerator conflicts, and flat-menu compatibility with focused checks.

## 2. Integrate grouped menu selection

- [x] 2.1 Build native submenus from normalized entries and bind executable prompt identifiers directly to callbacks; verify each child dispatches exactly once and group selection alone does not dispatch.
- [x] 2.2 Update Review Before Send to flatten executable prompts from groups in menu order and preserve the invoked template; verify group labels are excluded and the correct initial template is selected.
- [x] 2.3 Validate sequential accelerators, Escape cancellation, unrelated existing shortcuts, and source-text preservation on supported Windows versions; record the tested AutoHotkey and Windows versions.

## 3. Preserve explicit popup routing safely

- [x] 3.1 Capture explicit `response_type=popup` separately from the global display decision in the request context; verify a settings change during an in-flight request does not alter its route.
- [x] 3.2 Handle explicit popup initialization and rendering failures by copying the full response and notifying the user, with no paste even if clipboard recovery fails; verify global-only popup failure retains its existing fallback.

## 4. Add default prompts and user guidance

- [x] 4.1 Add the German submenu, three level-specific rewrite prompts, and explicit popup setting for German Explanation to `settings.ini.default`; verify group references, prompt sections, unique accelerators, and required output settings are consistent.
- [x] 4.2 Document sequential shortcuts and safe manual migration/reload steps in `README.md`; verify the instructions never replace an existing personal `settings.ini`.

## 5. Verify integrated behavior

- [x] 5.1 Run applicable AutoHotkey checks and exercise prompt selection, Review Before Send, popup success/failure, clipboard recovery, and legacy flat menus; record results and leave any unsupported Windows-only claims unverified.
- [x] 5.2 Validate the OpenSpec change with `openspec validate configurable-german-prompt-groups --strict` and resolve all reported errors and warnings.

## Verification record

- AutoHotkey v2.0.19 on Windows 10 IoT Enterprise LTSC, build 19045: passed `tests/prompt-menu-groups-check.ahk`, including native `G` then `1`/`2`/`3`, `E`, Escape cancellation, source sentinel preservation, and an existing flat shortcut.
- Passed `tests/prompt-output-routing-check.ahk`, `tests/response-viewer-check.ahk`, `tests/request-lifecycle-check.ahk`, and `tests/runtime-checks.ahk`.
- After correcting submenu construction, reran all five checks and ran `tests/prompt-menu-groups-check.ahk` against the local `settings.ini`; production `InitPopupMenu()` created the three-item German submenu successfully.
- `openspec validate configurable-german-prompt-groups --strict`: passed.
- `git diff --check`: passed.
- Native submenu interaction was exercised with a stub dispatcher; third-party target-application behavior was not separately exercised.
