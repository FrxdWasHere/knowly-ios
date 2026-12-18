# Phase 6 — Productivity, print and export

Stacked on Phase 5 (`phase5-notebooks-media`). Spec §15 Phase 6;
UI draft §§2.13–2.15, 2.17, 2.18. **Not merged — Fred merges.**

## Shipped

- **Dashboard (Home)** — real level/XP/streak/daily-goal hero, due
  queue, next timetable class, continue studying, courses, weak
  spots, shortcuts to Progress/Focus/Journal/Prompt Forge/Print.
- **XP / levels / streaks / achievements** — direct port of web
  `gamification.ts` (level curve `round(100·n^1.35)`, combo
  multipliers 1/1.5/2/2.5/3, `xpForAnswer`, `xpForReviewGrade`
  #29, 12 achievements verbatim) and the `recordSession` fold
  (streak same-day/yesterday/gap, nightOwl <4, earlyBird 4–7,
  studyDays, conceptStats, history cap 200, results cap 50).
  Quiz submit now writes real `xpEarned` (combo replay, honoring
  `settings.xpEnabled` + quiz config) instead of Phase 3's 0;
  study/cram sessions record on finish. Golden tests port the web
  suite's expectations.
- **Phase 3 backfill, honestly** — if `progress` is empty but
  Phase 3 results/history exist, totals are rebuilt once on first
  Phase 6 load: XP replayed from stored answer records with the
  web formula, studyDays/streak from history dates. The Progress
  screen says so. Stored results are not rewritten.
- **Analytics** — 7/30/90-day cards/accuracy/time Swift Charts
  (iOS 16 marks), quiz grade mix, data-table toggle. **Achievements**
  grid, **study history** grouped by day.
- **Focus Timer** — web pomodoro (focus/short/long, rounds before
  long break), end-date based, keep-screen-on, notify permission
  asked only on toggle, optional deck link. Web records no
  XP/history for focus, so native doesn't either (draft A42).
- **Journal and mood** — web shape exactly: moods
  `great/good/okay/rough` (the draft's five-step scale is not the
  web shape; web wins for backup round-trip), title/body/tags,
  search + mood filter, mood trend, edit/delete.
- **Timetable** — web `timetable.ts` ported (Monday-first, HH:MM,
  overlap guard with back-to-back allowed, now/next with week
  wrap, weekly hours), day selector, add/edit/delete. Stand-alone,
  no calendar integration.
- **Goals** — web goals page: daily question goal (presets
  5/10/20/30/50/100 + stepper), streak, 12-week heat calendar
  (`heatLevel` ported). There are no custom goal objects on web;
  none were invented.
- **Gradebook** — web `gradebook.ts` ported: question-weighted
  per-deck accuracy, recent-3 trend, mastery, pass mark from the
  latest result (default 70), subject rollups including course
  assessment attempts, weakest concepts (≥3 attempts), drag
  summary. Computed from existing data; no manual grade entry
  exists on web and none was invented (draft differed).
- **Question bank** — every question across decks, search,
  type/state filters (bookmarked/suspended/leech/has note), tap
  opens the editor. **Bookmarks hub** — starred cards + notes
  across decks, remove/edit/delete (web bookmarks page).
- **Settings complete** — appearance (account theme + device
  override that imports/sync never change; device value wins),
  Potato Mode (device-only, never backed up), accessibility
  status rows + Open iOS Settings + in-app switches, study
  configuration (new cards/day, leech threshold read-only, daily
  goal, XP/popups/hints/explanations/shuffle/auto-reveal/timer
  multiplier), profile fields, backup/restore entry, about +
  font licenses. Unknown web settings fields round-trip verbatim.
- **Restore points UI** — list/create/restore/delete over
  `localContent.restorePoints` (web shape); restore goes through
  the backup-v2 apply path so a recovery backup is saved first
  and the replace is transactional. Retention: newest 10.
- **Prompt Forge** — deck/course/module describe → copy/share
  prompt → paste/file JSON → strict validation (Phase 2 schema
  validators, per-field errors, "Nothing has been imported") →
  import. Schema/rule blocks ported verbatim from web
  `prompt.ts`; saved prompt templates (`templates` residual).
  The app contains no AI service.
- **Bulk import** — up to 100 files, 50 MB/file, 200 MB total,
  read one at a time; auto-detect deck/questions/course/module/
  cheat-sheet/notebook; exact duplicates (cyrb53 fingerprint,
  web port) skipped; library backups refused with directions;
  determinate progress, Cancel stops after the current file,
  partial success kept, imported/skipped/failed/invalid summary,
  copyable error report. Fresh ids on every copy.
- **Print Studio** — flashcard sheets (1/2/4/6/8/9/12/16 per
  page, duplex long-edge mirroring, separate pages, side-by-side,
  cut guides), exam (name/date, shuffled options, answer key),
  cheat sheet, course, module. Paper A4/Letter/A5/Legal (web
  `PAPER_MM`), landscape, margins, font size. **Papers always
  light** in preview and export, both app modes.
- **PDF export** — vector text via `UIGraphicsPDFRenderer`
  (selectable/searchable, never rasterized), page-by-page
  progress with cancel, share sheet, system print dialog.
- **DOCX export** — real Office Open XML (stored-zip writer with
  CRC-32, no dependency): headings/paragraphs/questions/answer
  key; flashcards as a front|back table. Share sheet.

## Deviations / stubs

- Prompt builders do not embed web's full worked `SAMPLE_*_JSON`
  documents or length-budget/learning-path instruction blocks;
  the schema text (the validator's contract) is verbatim. Deck
  import generates a learning path when the JSON carries none.
- Question bank keeps suspended cards visible only under the
  explicit Suspended filter (web drops them entirely) so the
  paused state is manageable; they are never in the default bank.
- Print flattening is text-first: structured blocks render their
  essential text (formula LaTeX source, vocabulary, timeline,
  tables, worked problems); media blocks print caption/alt, not
  raster data, keeping the PDF vector. Full web print themes /
  cover designs / multi-paper batch are not ported.
- DOCX is a clean structured document, not web's themed
  paper-design DOCX.
- Settings font-scale/density/high-contrast/colorblind switches
  persist and round-trip; full visual application of density and
  palettes across every screen is Phase 8 polish. Theme, Potato,
  reduce-motion and Dynamic Type (system) apply now.
- Account deletion / social privacy: Phase 7 (no accounts yet —
  stated in Settings, not faked).
- Focus sound is a system sound, not web's WebAudio beep.

## Verification

- Phase6GoldenTests: gamification (web suite), streak fold,
  timetable, goals heat, question bank, gradebook, prompt
  builders, bulk classify/duplicates/cancel-partial, print paper
  geometry, duplex mirroring, cut guides, pagination, DOCX zip +
  CRC, vector PDF header.
- `phase6-*` simulator screenshots in CI (labelled demo seed via
  `-knowly-seed-phase6`). Simulator ≠ iPhone 8 Plus / iOS 16
  device validation — still outstanding (docs/phase1/04).
- Self-audit done (frontend/a11y/PDF/code-review pass by author);
  **formal specialist-hire review still owed** before merge, per
  standing rule. CodeRabbit: hourly gate — skipped/pending is
  not clean.
