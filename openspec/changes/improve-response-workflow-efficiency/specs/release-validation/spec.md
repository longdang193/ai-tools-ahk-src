# Release validation

## ADDED Requirements

### Requirement: Run deterministic regression checks in Windows CI

Pull-request CI MUST run AutoHotkey syntax validation and deterministic regression checks using fixtures and a local mock HTTP endpoint. CI MUST NOT require a user's private `settings.ini`, paid API access, or flaky interactive GUI automation. GUI behavior that requires a desktop session MUST be validated in a suitable interactive environment and reported separately.

#### Scenario: Pull request validation runs

- **WHEN** a pull request changes application code
- **THEN** syntax and deterministic regression checks run without external API credentials

#### Scenario: A behavior requires interactive GUI proof

- **WHEN** a check depends on real desktop focus, clipboard, ActiveX, or editor behavior
- **THEN** it is recorded as a manual Windows validation item rather than represented as covered by headless CI

### Requirement: Package from an explicit distribution manifest

Release packaging MUST include only intended script/runtime assets from an explicit allowlist. It MUST exclude private settings, credentials, development metadata, and test artifacts. The produced archive MUST be inspected or validated against the manifest, while both compiled and script-based distributions remain usable.

#### Scenario: Release archive is produced

- **WHEN** a tagged release is packaged
- **THEN** the archive contains only the approved executable/script, default settings, library/resource files, README, and license

#### Scenario: Private or development files exist in the repository

- **WHEN** release packaging runs with private settings or test files present
- **THEN** those files are excluded from the distribution archive
