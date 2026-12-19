# Phase 4 — Courses and modules (spec §15)

Local-first; no backend touched. Bound Edition + homepage accents
(dot grid, coral/grape, hard offset shadows, sticker cards, mono
counts) and Knowly fonts on every Phase 4 screen. Navigation Option C:
course contents is a toolbar button + sheet, never a second bar.
Library is exactly three collections (Deck Library / Modules /
Courses), now all real. More sheet gains Cheat Sheets under Study.

## Block types (verified from web source)

17 total (`types.ts` CourseBlockType): 7 base — `markdown`, `callout`,
`example`, `image`, `checkpoint`, `divider`, `activity` — plus the 10
structured `CONTENT_BLOCK_TYPES` from `content-blocks.ts`: `timeline`,
`worked-problem`, `comparison-table`, `flowchart`, `chart`,
`reading-passage`, `vocabulary`, `formula`, `mind-map`, `scenario`.
All 17 are in the data model and have renderers; unknown future types
keep their payload and render a labelled fallback (never dropped).
Structured defaults, required-field validation, import narrowing
(`buildContentData`: comparison rows pad, chart questions drop line
ranges) and activity deck-id-in-`markdown` are ported from
`content-blocks.ts`.

## What shipped

- **Course list/detail/editor, real persistence** over Phase 2 payload
  repositories (unknown web fields preserved). Search, favorites,
  duplicate/delete, goals, sources, continue-next-lesson, module/lesson
  tree with status, module quizzes + final exam entry, contents sheet.
  Editor edits metadata, adds modules/lessons, edits lesson blocks.
- **Lesson reader**: all blocks, checkpoint questions inline (Phase 3
  presentation, answers shuffled; correct → SRS `good`, wrong →
  `again`, question stats — web `recordCourseQuestion`), unplaced
  lesson questions under "Check yourself", prev/next, mark complete,
  per-lesson notes, per-block bookmarks, highlights.
- **Assessments**: module quiz + final exam runner, shuffled, optional
  timer with auto-submit, results with pass/fail vs `passingScore`,
  per-question review; results appended capped at 20 per assessment
  (web cap), question stats fed back.
- **Progress**: `courseProgress`/`moduleProgress` in the AppState
  residual under exact web keys. Read fraction buckets to 5% steps,
  only grows, auto-completes at 0.9 (web `READ_COMPLETE_THRESHOLD`);
  course percent is reading credit (completed = 1, in-progress =
  fraction), ported from `courseStats`. Residual writes overlay only
  Phase 4 keys on a fresh read (LearningStore mirrors for Phase 3
  keys), so neither store clobbers the other.
- **Standalone modules**: list/reader/editor, difficulty 1–3, goals,
  blocks, checkpoint + unplaced questions with `questionStats`
  (`lastAnsweredAt` shape), notes, progress, highlights.
- **Markdown**: native parser/renderer (headings, paragraphs, lists +
  task items, blockquotes, fenced code, GFM tables, thematic breaks,
  emphasis/strong/strikethrough/code/links/images). Single newlines
  are line breaks (web `remarkLineBreaks`, incl. edge-break trimming;
  code/math keep literal newlines). Raw HTML is stripped to text,
  never executed. URL policy is an exact port of web
  `markdownUrlTransform`: links https/mailto/tel/anchor/relative only
  (http dropped; backslash/whitespace/control rejected;
  protocol-relative rejected); images relative/blob/raster-`data:`
  only — **external images are blocked** and degrade to alt text,
  exactly like web. Blocked links degrade to plain text.
- **LaTeX/math — approach chosen**: web uses KaTeX (`trust:false`,
  `maxSize 20`, `maxExpand 500`). iOS 16 has no KaTeX; a WebView/JS
  engine would break the native/offline/A10 constraints and no
  zero-cost SPM math package was adopted (licence/size/CI-fetch risk).
  Native `LatexText` typesets the school-math subset Prompt Forge
  emits — fractions, roots, powers/indices (Unicode super/subscripts),
  Greek, operators, functions, binomials, `\text{}` — deterministically
  and offline, with an expansion cap mirroring `maxExpand`. Unknown
  commands degrade to their name (never silently dropped); the
  original LaTeX is the accessibility label. This is **not** KaTeX
  parity for exotic constructs (matrices render as spaced rows);
  disclosed, not faked. Delimiters match web `math.ts`:
  `$$…$$`/`\[…\]` display, `$…$`/`\(…\)` inline, `\$` literal,
  unterminated openers literal, currency guard (`$5 or $6` is not math).
