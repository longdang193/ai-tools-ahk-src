# Design

## Current state and evidence

At reviewed revision `9c8a42e3583aadbea6e4971bb9d10bd508c401dc`, `settings.ini.default` defines `group_german` with three children (`prompt_german_natural`, `prompt_german_b1_b2`, and `prompt_german_b2_c1`) and keeps `prompt_german_explanation` as a direct `E` action. The existing group implementation and explicit popup failure recovery already provide the required menu and delivery mechanisms. The current German group tests assert three submenu entries; output routing tests cover German Explanation but not all three rewrite prompts.

The review proposes configuration and prompt changes rather than application architecture changes. `response_type=popup` selects delivery, while `replace_selected=True` controls response formatting and prevents application-level source prepending. These settings must remain distinct: the response viewer leaves the source selection untouched, and the learner may copy and paste the generated text manually.

## Decisions

### Preserve menu and prompt identity

- Keep the `[group_german]` identifier and the existing identifiers for modes 1–3 and German Explanation.
- Order the five submenu entries as Natural German, Learn German B1–B2, Learn German B2–C1, Writing B1–B2, and Writing B2–C1, using unique sequential accelerators `G` then `1`–`5`.
- Keep German Explanation as the existing direct `E` action; do not add a duplicate explanation prompt.
- Preserve existing unrelated menu entries and prompt settings.

### Share teaching principles, distinguish the modes

All five prompts identify genuine errors, provide useful corrections and explain consequential changes in concise English. Corrected or improved German remains in German. They distinguish actual errors from optional improvements, preserve meaning and factual details, and flag meaningful ambiguity rather than silently changing intent.

Natural German has no fixed CEFR target. B1–B2 focuses on accessible, reusable structures and practical language production. B2–C1 focuses on precision, nuance and grammatical flexibility without artificial complexity. The two writing modes return a complete, ready-to-copy text and teach written construction: B1–B2 emphasizes clarity, audience, sentence flow and short-text organization; B2–C1 emphasizes cohesion, information flow, register and argumentation where relevant.

Use adaptive feedback. A correct input is not assigned invented errors; an awkward but valid expression may receive a clearly labeled optional alternative. Short inputs receive concise feedback; long inputs prioritize recurring and consequential patterns. Useful expressions or practice are optional and proportionate, not mandatory output quotas.

Each menu mode keeps its approved response structure. Natural German uses `Minimal Correction`, `Natural German`, `Errors and Improvements`, and `Patterns to Remember`. B1–B2 and B2–C1 sentence-learning prompts retain their own level-specific improved-version and learning sections. Both writing prompts use `Improved Text`, `Errors and Corrections`, `Writing Improvements`, and `Patterns to Reuse`. All modes explain why consequential corrections help the learner; shared teaching goals do not make their output headings interchangeable. The prompt bodies come from the approved review, with explicit reasons for writing corrections made clear.

### Keep output delivery independent from source editing

Set `response_type=popup` for all five German submenu prompts so the global popup preference cannot route them to automatic paste. Set `replace_selected=True` so the response is not prefixed with a duplicate copy of the input. This does not authorize replacing or appending to the source selection: the response appears in the existing viewer for manual selection and copy. Preserve the existing clipboard recovery behavior if an explicitly requested popup cannot be displayed.

### Keep migration manual

Update `settings.ini.default` and document the new entries and order. Existing installations still need a manual merge for future template changes; do not add automatic merging. For this follow-up, update only the five authorized German prompt bodies in the active local settings so the running configuration receives the approved learning behavior. Preserve local routing and model settings, the custom German Explanation prompt, credentials, and all unrelated settings. Migration guidance continues to tell users to back up their file and retain custom and unrelated sections.

## Risks and mitigations

- **Modes can produce overlapping answers.** Specify distinct learning versus writing emphases, but allow the same correction where it is genuinely best; do not force artificial differences.
- **Language models can overcorrect or invent explanations.** Require error-versus-style labels, preservation of meaning, and an explicit no-error outcome. Evaluate representative examples without requiring exact model wording.
- **Long input can produce excessive feedback.** Prioritize recurring patterns and keep sections optional and proportional.
- **Existing settings do not inherit template updates.** Provide manual migration instructions and leave personal files untouched.

## Validation intent

Deterministic tests cover menu order, accelerators, prompt identity, explicit popup settings, no automatic source paste, response formatting, and recovery. A small manual/model evaluation set checks educational quality across short, correct, incorrect, ambiguous, and longer written inputs. These examples assess observable behavior; they do not certify German proficiency or prescribe exact output text.
