# Proposal

## Why

German learners need a predictable way to choose natural, B1–B2, or B2–C1 rewrites without conflicting single-key accelerators. German explanations also need to remain out of the source application if their required response window cannot be displayed.

## What Changes

- Add reusable, settings-driven prompt groups with sequential submenu shortcuts while keeping existing flat prompt menus valid.
- Add natural German, B1–B2, and B2–C1 rewrite prompts to the default settings template and place them in a German submenu; keep German Explanation as a direct menu action with popup output configured.
- Include grouped prompts as executable choices in Review Before Send, preserving the selected prompt as the initial template.
- Preserve the distinction between the global popup preference and a prompt explicitly configured for popup-only output. On explicit popup display failure, keep the generated response recoverable and notify the user without pasting into the source application.
- Do not overwrite or publish a user's existing `settings.ini`; personal settings migration remains user-controlled.

## Capabilities

### New Capabilities

- `prompt-menu-groups`: Settings-driven submenu groups, sequential shortcuts, and consistent prompt selection across the popup menu and Review Before Send.
- `prompt-output-routing`: Prompt-specific popup routing and safe handling when an explicitly required response window cannot be displayed.

### Modified Capabilities

None. The repository has no maintained OpenSpec specifications yet.

## Impact

Likely implementation owners are `lib/UI.ahk`, `lib/Config.ahk`, `lib/API.ahk`, `settings.ini.default`, `README.md`, and `tests/`. Existing flat-menu settings, prompt execution, global popup behavior, Review Before Send, and custom personal settings must remain compatible. No API, dependency, global hotkey, or separate German processing pipeline is introduced. Native Windows submenu and ActiveX behavior requires runtime validation.
