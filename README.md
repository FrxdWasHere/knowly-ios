# Knowly iOS

Native iOS rewrite of Knowly, the free local-first study workspace.
Swift + SwiftUI, iOS 16.0 minimum, iPhone 8 Plus first-class device.
Local study works offline with no account; Supabase is optional.
No analytics, tracking, ads, subscriptions, or in-app AI service.

## Status
- Phases 0-2 merged (audit, foundation, data + backup-v2).
- Phase 3 core learning: `phase3-core-learning` branch / PR, open.
  Deck library/editor, nine question types, grading, study, SRS +
  Daily Review, bookmarks/notes/suspended, Weak Spots, Leeches, Cram,
  Learning Paths, quiz/results/saved resume. See docs/phase3/.
- Phase 4 courses/modules: `phase4-courses-modules` branch / PR,
  stacked on Phase 3, open. Course/module editors + readers, lessons,
  assessments/progress, all 17 block types, native Markdown + math,
  checkpoint questions, highlights, cheat sheets, course/module JSON
  import. See docs/phase4/.
- Phase 5 notebooks/media: `phase5-notebooks-media` branch / PR,
  stacked on Phase 4, open. Notebook list/sections/pages, custom
  triple-stroke canvas (no PencilKit source of truth), all 7 element
  types editable, undo/redo, PDFKit import + annotation overlay,
  audio record/playback/manual transcript, search + study text,
  bundle round-trip, file-backed media. See docs/phase5/.
  Plan and decision docs in `docs/phase1/`.
- Phase 6 productivity/print/export: `phase6-productivity-print`
  branch / PR, stacked on Phase 5, open. Dashboard/analytics,
  XP/levels/streaks/achievements (web formulas), Focus Timer,
  journal, timetable, goals, gradebook, question bank, bookmarks,
  settings, restore points, Prompt Forge + bulk import, Print
  Studio (duplex flashcards, exam, cheat sheet, course, module),
  vector PDF + DOCX export. See docs/phase6/.
- Phase 7 cloud/social: `phase7-cloud-social` branch / PR,
  stacked on Phase 6, open. Optional Supabase (direct REST +
  Phoenix Realtime, publishable key only, Keychain session),
  email/password auth, chunked snapshot sync (512 KiB chunks,
  256 MiB ceiling, CAS manifest), share links, friends/chat +
  private attachments, presence/typing/read receipts, activity,
  study rooms, live multiplayer, duels, leagues, streak races,
  privacy controls, account deletion. APNs is designed/documented
  only — no push backend exists yet. See docs/phase7/.
- Phase 8 release hardening: `phase8-release` branch / PR, stacked
  on Phase 7, open. A10 performance budgets + pagination + bounded
  caches, accessibility pass, density/font-scale/high-contrast/
  colorblind-safe palettes applied, Core Data v1->current migration
  tests, crash/recovery, PrivacyInfo.xcprivacy, App Store metadata
  prepared (distribution ruling pending), version 1.0.0 (8),
  unsigned IPA + Sideloadly/TestFlight docs. See docs/phase8/ and
  the release checklist there: CI-verified vs device-outstanding vs
  Fred rulings are kept separate; nothing here claims physical
  iPhone 8 Plus validation.
- Navigation Option C and notebook page ordering Option A approved
  18 Dec 2026 (docs/phase1/02 and 03).
- CI compiles for iOS 16 and tests on an iOS 18.6 simulator. That does
  not establish physical-device iOS 16 operation; device validation is a
  separate outstanding requirement (`docs/phase1/04-device-validation-checklist.md`).

## Building
The Xcode project is generated with XcodeGen and not committed:

```sh
brew install xcodegen
xcodegen generate
open Knowly.xcodeproj
```

Requires a Mac with Xcode 26.x (Xcode 27 drops iOS 16 support).
CI runs on standard GitHub-hosted macOS runners only, unsigned builds,
zero spending. Never use `-large`/`-xlarge` runner labels (billed even
on public repos).

## Licence
MIT. See LICENSE.
