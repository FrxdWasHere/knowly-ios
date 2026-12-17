# 06 — Golden Test Catalog (Phase 0, chunk C)

Source: `~/workspace/work/pr90/repo` (5.3.0, main 6383465 + PR #93 fixes; PR #92 absent). Spec §14. Static catalog only — suite not run, per task.

## 1. Runner configuration

- Runner: Vitest ^5.0.5 (`package.json`: `"test": "vitest run"`, `"test:watch": "vitest"`).
- Config: `vitest.config.ts` — `environment: "node"` (no DOM, no jsdom/happy-dom), `include: ["src/**/*.test.{ts,tsx}"]`, `@` alias to `./src`. No setup file, no coverage config, no snapshot serializers.
- Consequences: UI tests cannot mount/interact. The 40 `.test.tsx` files assert via `renderToString` (react-dom/server; 41 files reference it) and/or by reading source files as text (36 files use `readFileSync`-style static assertions). Zero `toMatchSnapshot`/`toMatchInlineSnapshot` in the tree — there are no snapshot tests to port, which is good news for golden-fixture extraction.
- Totals: **231 test files**, **2,949 test declarations** counted by `it(`/`test(` at line start (incl. `.each`/`.skip` variants; only 4 `.each` declarations exist, so declaration count ≈ case count, slightly under). Counts below are declarations per file, not executed cases.
- By directory: `src/lib/` 113, `src/lib/social/` 33, `src/components/` 17, `src/store/` 14, `src/components/print/` 13, `src/components/social/` 8, `src/routes/_authenticated/` 7, `src/lib/notes/` 6, `src/components/ui/` 4, `src/` 2, `src/components/blocks/` 2, `src/components/dashboard/` 2, `src/components/share/` 2, `src/components/cheat-sheet/` 1, `src/components/live/` 1, `src/components/srs/` 1, `src/desktop/` 1, `src/hooks/` 1, `src/integrations/supabase/` 1, `src/pwa/` 1, `src/routes/` 1.

## 2. Behavior-golden vs UI/static — how to read the catalog

- **Behavior-golden (port as fixtures):** pure-logic suites over `src/lib`/`src/store` functions — inputs/outputs translate to Swift XCTest fixtures directly. Most `src/lib/*.test.ts` and `src/store/*.test.ts`.
- **Render-assert (port as acceptance checks, not fixtures):** `.test.tsx` suites using `renderToString` to assert markup/text presence (print papers, chat view, cheat-sheet sheet, content blocks). Native equivalent: view-model/output assertions + visual checks; do not transliterate HTML assertions.
- **Static-source (drop or convert to lint/design tokens):** suites reading CSS/source text to enforce rules (dark-mode-static/sweep, chromium109-color-mix, theme-dom in part, app-shell-*, mobile-layout, production-readiness, ci-drafts, env-example, tauri-config, sw-precache). These guard web implementation details; the underlying rules (e.g. dark-mode box/paper rules) belong in the design-system spec, not XCTest.
- Tag column: `render` = uses renderToString/react-dom; `static-source` = reads files as text. Untagged `.ts` suites are presumed behavior tests (spot-checked, not every file read).

## 3. Golden-test candidates by spec §14.1 area


| §14.1 area | Primary suites (declarations) | Notes |
|---|---|---|
| SRS scheduling & due queues | `src/lib/srs.test.ts` (49) | describe blocks: newCard/cardStage, previewInterval, schedule, deckSrs/collectDue, weak & leech collection, forecast, srs config, gradeFromOutcome, clampSrsConfig. Single best golden source; extract interval/queue fixtures first (phase 3 gate). Supporting: `src/components/srs/pause-card-button.test.ts` (2, UI), `src/lib/rounds.test.ts` (18). |
| Grading, all 9 types | `src/lib/interactive.test.ts` (15), `src/lib/answers.test.ts` (18), `src/lib/quiz-grading-fixes.test.ts` (12), `src/lib/question-display.test.ts` (52) | Verify per-type coverage explicitly when extracting: flashcard/multiple-choice/multiple-select/true-false/fill-blank/short-answer/ordering/matching/word-bank (`lib/types.ts`). question-display is the largest; likely mixes display + grading + shuffle mapping — split on extraction. |
| Answer shuffling & correct-answer mapping | `src/lib/shuffle-audit.test.ts` (12), `src/lib/question-display.test.ts` (52) | Fred's rule: answers shuffle everywhere incl. flashcard print, matching lists shuffle independently. Fixtures must pin seed/order mapping, not just "is shuffled". |
| XP, levels, achievements, streaks | `src/lib/gamification.test.ts` (14) | Supporting: `src/lib/social/streak-race-logic.test.ts` (12), `league-logic.test.ts` (15), `duel-scoring.test.ts` (10) for social XP variants (duel +25 local-only rule lives hereabouts — verify). |
| Learning path progress | `src/lib/learning-paths.test.ts` (21, 565L) | Stage progress/unlock fixtures. |
| Import schema validation | `src/lib/schema.test.ts` (19), `src/lib/bulk-import.test.ts` (18), `src/lib/import-detect.test.ts` (8), `src/lib/module-schema.test.ts` (1), `src/lib/content-blocks.test.ts` (19), `src/lib/courses.test.ts` (25) | Note module-schema has 1 declaration — thin. Word-bank blanking defect class (capitalized sentence-start targets) must be in fixtures: validate as importer blanks/compares, not raw JSON. |
| Backup-v2 parsing & preview | `src/lib/backup-v2.test.ts` (7, 125L) | **Thin relative to risk.** Only 7 declarations for the compatibility contract; phase 2 needs a much larger fixture set generated from TS (spec §9.4 matrix). Supporting: `src/store/knowly-persistence.test.ts` (74), `snapshots` behavior via `cloud-local-content.test.ts` (8). |
| Cloud sync conflict/format guards | `src/lib/cloud-app-state.test.ts` (24), `cloud-account-switch-guard.test.ts` (18), `cloud-account-switch.test.ts` (13), `cloud-local-content.test.ts` (8), `sync-conflict.test.ts` (4), `state-tab-sync.test.ts` (14); `src/store/cloud-sync-{apply 13, conflict 8, erase 11, identity 12, push 13, recovery 6}.test.ts` | Strongest guard coverage in the tree (PR #90/#93 chunked-sync hardening). Port format guards verbatim as fixtures before any phase 7 sync code; erase/identity suites encode destructive-path rules. |
| Notebook element conversion & rendering geometry | `src/lib/notes/render.test.ts` (8), `notes.test.ts` (15), `notes-bug-bash2.test.ts` (10), `notes/part-b-audit.test.ts` (15), `notes/pdf.test.ts` (7), `notes/pdf-import.test.ts` (4), `notes/audio.test.ts` (12), `notes/audio-recording.test.ts` (9) | Geometry/conversion coverage is modest vs the 4,054L canvas route. Stroke [x,y,pressure] round-trip + sanitize (`db.ts` sanitizeNoteElement) fixtures are phase 5 prerequisites; expect to author new golden fixtures from TS behavior, not just port. |
| Print layout calculations | `src/lib/flashcard-sheet-layout.test.ts` (22), `print-options.test.ts` (11), `print-parity.test.ts` (7), `print-columns.test.ts` (4), `print-measure-cache.test.ts` (8), `print-rasterize.test.ts` (47), `print-theme.test.ts` (15), `flashcard-vector-pdf.test.ts` (3); render-assert: `src/components/print/deck-flashcards.test.tsx` (67), `deck-flashcards-multicard.test.tsx` (72), `print-batch.test.tsx` (34), `print-margins-custom-paper.test.tsx` (32), `classic-revamp.test.tsx` (27), `course-paper-audit.test.tsx` (25), `module-paper-audit.test.tsx` (23) | Layout math = golden; paper markup = acceptance/visual. Duplex backs/cut guides live in the multicard suite. Browser measurement (print-measure-cache/rasterize) has no native analogue — pin final geometry numbers, not the measuring method. |

Other high-value behavior suites beyond §14.1's list: `src/store/knowly-persistence.test.ts` (74, AppState persistence/normalization — phase 2), `src/lib/docx-export-validation.test.ts` (72, 2,038L — DOCX golden, phase 6), `src/lib/document-extraction.test.ts` (46 — Prompt Forge source extraction), `src/lib/share-content.test.ts` (23, 898L — share payload contract, phase 7), `src/lib/social/chat-logic.test.ts` (51) + `chat.test.ts` (29), `src/lib/theme-dom.test.ts` (65 — largely web theme mechanics; extract rules, drop DOM parts), `src/lib/onboarding-demos.test.ts` (36).

Weak/thin spots to flag: backup-v2 (7), module-schema (1), length-detail (1), flashcard-vector-pdf (3), reading-highlights (3), sync-conflict (4, though store-level conflict suite adds 8). No test files at all for several large routes (notes canvas interactions, chat route, settings, dashboard, study session) — route-inline behavior is the least covered, matching doc 05 §4.5.


## 4. Full catalog by domain


### Core learning: SRS / grading / shuffling / XP (phase 3) — 20 files, 309 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/lib/answers.test.ts` | 18 | 163 |  |
| `src/lib/deck-tool-navigation.test.ts` | 6 | 42 |  |
| `src/lib/gamification.test.ts` | 14 | 178 |  |
| `src/lib/gradebook.test.ts` | 7 | 326 |  |
| `src/lib/interactive.test.ts` | 15 | 147 |  |
| `src/lib/learning-paths.test.ts` | 21 | 565 |  |
| `src/lib/library-sort.test.ts` | 9 | 209 |  |
| `src/lib/merge-decks.test.ts` | 7 | 144 |  |
| `src/lib/qol-helpers.test.ts` | 13 | 96 |  |
| `src/lib/question-bank.test.ts` | 18 | 217 |  |
| `src/lib/question-display.test.ts` | 52 | 576 |  |
| `src/lib/quiz-grading-fixes.test.ts` | 12 | 173 | static-source |
| `src/lib/rounds.test.ts` | 18 | 258 |  |
| `src/lib/shuffle-audit.test.ts` | 12 | 146 | static-source |
| `src/lib/split-decks.test.ts` | 5 | 103 |  |
| `src/lib/srs.test.ts` | 49 | 560 |  |
| `src/lib/timetable-overlap.test.ts` | 5 | 45 |  |
| `src/lib/timetable-validation.test.ts` | 7 | 48 |  |
| `src/lib/timetable.test.ts` | 9 | 89 |  |
| `src/routes/_authenticated/library-study-ui.test.ts` | 12 | 129 |  |

### Courses / modules / content blocks (phase 4) — 21 files, 295 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/components/cheat-sheet/cheat-sheet-sheet.test.tsx` | 47 | 548 | render |
| `src/components/course-outline.test.tsx` | 2 | 184 | render |
| `src/components/module-markdown.test.tsx` | 17 | 394 | render,static-source |
| `src/components/reading-outline.test.tsx` | 7 | 106 | render |
| `src/lib/cheat-sheet-marketplace.test.ts` | 2 | 23 |  |
| `src/lib/cheat-sheet-prompt.test.ts` | 21 | 389 |  |
| `src/lib/cheat-sheets.test.ts` | 23 | 316 |  |
| `src/lib/content-blocks.test.ts` | 19 | 384 |  |
| `src/lib/course-prompt.test.ts` | 4 | 99 |  |
| `src/lib/courses.test.ts` | 25 | 428 | static-source |
| `src/lib/document-extraction.test.ts` | 46 | 668 |  |
| `src/lib/document-themes.test.ts` | 13 | 249 | static-source |
| `src/lib/math.test.ts` | 12 | 100 |  |
| `src/lib/module-actions.test.ts` | 2 | 100 |  |
| `src/lib/module-headings.test.ts` | 20 | 204 |  |
| `src/lib/module-prompt.test.ts` | 4 | 70 |  |
| `src/lib/module-schema.test.ts` | 1 | 22 |  |
| `src/lib/papers.test.ts` | 4 | 77 |  |
| `src/lib/reading-highlights.test.ts` | 3 | 61 |  |
| `src/routes/_authenticated/course-lesson-outline.test.tsx` | 14 | 154 | render,static-source |
| `src/routes/_authenticated/papers-sitting.test.ts` | 9 | 48 |  |

### Notebooks (phase 5) — 8 files, 80 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/lib/notes-bug-bash2.test.ts` | 10 | 231 |  |
| `src/lib/notes.test.ts` | 15 | 274 |  |
| `src/lib/notes/audio-recording.test.ts` | 9 | 75 | static-source |
| `src/lib/notes/audio.test.ts` | 12 | 96 |  |
| `src/lib/notes/part-b-audit.test.ts` | 15 | 322 |  |
| `src/lib/notes/pdf-import.test.ts` | 4 | 110 |  |
| `src/lib/notes/pdf.test.ts` | 7 | 43 |  |
| `src/lib/notes/render.test.ts` | 8 | 86 | static-source |

### Print / DOCX / PDF export (phase 6) — 31 files, 576 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/components/print/classic-revamp.test.tsx` | 27 | 524 | render |
| `src/components/print/course-activity.test.tsx` | 5 | 167 | render |
| `src/components/print/course-paper-audit.test.tsx` | 25 | 434 | render |
| `src/components/print/course-paper-measure.test.ts` | 9 | 93 |  |
| `src/components/print/course-practice-print.test.tsx` | 2 | 108 | render |
| `src/components/print/cover-title.test.tsx` | 14 | 150 |  |
| `src/components/print/deck-flashcards-multicard.test.tsx` | 72 | 1660 | render,static-source |
| `src/components/print/deck-flashcards.test.tsx` | 67 | 1009 | render,static-source |
| `src/components/print/font-size-dropdown.test.tsx` | 5 | 59 | render |
| `src/components/print/module-paper-audit.test.tsx` | 23 | 326 | render |
| `src/components/print/print-batch.test.tsx` | 34 | 679 | render,static-source |
| `src/components/print/print-margins-custom-paper.test.tsx` | 32 | 569 | render |
| `src/components/print/print-persistence.test.ts` | 3 | 140 |  |
| `src/lib/cheat-sheet-docx.test.ts` | 7 | 172 |  |
| `src/lib/deck-flashcards-docx.test.ts` | 6 | 190 |  |
| `src/lib/docx-export-bug-bash2.test.ts` | 2 | 18 |  |
| `src/lib/docx-export-validation.test.ts` | 72 | 2038 |  |
| `src/lib/docx-export.test.ts` | 12 | 538 |  |
| `src/lib/docx-math.test.ts` | 2 | 17 |  |
| `src/lib/docx-paper-design.test.ts` | 11 | 193 |  |
| `src/lib/exam-bulk.test.ts` | 9 | 126 |  |
| `src/lib/flashcard-sheet-layout.test.ts` | 22 | 393 |  |
| `src/lib/flashcard-vector-pdf.test.ts` | 3 | 63 |  |
| `src/lib/print-columns.test.ts` | 4 | 35 |  |
| `src/lib/print-measure-cache.test.ts` | 8 | 89 |  |
| `src/lib/print-options.test.ts` | 11 | 97 |  |
| `src/lib/print-parity.test.ts` | 7 | 183 |  |
| `src/lib/print-rasterize.test.ts` | 47 | 767 |  |
| `src/lib/print-theme.test.ts` | 15 | 288 | static-source |
| `src/routes/_authenticated/print-hub.test.ts` | 4 | 33 |  |
| `src/routes/_authenticated/print-sections-restructure.test.tsx` | 16 | 348 | render |

### Prompt Forge / onboarding (phase 6) — 9 files, 73 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/hooks/useSmartMode.test.ts` | 5 | 83 | static-source |
| `src/lib/length-detail.test.ts` | 1 | 13 |  |
| `src/lib/onboarding-demos.test.ts` | 36 | 407 |  |
| `src/lib/onboarding-resume.test.ts` | 6 | 76 |  |
| `src/lib/prompt.test.ts` | 3 | 39 |  |
| `src/lib/smart-mode.test.ts` | 2 | 43 |  |
| `src/lib/smart-prompt-builder.test.ts` | 3 | 127 |  |
| `src/routes/_authenticated/onboarding-return-to.test.ts` | 11 | 152 |  |
| `src/routes/_authenticated/onboarding-steps.test.ts` | 6 | 53 |  |

### Backup / import / sync / account guards (phases 2+7) — 36 files, 366 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/components/share/send-to-chat-dialog.test.ts` | 6 | 78 |  |
| `src/components/share/shared-resource-view.test.ts` | 9 | 107 | static-source |
| `src/lib/account-devices.test.ts` | 4 | 100 |  |
| `src/lib/auth-profile.test.ts` | 3 | 30 |  |
| `src/lib/backup-v2.test.ts` | 7 | 125 |  |
| `src/lib/bulk-import.test.ts` | 18 | 335 |  |
| `src/lib/cloud-account-switch-guard.test.ts` | 18 | 197 |  |
| `src/lib/cloud-account-switch.test.ts` | 13 | 171 |  |
| `src/lib/cloud-app-state.test.ts` | 24 | 405 |  |
| `src/lib/cloud-local-content.test.ts` | 8 | 175 |  |
| `src/lib/demo-session.test.ts` | 12 | 219 |  |
| `src/lib/import-detect.test.ts` | 8 | 56 |  |
| `src/lib/post-signin-redirect.test.ts` | 17 | 202 |  |
| `src/lib/sample-profile-bundle.test.ts` | 3 | 87 | static-source |
| `src/lib/sample-profile.test.ts` | 5 | 99 |  |
| `src/lib/schema.test.ts` | 19 | 291 |  |
| `src/lib/security-fixes.test.ts` | 7 | 77 |  |
| `src/lib/send-to-chat.test.ts` | 18 | 261 |  |
| `src/lib/share-content.test.ts` | 23 | 898 |  |
| `src/lib/share-links.test.ts` | 8 | 102 |  |
| `src/lib/share-url.test.ts` | 13 | 97 |  |
| `src/lib/shared-id-leak-audit.test.ts` | 4 | 51 | static-source |
| `src/lib/shared-view-tools.test.ts` | 18 | 80 |  |
| `src/lib/state-tab-sync.test.ts` | 14 | 243 |  |
| `src/lib/storage-health.test.ts` | 2 | 110 |  |
| `src/lib/storage-usage.test.ts` | 3 | 25 |  |
| `src/lib/storage.test.ts` | 4 | 105 |  |
| `src/lib/sync-conflict.test.ts` | 4 | 73 |  |
| `src/store/auth-navigation.test.ts` | 3 | 80 | render |
| `src/store/auth-redirect.test.ts` | 8 | 72 |  |
| `src/store/cloud-sync-apply.test.ts` | 13 | 267 |  |
| `src/store/cloud-sync-conflict.test.ts` | 8 | 183 |  |
| `src/store/cloud-sync-erase.test.ts` | 11 | 153 |  |
| `src/store/cloud-sync-identity.test.ts` | 12 | 248 |  |
| `src/store/cloud-sync-push.test.ts` | 13 | 285 |  |
| `src/store/cloud-sync-recovery.test.ts` | 6 | 138 |  |

### Social / chat / competition (phase 7) — 45 files, 660 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/components/social/chat-organize-ui.test.tsx` | 11 | 184 | render |
| `src/components/social/chat-presence-ui.test.tsx` | 7 | 55 | render |
| `src/components/social/chat-push-setup.test.tsx` | 2 | 68 | render |
| `src/components/social/chat-view.test.tsx` | 48 | 720 | render |
| `src/components/social/profile-card.test.tsx` | 6 | 110 | render |
| `src/components/social/profile-chip.test.tsx` | 3 | 51 | render |
| `src/components/social/public-library.test.tsx` | 7 | 238 | render |
| `src/components/social/streak-races.test.tsx` | 2 | 72 | render |
| `src/lib/friends-ui.test.ts` | 21 | 236 |  |
| `src/lib/social-helpers.test.ts` | 29 | 375 |  |
| `src/lib/social-onboarding.test.ts` | 20 | 212 |  |
| `src/lib/social-sync.test.ts` | 11 | 195 |  |
| `src/lib/social/chat-actions.test.tsx` | 28 | 440 | render |
| `src/lib/social/chat-attachments.test.ts` | 11 | 222 |  |
| `src/lib/social/chat-express.test.tsx` | 31 | 434 | render |
| `src/lib/social/chat-logic.test.ts` | 51 | 457 |  |
| `src/lib/social/chat-notifications.test.ts` | 13 | 222 |  |
| `src/lib/social/chat-organize.test.ts` | 28 | 381 |  |
| `src/lib/social/chat-presence.test.ts` | 19 | 360 |  |
| `src/lib/social/chat-receipts.test.ts` | 17 | 236 |  |
| `src/lib/social/chat-safety.test.ts` | 15 | 370 |  |
| `src/lib/social/chat.test.ts` | 29 | 545 |  |
| `src/lib/social/demo-social-stale-blob.test.ts` | 2 | 45 |  |
| `src/lib/social/demo-social.test.ts` | 23 | 425 |  |
| `src/lib/social/duel-scoring.test.ts` | 10 | 76 |  |
| `src/lib/social/duels.test.ts` | 12 | 461 |  |
| `src/lib/social/friends-offline.test.ts` | 4 | 213 |  |
| `src/lib/social/friendships.test.ts` | 12 | 363 |  |
| `src/lib/social/image-uploads.test.ts` | 11 | 126 |  |
| `src/lib/social/invite-codes.test.ts` | 11 | 80 |  |
| `src/lib/social/league-logic.test.ts` | 15 | 157 |  |
| `src/lib/social/leagues.test.ts` | 4 | 175 |  |
| `src/lib/social/library-logic.test.ts` | 21 | 283 |  |
| `src/lib/social/library.test.ts` | 8 | 112 |  |
| `src/lib/social/privacy-preferences.test.ts` | 11 | 146 |  |
| `src/lib/social/profile-customization.test.ts` | 11 | 158 |  |
| `src/lib/social/profiles.test.ts` | 3 | 46 |  |
| `src/lib/social/rivalry-seasons.test.ts` | 7 | 116 |  |
| `src/lib/social/room-logic.test.ts` | 18 | 214 |  |
| `src/lib/social/rooms.test.ts` | 4 | 244 |  |
| `src/lib/social/streak-race-logic.test.ts` | 12 | 147 |  |
| `src/lib/social/streak-races.test.ts` | 2 | 95 |  |
| `src/lib/social/study-room-logic.test.ts` | 30 | 294 |  |
| `src/lib/social/study-rooms.test.ts` | 8 | 270 |  |
| `src/lib/social/usernames.test.ts` | 12 | 63 |  |

### Store / persistence / device prefs (phases 1+2) — 6 files, 111 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/store/knowly-device-theme.test.ts` | 10 | 221 |  |
| `src/store/knowly-hydration.test.ts` | 3 | 42 |  |
| `src/store/knowly-normalize-93-97-98.test.ts` | 5 | 109 |  |
| `src/store/knowly-persistence.test.ts` | 74 | 1053 |  |
| `src/store/knowly-potato-mode.test.ts` | 13 | 205 |  |
| `src/store/knowly-tab-sync.test.ts` | 6 | 67 |  |

### Components / UI shell — 24 files, 127 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/components/app-install.test.tsx` | 7 | 69 | render |
| `src/components/app-page.test.tsx` | 4 | 124 | render,static-source |
| `src/components/app-shell-a11y.test.ts` | 2 | 25 | static-source |
| `src/components/app-shell-docked-sidebar.test.ts` | 6 | 71 | static-source |
| `src/components/app-shell-full-bleed.test.ts` | 3 | 50 | static-source |
| `src/components/app-shell-mobile-nav.test.ts` | 11 | 85 | static-source |
| `src/components/app-shell-popup.test.tsx` | 2 | 107 | render |
| `src/components/blocks/content-block-editor.test.tsx` | 2 | 46 | render |
| `src/components/blocks/content-block-view.test.tsx` | 8 | 116 | render |
| `src/components/command-palette.test.ts` | 5 | 78 |  |
| `src/components/confirm-dialog.test.ts` | 4 | 41 | static-source |
| `src/components/dashboard/launcher.test.tsx` | 5 | 101 | render |
| `src/components/dashboard/study-heatmap.test.ts` | 6 | 103 | render |
| `src/components/font-size-stepper.test.tsx` | 5 | 63 | render |
| `src/components/live/live-room-logic.test.ts` | 14 | 244 |  |
| `src/components/login-feature-showcase.test.tsx` | 6 | 72 | render |
| `src/components/popout-button.test.tsx` | 4 | 75 | render |
| `src/components/right-rail.test.ts` | 4 | 37 |  |
| `src/components/source-file-upload.test.ts` | 10 | 298 | static-source |
| `src/components/srs/pause-card-button.test.ts` | 2 | 25 |  |
| `src/components/ui/button.test.tsx` | 5 | 53 | render |
| `src/components/ui/icon-swap.test.tsx` | 2 | 31 | render |
| `src/components/ui/phase0-primitives.test.tsx` | 6 | 79 | render |
| `src/components/ui/sheet.test.tsx` | 4 | 53 | render |

### Routes (mixed) — 1 files, 11 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/routes/index.test.ts` | 11 | 109 | static-source |

### Platform / shell / misc (phase 1 or drop) — 30 files, 341 declarations

| Test file | Tests | Lines | Kind |
|---|---:|---:|---|
| `src/ci-drafts.test.ts` | 5 | 71 | static-source |
| `src/desktop/tauri-config.test.ts` | 2 | 27 | static-source |
| `src/env-example.test.ts` | 5 | 66 | static-source |
| `src/integrations/supabase/client.test.ts` | 2 | 36 |  |
| `src/lib/android-version.test.ts` | 4 | 35 |  |
| `src/lib/app-status.test.ts` | 7 | 73 |  |
| `src/lib/back-navigation.test.ts` | 2 | 18 |  |
| `src/lib/bug-bash2.test.ts` | 14 | 201 |  |
| `src/lib/chromium109-color-mix.test.ts` | 28 | 396 |  |
| `src/lib/dark-mode-static.test.ts` | 19 | 235 | static-source |
| `src/lib/dark-mode-sweep.test.ts` | 8 | 91 | static-source |
| `src/lib/dashboard-content.test.ts` | 17 | 278 | static-source |
| `src/lib/dashboard-launcher.test.ts` | 24 | 441 |  |
| `src/lib/dashboard-layout.test.ts` | 21 | 218 |  |
| `src/lib/defaults.test.ts` | 6 | 69 |  |
| `src/lib/desktop-zoom.test.ts` | 7 | 150 |  |
| `src/lib/download-or-share.test.ts` | 12 | 148 |  |
| `src/lib/error-home.test.ts` | 6 | 48 |  |
| `src/lib/full-bleed.test.ts` | 4 | 30 |  |
| `src/lib/id.test.ts` | 3 | 17 |  |
| `src/lib/keyboard-ownership.test.ts` | 4 | 34 |  |
| `src/lib/mobile-layout.test.ts` | 14 | 156 | static-source |
| `src/lib/navigation.test.ts` | 12 | 200 |  |
| `src/lib/popout.test.ts` | 15 | 204 |  |
| `src/lib/production-readiness.test.ts` | 15 | 161 | static-source |
| `src/lib/reduced-motion.test.ts` | 3 | 35 |  |
| `src/lib/service-worker-update.test.ts` | 8 | 153 |  |
| `src/lib/sidebar-preferences.test.ts` | 6 | 87 |  |
| `src/lib/theme-dom.test.ts` | 65 | 881 |  |
| `src/pwa/sw-precache.test.ts` | 3 | 109 | static-source |

## 5. Extraction guidance (spec §14.1–14.2)

1. Extract fixtures, don't transliterate: run TS functions over recorded inputs, save JSON input/output pairs, assert the same pairs in XCTest. Priority order follows phases: persistence/backup/schema (2) → SRS/grading/shuffle/XP/paths (3) → content blocks/courses (4) → notebook geometry (5) → print/DOCX (6) → sync/social guards (7).
2. Determinism: pin clocks/seeds in fixtures (SRS due dates, shuffle order, streak day boundaries, league weeks). Suites that mock Date/random in TS must export the mocked values with the fixture.
3. Render/static suites (~40 render + 36 static-source, overlapping) convert to acceptance criteria and design rules; they should not block domain porting.
4. Re-catalog after PR #92 lands on the audited baseline: mobile-layout/app-shell suites will change, and counts here will drift.
