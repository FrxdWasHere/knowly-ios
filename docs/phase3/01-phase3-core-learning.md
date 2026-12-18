# Phase 3 — Core learning (spec §15)

Local-first; no backend touched. Bound Edition + homepage accents
(dot grid, coral/grape, hard offset shadows, sticker cards, mono
counts) and Knowly fonts on every Phase 3 screen; dense study screens
stay calm. Navigation Option C unchanged; Review tab badge is now the
real Daily Review queue size.

## What shipped
- **Deck library + editor, real persistence.** Decks/questions are
  payload-preserving (Phase 2 contract): typed models edit known keys,
  unknown web fields survive. Create/edit/duplicate/delete/favorite,
  search, favorites filter, sort (recent/name/added/most due).
  `saveDeck` re-syncs extracted QuestionEntity rows; delete cascades.
  Modules/Courses segments remain labelled Phase 4 drafts (exactly
  three collections).
- **All nine question types**, exact raw values (`flashcard`,
  `multiple-choice`, `multiple-select`, `true-false`, `fill-blank`,
  `short-answer`, `ordering`, `matching`, `word-bank`), editor with
  per-type fields + validation, raw value shown in mono caption.
- **Grading port** of web `answers.ts` + `interactive.ts`: separators
  ` | ` / ` => `, multiple-select JSON array, `___` blanks, normalize
  (punctuation strip), similarity thresholds fill-blank 0.8 /
  short-answer 0.55, flashcard fail-closed, tutor feedback selection.
- **Shuffling everywhere** (Fred rule): options, ordering items, both
  matching columns independently, word-bank pool, true/false order.
  Seeded per presentation (stable through re-render/rotation).
- **Study sessions**: full-screen, check/flip, hint, explanation,
  Again/Hard/Good/Easy grade bar with interval previews, bookmark /
  note / suspend from the card menu, Again re-queues once and the
  retry is not re-graded (`capRetryGrade`), summary with grade counts
  and new-leech callout, exit keeps grades given.
- **SRS port** of web `srs.ts`: ease 2.5 clamp 1.3–3.0, grade deltas
  −0.2/−0.15/0/+0.12, learning step, easy bonus, interval modifier,
  max interval, config clamping (#27), stages, deck stats, forecast
  (with cap carry-over), weakness, `gradeFromOutcome` (#28),
  `amendSrsGrade` (#125), leech threshold 3, suspended excluded
  everywhere except the leech list.
- **Daily Review**: overdue reviews first (uncapped), then new cards
  to the daily cap (default 20, 0–100, editable in Review, persisted
  in `settings.srs`), deferred count disclosed, deck scope, 7-day
  forecast chart.
- **Bookmarks / notes / suspended** per card, in deck payload exactly
  as web (`bookmarks`, `notes`, `suspended`).
- **Weak Spots** (weakest first, limit 60), **Leech Manager**
  (suspend/unsuspend/edit, suspend-all, suspended section),
  **leech drill** (weakest 5).
- **Cram Mode**: deck scope, counts 10/20/50/100/all, orders
  shuffled/weakest/unseen, suspended excluded, never writes SRS dates.
- **Learning Paths**: auto concept-stage builder (General last,
  suspended excluded), stage unlock chain, practice per stage,
  answer application (attempts/mastery/reinforcement), mastery %,
  audit (uncovered/dangling/duplicate-across-stages), regenerate/remove.
  Stored in `deck.learningPath` in the exact web shape.
- **Quiz**: setup (count, time limit, type filter), shuffled pool,
  prev/next/flag/question grid, timer with VoiceOver announcements at
  10/5/1 min + 30 s and auto-submit, **saved resume** (every answer
  change persisted to `savedQuizSessions`; resume restores givens,
  flags, index, remaining time), results (score, %, time, per-type
  breakdown, review list with your/correct answer + explanation),
  retry-incorrect amends the original `again`. Results append to
  `quizResults` in the AppState residual.
- **Home dashboard** hero/continue/weak spots wired to real data.

## Golden tests
`KnowlyTests/Phase3GoldenTests.swift` — expected values captured from
web `srs.ts`/`answers.ts`/`interactive.ts`/`cram.tsx` behavior:
first-grade intervals/ease, growth, clamps, config clamping, Daily
Review ordering + cap, suspended/weak/leech collection, forecast cap,
outcome mapping, retry cap, amend, grading for all nine types,
shuffle permutations + matching independence + stability, cram queue,
learning-path progress/audit/round-trip, and a Core Data persistence
round-trip (deck + bookmark/note + SRS + cap + saved quiz + snapshot).

## Phase 2 carry-over fix
Phase 2 CI unit tests were 27/29: both failures were round-trip
`pageIds` diffs from the web sample seed (`nb-math` lists
`[pg-math-1, pg-math-2]`, only `pg-math-1` exists; native Option A
drops the dangling id). Fixed here as recommended: harness now filters
dangling seed pageIds before `buildBackupBundle`, A2 fixtures
regenerated with that repair (manifest `byteSize` recomputed with web
semantics), Class B derived fixtures regenerated from the repaired
F-01a parent, manifest hashes + provenance note updated
(`Fixtures/README.md`, manifest `notes`). CodeRabbit never reviewed
Phase 2 (skipped, not clean); review triggered on this PR and any
Phase 2 findings dispositioned here. Deviations D-POTATO-1 (stripping
implemented, Fred formal approval pending), D-PREVIEW-1 and
D-STRICT-1 remain as documented in docs/phase2/.

## Disclosed deviations / gaps
- **Saved-quiz extras**: native resume stores `flaggedQuestionIds`,
  `givens`, `remainingMs` as extra keys inside each saved session.
  Web ignores unknown keys; the web-shaped fields are exact.
- **Quiz SRS timing**: web grades each answer as it is given (instant
  feedback flow); native quiz has no instant feedback, so SRS grades
  apply at submit for answered questions (skips untouched, same
  `gradeFromOutcome` mapping, retry-incorrect still amends).
- **XP**: quiz results record `xpEarned: 0`; gamification/XP/streak
  accounting is Phase 6 (dashboard/progress), not faked here.
- **Learning Path planner**: auto builder only. Web smart/manual/
  imported planning, prompt building and repair flows are not ported;
  imported paths render, progress and audit correctly.
- **Exam readiness** (`examReadiness`, feature 128) not ported; it is
  a planning view, scheduled with Phase 6 analytics.
- **Demo seed**: `-knowly-seed-phase3` launch argument seeds a
  labelled demo deck only when the library is empty (CI screenshots).
  Never triggered in normal use.
- Physical iPhone 8 Plus / iOS 16 validation remains outstanding;
  CI simulator (iOS 18.6) ≠ device validation.

## Stubbed / not in Phase 3
Course/module readers+editors (P4), notebooks/media (P5), Prompt
Forge/print/XP/analytics (P6), Supabase/auth/sync/social (P7).
Landing/sign-in remain labelled drafts.
