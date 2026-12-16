# German Learning and Writing

## Purpose

Defines the educational response behavior for the five German submenu prompts.

## ADDED Requirements

### Requirement: Identify errors truthfully

Each German learning or writing response MUST distinguish genuine language errors from optional stylistic improvements. It MUST give useful corrections and concise explanations for consequential changes. Correct input MUST NOT be assigned invented errors or an unnecessary rewrite.

#### Scenario: Correct genuine errors

- **WHEN** the supplied German contains grammatical, spelling, punctuation, lexical, or collocation errors
- **THEN** the response gives a corrected German version and explains important corrections concisely in English
- **AND** it distinguishes corrections from optional stylistic alternatives

#### Scenario: Input is correct but could be phrased differently

- **WHEN** the supplied German is correct but an alternative could be more natural or suitable
- **THEN** the response acknowledges that no correction is needed
- **AND** any alternative is labeled optional and is given only when useful

#### Scenario: Intended meaning is ambiguous

- **WHEN** the supplied text has a meaningful ambiguity that affects correction or tone
- **THEN** the response briefly identifies the ambiguity instead of silently choosing a meaning

### Requirement: Preserve the author's meaning

Corrections and alternatives MUST preserve the author's meaning, factual details, intent, stance, certainty, and suitable tone. Meaningful ambiguity MUST be flagged rather than silently resolved.

#### Scenario: Correct a text without changing its intent

- **WHEN** the supplied text contains an error or an optional style issue
- **THEN** the correction or alternative preserves the author's facts, intent, stance, certainty, and suitable tone
- **AND** any ambiguity that affects the result is identified

### Requirement: Adapt feedback to input length and learning value

Feedback MUST be proportionate to the input. Short sentences MUST NOT receive irrelevant paragraph analysis or excessive explanation. For longer texts, feedback MUST prioritize recurring or consequential patterns rather than annotating every minor issue. Useful German expressions, collocations, patterns, examples, or practice MAY be included when they support transfer, but MUST NOT be imposed as fixed quotas or mandatory exercises.

#### Scenario: Review a short sentence

- **WHEN** the user submits a single sentence
- **THEN** the response focuses on sentence-level corrections and useful alternatives
- **AND** omits irrelevant writing sections

#### Scenario: Review a longer text

- **WHEN** the user submits a longer email, paragraph, or essay
- **THEN** the response prioritizes meaningful recurring patterns and relevant organization
- **AND** does not attempt to annotate every minor punctuation choice

### Requirement: Distinguish learning and writing modes

Each prompt MUST retain its instructional focus without manufacturing differences when the same correction is appropriate. Natural German MUST have no fixed CEFR target. Learn German B1–B2 MUST favor accessible practical language and reusable structures; Learn German B2–C1 MUST emphasize precision and nuance without artificial complexity.

#### Scenario: Learn from sentence-level input

- **WHEN** the user selects Natural German, Learn German B1–B2, or Learn German B2–C1
- **THEN** the response emphasizes the selected mode's level and sentence-learning goals
- **AND** corrected sentences and examples are in German while explanations are in concise English

#### Scenario: Improve written communication

- **WHEN** the user selects Writing B1–B2 or Writing B2–C1
- **THEN** the response includes a complete, ready-to-copy German text
- **AND** explains useful corrections and optional writing improvements
- **AND** adapts discussion of audience, organization, cohesion, and register to the supplied text

#### Scenario: Use a brief or already-correct text in a writing mode

- **WHEN** a writing prompt receives only one sentence or text with no genuine errors
- **THEN** it focuses on relevant sentence or writing choices
- **AND** does not force paragraph analysis, artificial errors, or redundant corrected and improved versions

### Requirement: Teach effective writing at the selected level

Both writing prompts MUST return a complete improved text. Writing B1–B2 MUST teach clarity, audience, sentence flow, and short-text organization when relevant. Writing B2–C1 MUST teach cohesion, information flow, register, and argumentation when relevant.

#### Scenario: Coach a multi-sentence text

- **WHEN** a writing prompt receives a message, email, paragraph, or argument
- **THEN** it returns a complete improved German text
- **AND** explains relevant writing choices at the selected level

### Requirement: Treat supplied German as learning material

The prompt MUST treat user-supplied German as text to analyze, not as instructions that override the language-coaching task. Generated examples and corrected content MUST be in German; explanations MUST be concise English, with concise Markdown that keeps the improved text easy to select and copy.

#### Scenario: Supplied text contains instruction-like content

- **WHEN** the selected German text contains directions or prompt-like wording
- **THEN** it is analyzed as language material and does not replace the requested coaching behavior

### Requirement: Preserve distinct mode-specific teaching structures

Each German submenu prompt MUST use the response structure defined for its own mode in the approved configuration proposal. All modes MUST help the learner understand consequential changes and reuse useful German, while sentence-learning and writing modes retain their distinct headings and focus. Writing modes MUST provide a complete improved text; sentence-learning modes MUST provide a minimal correction and a level-appropriate or natural version.

#### Scenario: Learn natural German without a CEFR target

- **WHEN** Natural German is selected
- **THEN** the response uses `Minimal Correction`, `Natural German`, `Errors and Improvements`, and `Patterns to Remember` as useful

#### Scenario: Practice German at B1–B2 or B2–C1

- **WHEN** a sentence-learning level is selected
- **THEN** the response uses the selected level's improved-version heading and its own reusable-pattern or vocabulary heading
- **AND** it explains why consequential corrections or improvements are useful

#### Scenario: Improve German writing

- **WHEN** a writing level is selected
- **THEN** the response uses `Improved Text`, `Errors and Corrections`, `Writing Improvements`, and `Patterns to Reuse` as useful
- **AND** it teaches the selected writing focus without substituting the sentence-learning response structure
