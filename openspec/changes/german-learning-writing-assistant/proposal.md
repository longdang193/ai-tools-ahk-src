# Proposal

## Why

The current German submenu provides three rewrite levels but does not consistently teach learners why corrections are needed or distinguish errors from optional stylistic improvements. It also lacks dedicated prompts for practical and advanced German writing.

## What Changes

- Expand the existing German submenu from three to five sequential choices: Natural German, Learn German B1–B2, Learn German B2–C1, Writing B1–B2, and Writing B2–C1.
- Keep the three existing prompt identifiers, add two writing prompt identifiers, and preserve German Explanation (`E`) as a direct action.
- Give all five submenu prompts a shared educational response contract, with distinct sentence-learning and writing-coaching emphases.
- Route each of the five prompts to an explicit response window and keep the source selection unchanged for manual copy and reuse.
- Update the default template, user documentation, OpenSpec requirements, and regression coverage. Existing personal `settings.ini` files remain user-managed and are not merged or overwritten.

## Capabilities

### New Capabilities

- `german-learning-writing`: Educational feedback and level-specific German learning and writing behavior.

### Modified Capabilities

- `prompt-menu-groups`: Replace the three-item German rewrite requirement with the five-item learning/writing submenu while retaining the existing menu mechanics.
- `prompt-output-routing`: Require explicit popup routing for each German learning and writing prompt.

## Impact

The expected changes are configuration, documentation, OpenSpec artifacts, and tests. The feature reuses the existing prompt menu, request pipeline, explicit popup routing, and response viewer. No new model, endpoint, inference defaults, clipboard behavior, or processing pipeline is introduced. Existing prompt identifiers for Natural German, B1–B2 German, B2–C1 German, and German Explanation remain stable. Local settings migration is documented but not performed by the application.