- **Structured blocks**: timeline rail; worked problem with hint +
  step-by-step reveal + answer; comparison table with per-cell
  hide/reveal + Reveal all; flowchart as ordered step cards (decision
  outlined grape, branch text; VoiceOver reads as steps); chart
  bar/line/pie via Swift Charts (iOS 16) with data-table alternative
  and embedded choice questions; reading passage with line numbers,
  line-range highlighting for its questions, highlights toggle;
  vocabulary tap-to-reveal; formula with variable legend; mind map
  centre + collapsible branches; scenario choose → outcome + verdict.
  Embedded choice options shuffle per presentation.
- **Highlights**: `readingHighlights` residual, exact web anchoring
  (80-char prefix/suffix, normalized text, context-score locate with
  offset tiebreak). Course location id is `lessonId/blockId`, module
  location id is the block id. Rendered as marked spans; block
  `highlightedText` phrases also mark. Capture is by exact phrase
  entry (see deviations).
- **Cheat sheets**: list (paper cards), editor (title/subject/colour
  from the shared NOTE_COLORS palette, sections/points with web caps
  20 sections × 15 points enforced in the editor), themed light-paper
  preview in both modes (Coral/Grape/Ink paper themes), page-budget
  warning (`cheatSheetExceedsPageBudget`). Points render inline
  Markdown (`**bold**`).
- **Import builders**: course/module JSON paste-import using the
  Phase 2 validators plus block-level validation, then web build
  semantics (`validateCourseJson`/`validateModuleJson`): wrapped-layer
  unwrap, generated ids, defaults (emoji 📘, subject General, module
  difficulty 2/15 min), unsafe colours dropped, canonical question
  answers, warnings (outline-only, activity relink, no goals) capped
  at 20. Invalid input never touches the library.
- **Fixtures**: trimmed real CSanSci science course JSON (workspace
  `csansci-prep/courses/science.json`, first module, capped) imports
  and renders in golden tests.

## Golden tests

`KnowlyTests/Phase4GoldenTests.swift` — 17 block types + defaults
validate, block validation wording, content narrowing, single-line
breaks, Markdown structures, HTML stripping, URL policy table
(web cases), math delimiters/currency guard, LaTeX Unicode cases,
read-fraction bucketing/threshold, `courseStats` reading credit,
highlight anchor/locate, course/module import builders + rejection,
CSanSci fixture import, cheat-sheet budget, Core Data persistence
round-trip (course/module/cheat sheet/progress/highlight + Phase 3
residual coexistence + backup snapshot counts), assessment recording
pass + 20-cap.

## Disclosed deviations / gaps

- **Read fraction source**: native scroll geometry is not yet wired;
  fraction grows via dwell (≥3 s in the reader records 0.5, web
  `SHORT_CONTENT_DWELL_MS` analogue) and Mark complete (1.0). The
  bucket/threshold/only-grows rules are exact; precise scroll fraction
  lands with device validation. Disclosed, not faked as scroll tracking.
- **Highlight capture**: exact-phrase entry instead of native text
  selection over rendered Markdown (SwiftUI `Text` selection does not
  expose ranges on iOS 16). Anchoring/locating/rendering are exact.
- **Relative images**: allowed by policy but have no native same-site
  file store yet, so they degrade to alt text like blocked externals.
  Raster `data:` images render. Image upload/hosting is Phase 5/6 media.
- **LaTeX**: Unicode typesetting, not KaTeX (see above).
- **Block editor**: structured content edited as validated JSON in the
  exact stored shape (errors shown, nothing silently dropped) rather
  than per-field forms for all 10 types. Markdown blocks get a live
  preview. Per-field structured editors are a follow-up.
- **XP**: checkpoint/assessment answers record stats/SRS only; XP
  accounting is Phase 6, not faked.
- **Print/share**: cheat-sheet/course/module print + PDF is Phase 6;
  the paper preview is the Phase 4 surface.
- **Demo seed**: `-knowly-seed-phase4` seeds a labelled demo
  course/module/cheat sheet (lesson contains all 17 block types) only
  when all three collections are empty (CI screenshots).
- Physical iPhone 8 Plus / iOS 16 validation remains outstanding;
  CI simulator (iOS 18.6) ≠ device validation.

## Stubbed / not in Phase 4

Notebooks/media (P5), Prompt Forge/print/XP/analytics (P6),
Supabase/auth/sync/social (P7). Landing/sign-in remain labelled drafts.
