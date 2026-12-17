# Phase 1 plan — native foundation (non-blocked scope)

Date: 18 December 2026. Spec: Knowly Native iOS Rewrite Specification v1.0,
section 15 Phase 1. Phase 0 audit + follow-up: PR #1 (`phase0-audit`).
This plan and foundation: PR on `phase1-foundation`, base `main`. Neither PR
is merged by Muse; Fred merges.

## Fred's decisions applied (18 Dec 2026)

1. Bundle ID: reuse existing Knowly identity, pending Apple verification
   (doc 05). `com.FrxdWasHere.knowly` is a placeholder, not a registration claim.
2. Navigation: Option C APPROVED (doc 02). Native tabs, searchable grouped More sheet, course contents toolbar/sheet, tab badges.
3. Deployment target iOS 16.0: APPROVED, enforced in project + CI assertion.
4. Public repo, standard GitHub macOS runners only, zero spending: APPROVED.
   Physical-device testing deferred until borrowed Mac access.
5. Bound Edition workspace visual source: APPROVED, tokens in code.
6. Notebook page ordering: Option A APPROVED (doc 03). sortIndex seeded from pageIds, createdAt historical, display-order bundle export as intentional bug fix.

Acceptance clarification (Fred): CI compilation and simulator tests do not
establish successful physical-device operation on iOS 16. Device validation
is tracked separately in doc 04 and remains outstanding.

## 1. Scope in this PR

- Repo structure per spec section 5.3 (App/Core/Domain/Data/Features/
  Integrations/Resources/Tests, created as needed; empty feature dirs are
  not committed as noise — they appear with their first real file).
- XcodeGen `project.yml`; generated `.xcodeproj` is gitignored.
- SwiftUI app entry, small `AppEnvironment`, Option C shell (native tabs +
  searchable grouped More sheet + course-contents sheet + badges).
- Bound Edition design tokens: paper/ink/coral/grape/hairline, light+dark,
  dark surface = background (no-box rule), paper sheets light in both modes,
  44pt touch floor, motion tokens, three-state MotionPolicy
  (OS reduce / in-app reduce / Potato).
- Core Data model v1: Deck, Question, Course, CourseModule, CourseLesson,
  Module, CheatSheet, SyncMetadata, Notebook, NotebookSection,
  NotebookPage (sortIndex canonical) entities.
  Hand-authored `.xcdatamodel` XML; compiled by CI (`momc`), which is the
  first real validation of the model file.
- Repository protocols (deck/course/module/backup), domain enums with exact
  serialized raw values, error type, os.Logger wrapper (no analytics).
- XCTest: token, motion-policy, and raw-value smoke tests.
- CI: `macos-15` standard runner, pinned Xcode 26.3, unsigned generic-iOS
  build + unit tests on iOS 18.6 simulator, labelled honestly.

## 2. Explicitly not in this PR

Feature screens behind approved shell; notebook element payloads; Supabase;
backup import/export implementation; font bundling (licence audit says
OFL-1.1, bundling is a later PR); app icon artwork; signing/TestFlight.

## 3. Sequence after this PR

1. Navigation C and notebook order A ruled (docs 02/03) — implemented in shell + model + ordering tests.
2. Phase 2 data layer: repositories over Core Data, backup-v2 codec +
   fixtures (Phase 0 follow-up doc 03 plan), file storage, recovery points.
3. Phase 3 core learning with golden tests from the TS suite.
4. Borrowed-Mac device validation whenever access appears (doc 04) — it
   gates any "runs on iPhone 8 Plus" claim, not Phase 2/3 coding.

## 4. Xcode project generation: XcodeGen vs committed .xcodeproj

Chosen: **XcodeGen `project.yml`, project generated in CI / on a borrowed Mac.**

- A committed `.xcodeproj` is a large generated plist graph that is painful
  to author or review without Xcode (Fred is Windows-only; Muse has no Mac).
  Hand-editing `project.pbxproj` blind is how projects corrupt silently.
- `project.yml` is small, diffable, reviewable on Windows, and CI generates
  the project deterministically with `brew install xcodegen` (free, standard
  runner). Zero budget preserved; no paid service.
- Cost: one extra CI step and a tool dependency. Mitigation: pin nothing
  floating in app dependencies (none yet); if XcodeGen ever breaks, the
  fallback is generating once on a borrowed Mac and committing the result.
- Alternative considered: Swift Package only. Rejected: an iOS app target,
  asset catalog, Core Data model compilation, and signing all want a real
  Xcode project; SPM-only app packaging is fragile for this scope.

## 5. Exit criteria, split honestly

### CI-verifiable (this PR can prove)
- [ ] Project generates from `project.yml` on a standard macOS runner.
- [ ] App compiles/links for generic iOS with deployment target 16.0
      (compiler enforces iOS 16 API availability).
- [ ] Unit tests pass on iOS 18.6 simulator (oldest runtime on the image).
- [ ] Core Data model compiles (`momc`) as part of the build.

### NOT established by CI (outstanding, doc 04)
- [ ] App launches/runs on a physical iPhone 8 Plus, iOS 16.7.x.
- [ ] Performance/memory on A10 + 3 GB RAM; Touch ID; drawing feel; audio;
      backgrounding; haptics; VoiceOver feel; signing/install path.
- [ ] iOS 16.x simulator runtime execution (Tier B experiment, unproven).

Phase 1 foundation exit = CI-verifiable list green (navigation/page-order
rulings recorded and implemented). Device list stays open until borrowed Mac.
