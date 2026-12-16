# Tasks

## 1. Update the German prompt configuration

- [x] 1.1 Expand `group_german` to the five specified prompts in order, retain identifiers for modes 1–3 and German Explanation, add writing prompt identifiers, and verify unique accelerators.
- [x] 1.2 Update modes 1–3 from rewrite-only wording to the shared educational contract; add the distinct B1–B2 and B2–C1 writing prompts.
- [x] 1.3 Set `response_type=popup` and response-only formatting for all five submenu prompts; preserve German Explanation and unrelated inference settings.
- [x] 1.4 Replace rewrite-only G1–G3 text and generic G4–G5 text with the approved mode-specific teaching structures; remove conflicting `prompt_system` overrides and stale input wrappers.
- [x] 1.5 Update the active local G1–G5 prompt bodies to match the approved proposal while preserving local routing, model settings, German Explanation, and unrelated settings.

## 2. Document and test behavior

- [x] 2.1 Update README shortcuts and manual migration instructions without suggesting that an existing `settings.ini` is replaced or automatically merged.
- [x] 2.2 Update menu configuration regression checks for five entries, order, accelerators, exact prompt identities, Escape cancellation, and the unchanged direct `E` action.
- [x] 2.3 Update output-routing checks for each German submenu prompt with global popup preference enabled and disabled; verify no source paste, no duplicate source prefix, and existing explicit-popup recovery.
- [x] 2.4 Verify local-settings migration guidance preserves a custom German Explanation prompt and unrelated settings; do not read or modify the user's actual settings file.
- [x] 2.5 Assert each mode's own response headings and teaching contract in the template and active local settings, with no rewrite-only override or stale wrapper.

## 3. Evaluate learning quality and validate the change

- [ ] 3.1 Evaluate a small representative set: incorrect sentence, correct sentence, stylistically awkward but valid sentence, ambiguous intent, short message, and longer email or paragraph across the five updated mode-specific prompts.
- [ ] 3.2 Confirm corrections preserve meaning and facts, explanations distinguish errors from optional improvements, and feedback length remains proportionate without requiring exact model wording.
- [x] 3.3 Run applicable AutoHotkey regression checks and validate this OpenSpec change with `openspec validate german-learning-writing-assistant --strict`.
