# Design

## Context

See `proposal.md` for the user problem and intended outcomes. The current popup menu reads a flat list of prompt names and dispatches through item positions. Review Before Send independently reads that list. Request context captures a combined popup boolean, so it does not retain whether popup display came from the global preference or an explicit prompt override. `ShowResponseWindow()` currently falls back to pasting when writing response HTML fails.

## Goals / Non-Goals

**Goals:**

- Give the popup menu and Review Before Send one parsed, validated view of menu entries and prompt groups.
- Preserve the prompt identity selected from either a top-level entry or submenu through request dispatch.
- Preserve explicit popup intent separately from the combined display decision through asynchronous completion.
- Make the default template usable on first run while keeping existing personal settings user-controlled.

**Non-Goals:**

- Nested groups, custom keyboard hooks, a new prompt execution pipeline, or changes to API providers.
- Automatic merging or rewriting of existing `settings.ini` files.
- Changes to the global popup toggle's meaning or fallback behavior for global-only popup requests.

## Decisions

### Use one normalized menu configuration

Add a configuration reader that converts `[popup_menu]` entries into ordered prompt, group, and separator records. A `group_*` reference resolves to a group section with `menu_text` and comma-separated `items` containing prompt section names. Groups are one level deep. Validate references and keyboard accelerator uniqueness at each menu level, diagnose invalid entries, and omit them rather than allowing positional dispatch to select an unrelated prompt.

The popup menu and Review Before Send consume the same normalized records. Review Before Send expands groups in visible order, omits group headings, and uses the selected prompt identifier to locate the correct template. This avoids separate parsing rules drifting over time.

### Bind prompt identity to menu callbacks

Bind each executable prompt name directly to its callback. Do not recover prompt identity from an item position: submenu positions are local to each menu and can collide. Group selection opens a native AutoHotkey submenu; only a child prompt callback starts a request. Native submenus use configured accelerators so the interaction is sequential without a custom keyboard state machine.

### Carry explicit popup intent through the request

At request start, capture both the resolved display decision (`global preference OR response_type=popup`) and whether `response_type=popup` explicitly required a window. Keep both values in the request context. A successful response uses the resolved display decision. If display fails, branch on explicit intent: explicit popup copies the full response to the clipboard and notifies the user; a failed recovery copy is reported and never triggers a paste. A popup requested only by the global setting retains its current fallback.

### Add German prompts to the default template

Add the three German rewrite prompt sections and their submenu definition to `settings.ini.default`. Keep German Explanation as a direct top-level prompt with the `E` accelerator and `response_type=popup`. Use unique group and child accelerators (`G`, then `1`, `2`, or `3`) and preserve existing prompt ordering outside the insertion point.

## Risks / Trade-offs

- [Native accelerator behavior differs across supported Windows or AutoHotkey versions] → Validate `G` then `1`/`2`/`3`, Escape cancellation, and existing shortcuts on supported Windows versions before accepting the feature.
- [Malformed user menu configuration can hide actions] → Report invalid references and conflicts clearly, omit only invalid entries, and retain valid flat and grouped entries.
- [Clipboard recovery replaces the current clipboard after explicit popup failure] → Make the notification explicit that the generated response was copied; do not perform a delayed clipboard restore that could overwrite later user copies.
- [Existing users do not receive new template sections automatically] → Document the manual configuration migration and never replace their personal settings file.

## Migration Plan

New installations receive the group and German prompts from `settings.ini.default`. Existing installations keep their current `settings.ini`; README instructions explain how to copy the relevant prompt sections and menu entries, set `response_type=popup` for German Explanation, and reload settings. Rollback consists of removing the group reference and added prompt sections from the user's configuration; flat menu entries remain supported.
