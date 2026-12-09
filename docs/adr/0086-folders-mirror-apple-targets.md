# 86. Folders mirror the Apple targets

Date: 2026-12-09

## Status

Proposed

## Context

- `Sources/` read as shared code but held both the core shared with the iPhone app (models, services, view models,
  playback) and 48 Apple TV-only files (the app entry point, 30 screens, 17 focus-driven components).
- The iPhone target (`PlaidMobile`) picked its share of `Sources/` through a hand-kept list in `project.yml`:
  six component files one by one, then 21 `includes` patterns under `Sources/Features`, plus two resources listed
  apart. Knowing whether a file ships on iPhone meant reading that list, not the folder.
- `Mobile/` was 38 files in one flat folder; 13 of them (AirPlay video, Chromecast, local media server, external
  display, cast sheet) form one subsystem.

## Decision

- `Sources/` holds only what both Apple apps compile. Both targets take it whole.
- `AppleTV/` holds what only the Apple TV app compiles: `App/` (entry point), `Design/Components/` (tvOS-only
  components), `Features/<Feature>/` (tvOS views). Feature folders keep the same names on both sides, so a screen's
  view model sits at `Sources/Features/X/` and its Apple TV view at `AppleTV/Features/X/`.
- `Mobile/Cast/` groups the iPhone cast and AirPlay video files; the rest of `Mobile/` is unchanged.
- Files were moved with `git mv` only: no line of Swift changed, the module stays `Plaid`, tests are untouched.

## Options considered

### Option A — Move files so folders mirror targets (chosen)
Pros: the folder says who compiles a file; `project.yml` loses the include list; zero code change; history kept by
`git mv`. Cons: 61 paths change, so open branches touching those files must rebase; older ADRs quote old paths.

### Option B — Extract the shared core into a local Swift package or framework (`PlaidCore`)
Pros: the boundary is a module boundary, enforced by access control. Cons: every type, initializer and member used
across the boundary needs `public`, tests need new imports, the Top Shelf subset becomes its own module: hundreds of
edits for a boundary Option A already makes visible. Worth revisiting if a third Apple target (visionOS, macOS) arrives.

### Option C — Keep the layout, document the list
Pros: no churn. Cons: the readability problem stays; the list keeps growing with each shared file.

## Consequences

### Positive
- `project.yml` for `PlaidMobile`: 21 include patterns, 6 named component files and 2 named resources give way to
  two entries (`Mobile`, `Sources`).
- Each target compiles exactly the same 407 files and resources as before, checked by diffing the per-target
  build-phase membership of the generated `project.pbxproj` before and after.
- A shared file that starts using an Apple TV-only type now breaks the iPhone build at once.

### Negative
- A new shared view model must go in `Sources/`, a new tvOS view in `AppleTV/`; putting a tvOS view in `Sources/`
  fails the iPhone build (tvOS-only APIs) rather than being silently excluded.
- ADRs before 0086 cite `Sources/Features/...View.swift` and `Mobile/AirPlay...` paths; they are history and are not
  rewritten.

### Neutral
- The Top Shelf extension still takes `Sources/Shared` and `Sources/Models` only.
- `samsung/` and `titanos/` stay copied into `site/public/tv` and `site/public/titan` by their package scripts
  (ADR 0059, 0085); not changed here.

## References
- ADR 0015 (Top Shelf shares Sources/Shared and Sources/Models), ADR 0083 (folder ownership)
- `project.yml`
