# 01 — AppState field-by-field mapping (Knowly Native iOS, Phase 0 chunk A)

Baseline: source tree `~/workspace/work/pr90/repo` (5.3.0, main 6383465 + PR93 fixes, missing only PR92 mobile UI), spec §§6–8.
Scope: every interface/type reachable from `AppState` in `src/lib/types.ts`, plus the modules it imports by reference
(`srs.ts`, `cheat-sheets.ts`, `labels.ts`, `papers.ts`, `timetable.ts`, `dashboard-layout.ts`, `exam-print.ts` via papers/settings,
`print-options.ts` via ExamOptions), plus the two adjacent persistence envelopes that carry AppState
(restore points / cloud local content, backup-v2). No native code — types and storage proposals only.

**Counts: 77 interfaces/inline structs (60 named + 17 inline), 581 fields
(410 in types.ts interfaces, 115 in reachable/adjacent modules, 56 inline-struct fields).**
Enum/union catalogue in §3. Notebook schema is doc 02.

## 1. Conventions for every table below

| Topic | Rule |
|---|---|
| IDs | All ids are `string`, **not** UUIDs (formats vary: `pg_…`, `nb_…`, `sc_…`, `el_…`, deck/question ids from `createId`). Native: `String` attribute, unique constraint per entity, keep verbatim on import — **except notebook children**: wire IDs preserved verbatim, but identity is owner-scoped via Core Data uniqueness constraints over **stored attributes** — `(notebookId, wireId)` for sections, `(pageId, wireId)` for elements, with the owner ID stored as an attribute on the child (Core Data constraints cover attributes, not relationships) — or a separate internal ID with wire ID stored as an attribute; **no global unique constraint on section/element wire IDs** (bundle import re-ids notebook/pages but keeps section/element IDs, so importing the same bundle twice would collide — doc 02 §5). Do not convert to `UUID`. |
| Timestamps | TS `number` = epoch **milliseconds**. Native domain type `Date`; Core Data `Date` attribute; wire/backup/cloud export must re-emit integer epoch-ms. Fields named `*At`, `due`, `lastReviewed`, `lastSeen`, `date` (SessionSummary), `takenAt`, `exportedAt`. |
| TS `number` ambiguity | Int vs Double is **not** in the type. Tables assign Int to counts/durations/ms and Double to fractions/percentages/ease/interval. Percentages and `interval` may hold fractional values in the wild — decode tolerantly (Double) even where Int is proposed, or round-trip breaks. |
| Optionality | `Opt? = yes` means `field?:` — key may be **absent** in JSON. Distinct from `\| null` (key present, null value: `Progress.lastStudyDay`, `Settings.avatarImage/wallpaper`, `QuizConfig` timers). Native Codable must distinguish absent vs null on export for byte-stable round-trip where it matters (timers, avatar). |
| Ordering | Every array's order is meaningful (authored/display order). Core Data relationships are unordered → every ordered relationship needs an explicit `sortIndex: Int` on the child (or an ordered-relationship + repair pass; sortIndex is safer for sync merge). |
| Transformable | Means a Codable struct stored as JSON `Data` (Binary Data attribute, allows external storage for large payloads). Chosen for snapshots, config structs, and small nested value types that are never queried by field. Risk: not queryable/indexable, schema evolution inside the blob needs its own versioning. |
| Unknown fields | TS objects may carry extra keys from newer/older builds; `normalizeState` repairs known fields and drops/rebuilds the rest (`src/store/knowly.tsx:309ff`). Native import must do the same repair, not strict-decode-fail. |
| Sync/backup codes | **C** = cloud account snapshot (`captureSnapshot`, `src/store/cloud-sync.tsx:275-309`); **B2** = backup-v2 bundle `state` (`src/lib/backup-v2.ts:54-66`); **v1** = legacy raw-state export (`exportState`, `src/store/knowly.tsx:3360-3370`). Default for AppState fields is `C+B2+v1`; exceptions are spelled out per-field (Settings). |

## 2. Serialization boundaries (where AppState actually goes)

| Boundary | Shape | Stripping / transformation | Source |
|---|---|---|---|
| Local autosave blob | Whole AppState JSON, IndexedDB key `studyforge.state.v1` (+ `.corrupt` quarantine), localStorage fallback | `potatoMode` removed; `wallpaper: null`, `avatarImage: null` (both live in their own IndexedDB stores). Exception: if the device-key write for Potato could not be verified, potatoMode is retained in this device-local blob only. | `knowly.tsx:113,121,1470-1492` |
| Cloud snapshot (C) | `Partial<AppState> & Partial<CloudLocalContent> & {notes}`, gzip+chunked over 10 MiB/row, 256 MiB raw ceiling | Only `potatoMode` stripped (top-level **and** inside every restore point). Avatar/wallpaper data URLs **do** travel (in-memory values). `developerMode`, `profileSyncPending` travel. | `cloud-sync.tsx:275-309`, `cloud-app-state.ts:12-42` |
| Backup-v2 (B2) | `{kind:"knowly-backup", version:2, manifest, state, notes, localContent, avatar, wallpaper}` | ⚠ Caller passes **raw in-memory state** (`settings.tsx:645`), so `state.settings.potatoMode/avatarImage/wallpaper` are present inside `state` **in addition to** top-level `avatar`/`wallpaper`. Potato is ignored on import (`importState` forces device value), so this is duplication/leak-of-device-pref into the file, not a behaviour bug — stripping inside `state` and keeping only top-level media is the **proposed deviation D-POTATO-1/D-MEDIA-1, pending Fred's approval** (followup/03 §8; byte-parity is the fallback if rejected), not an adopted requirement. | `backup-v2.ts:54-66,97-115`, `settings.tsx:645` |
| Legacy v1 export | Raw AppState JSON | `potatoMode` removed, `avatarImage: null`; **`wallpaper` is NOT nulled** (asymmetry vs avatar). Importing a v1 file therefore restores wallpaper but clears avatar. | `knowly.tsx:3356-3370` |
| Restore points | `RestorePoint[]` in localStorage `studyforge.snapshots.v1`; also inside C and B2 `localContent` | `potatoMode` stripped on create and on cloud/backup transit; avatar/wallpaper inside `data.settings` are whatever the snapshot captured. | `cloud-local-content.ts:6-45`, `snapshots.tsx:73,110` |
| Module print pages | `Record<moduleId, string[]>` under `knowly.module-print-pages.v1.*`; inside C/B2 `localContent` | Not part of AppState; adjacent content that must migrate with it. | `cloud-local-content.ts:4,15-25` |
| Course print options | `CoursePrintOptions` in localStorage `knowly.course-print.v1` | **Not** in AppState, **not** in C/B2 (device-local print prefs). Excluded from tables; native = device pref. Its nested types (PaperSizeId etc.) still appear via ExamOptions. | `print-options.ts:96-173` |

### 2.1 Potato Mode (device-local, mirrored)

`Settings.potatoMode` is a mirror, not account data: truth lives in localStorage `knowly.potato-mode.v1`
(`theme-dom.ts:159`), the store forces the device value onto every state transition (cloud apply, account switch,
demo import, restore, reset, sign-out leaves it standing), and `withoutDeviceLocalSettings` removes the key entirely
(not `false`) at every serialization boundary (`knowly.tsx:126-177,1892-1906,3239-3245`). One-time adoption from the
old blob happens only for this device's own storage, never for imported/cloud state (`knowly.tsx:179-228`).
**Native:** `UserDefaults` device pref, never in Core Data account store; keeping it out of C/B2/v1 export is the **proposed deviation D-POTATO-1/D-MEDIA-1 pending Fred's approval** (followup/03 §8; the device-local pref itself is the standing rule — the wire-format deviation is what awaits his ruling), not yet adopted; on import ignore any
`potatoMode` key present (old backups, current B2 files). Survives sign-out/account switch/demo.

### 2.2 Theme (split device/account — different from Potato)

`Settings.theme` **is** the account value and serializes into blob/C/B2/v1. The device choice lives separately in
`knowly.theme-mode.v1` (`theme-dom.ts:33`) and wins for display via `effectiveThemeMode(settings)`; it is deliberately
**not** mirrored into `settings.theme` (mirroring dirtied the account snapshot and overwrote the account theme —
PR #78). An explicit user choice writes both places; an imported theme lands only in `settings.theme` (fallback for a
never-chosen device) and never becomes a device choice; one-time adoption is sealed by `knowly.theme-mode.migrated.v1`.
Shared `/share/` views ignore both (light + own toggle). (`knowly.tsx:149-157,192-215,1270-1275,3376-3385,3241-3245`.)
**Native:** account theme = Settings attribute (synced); device theme override = `UserDefaults`, display precedence
device > account > light; import must not write the device pref.

### 2.3 Other Settings exceptions

- `avatarImage` / `wallpaper`: data URLs held in separate IndexedDB stores, hydrated into memory, nulled in autosave.
  They **do** sync (C) and are top-level in B2. Native: managed files + relative-path attributes; data-URL encode only at C/B2/v1(wallpaper) boundaries. Size risk in cloud snapshot (a 2 MB avatar is called out at `knowly.tsx:1465`).
- `developerMode`: one-way local unlock; carried in C/B2/v1 but `importState`/resets preserve the current device's value
  (`knowly.tsx:3269,3344,3387`) → native: treat as device pref, ignore on import, do not let a backup/cloud snapshot enable it.
- `profileSyncPending`: transient retry flag, not stripped anywhere → travels in C/B2. Native should exclude from sync/export (gap §10).
- Caps that truncate history: `history` ≤200, `results` ≤50 (`knowly.tsx:122-123,2982,3071,3088`), course assessment attempts ≤20 per assessment (`knowly.tsx:2891`). `leagueXpByWeek` exists precisely because history truncation would lose league XP.

## 3. Enum / union catalogue (raw values are the wire contract — never rename)

| Type | Cases | Raw values | Source |
|---|---|---|---|
| `QuestionType` | 9 | `flashcard`, `multiple-choice`, `multiple-select`, `true-false`, `fill-blank`, `short-answer`, `ordering`, `matching`, `word-bank` | `src/lib/types.ts:3` |
| `Difficulty` | 3 | `easy`, `medium`, `hard` | `src/lib/types.ts:14` |
| `LengthPreset` | 5 | `shorter`, `short`, `regular`, `long`, `longer` | `src/lib/types.ts:66` |
| `ActivityType` | 16 | `concept-introduction`, `understanding-check`, `active-recall`, `application-exercises`, `reinforcement-practice`, `integration-challenge`, `final-assessment`, `review-session`, `practice-quiz`, `scenario-based`, `problem-solving`, `concept-mapping`, `self-assessment`, `mastery-check`, `bonus-challenge`, `error-analysis` | `src/lib/types.ts:155` |
| `StagePurpose` | 8 | `concept-exposure`, `comprehension`, `active-recall`, `application`, `reinforcement`, `integration`, `retention`, `mastery` | `src/lib/types.ts:174` |
| `ContentBlockType` | 10 | `timeline`, `worked-problem`, `comparison-table`, `flowchart`, `chart`, `reading-passage`, `vocabulary`, `formula`, `mind-map`, `scenario` | `src/lib/types.ts:235` |
| `CourseBlockType` | 7 | `markdown`, `callout`, `example`, `image`, `checkpoint`, `divider`, `activity` | `src/lib/types.ts:331` |
| `ThemeMode` | 3 | `light`, `dark`, `system` | `src/lib/types.ts:641` |
| `JournalMood` | 4 | `great`, `good`, `okay`, `rough` | `src/lib/types.ts:757` |
| `SrsGrade` | 4 | `again`, `hard`, `good`, `easy` | `src/lib/srs.ts:13` |
| `SrsStage` | 4 | `new`, `learning`, `young`, `mature` | `src/lib/srs.ts:188` |
| `BinderLabelColor` | 6 | `blue`, `green`, `amber`, `rose`, `violet`, `cyan` | `src/lib/labels.ts:6` |
| `ExamFont` | 7 | `default`, `classic`, `serif`, `sans`, `rounded`, `mono`, `handwritten` | `src/lib/exam-print.ts:54` |
| `ExamTheme` | 35 | `classic`, `module`, `field-notes`, `lab-report`, `workbook`, `blueprint`, `manuscript`, `newspaper`, `comic`, `botanical`, `terminal`, `minimalist`, `retro`, `neon`, `watercolor`, `leather`, `chalkboard`, `denim`, `marble`, `vintage-map`, `forest-green`, `sunset`, `ocean`, `desert`, `arctic`, `autumn`, `cherry-blossom`, `concrete`, `gold-leaf`, `indigo`, `coral`, `sage`, `charcoal`, `mint`, `burnt-sienna` | `src/lib/exam-print.ts:57` |
| `ExamPaletteId` | 15 | `oxford`, `burgundy`, `forest`, `graphite`, `mustard`, `teal`, `plum`, `terracotta`, `rose`, `copper`, `ink`, `jade`, `sky`, `iris`, `olive` | `src/lib/exam-print.ts:388` |
| `PaperSizeId` | 9 | `a7`, `a6`, `a5`, `a4`, `a3`, `letter`, `legal`, `b5`, `custom` | `src/lib/print-options.ts:19` |
| `PaperOrientation` | 2 | `portrait`, `landscape` | `src/lib/print-options.ts:20` |
| `PaperFontScale` | 3 | `small`, `normal`, `large` | `src/lib/print-options.ts:21` |
| `PaperTypeface` | 3 | `theme`, `sans`, `serif` | `src/lib/print-options.ts:25` |
| `PaperBreaks` | 3 | `flow`, `modules`, `lessons` | `src/lib/print-options.ts:37` |
| `PaperFooterStyle` | 4 | `count`, `of`, `plain`, `none` | `src/lib/print-options.ts:38` |
| `PaperCoverStyle` | 2 | `book`, `classic` | `src/lib/print-options.ts:39` |
| `PaperHeroLayout` | 2 | `page`, `compact` | `src/lib/print-options.ts:45` |
| `CustomPaperUnit` | 2 | `mm`, `in` | `src/lib/print-options.ts:85` |
| `DashboardPanelId` | 20 | launcher, srs, continue, goal, subjects, level, streak, due, activity, weak, decks, courses, papers, achievements, stats, schedule, notebooks, league, social-feed, duels | `src/lib/dashboard-layout.ts:67-88` |
| `ExamPaletteId` | 15 | oxford, burgundy, forest, graphite, mustard, teal, plum, terracotta, rose, copper, ink, jade, sky, iris, olive | `src/lib/exam-print.ts:388-403` |
| `ContentBlockData` | 10 | union of the 10 `*Content` structs; discriminated only by `CourseBlock.type`, no tag inside payload | `types.ts:319-329` |
| `CourseBlockType` | 17 | markdown, callout, example, image, checkpoint, divider, activity + 10 content types | `types.ts:331-339` |
| Inline unions | — | `LearningPath.source` auto/smart/manual/imported; `StageProgress.status`/`CourseLessonProgress.status`/`ModuleProgress.status` not-started/in-progress/completed; `CourseBlock.tone` info/tip/warning/definition; `SessionSummary.mode` study/quiz; `Settings.density` compact/cozy/spacious; `Settings.buttonSize` sm/default/lg; `ReadingHighlight.documentType` module/course; `ExamOptions.spacing` compact/roomy, `fontSize` small/normal/large, `headerAlign` left/center, `numberStyle` dot/q/paren, `optionCase` upper/lower, `printStyle` design/friendly, `palette` ExamPaletteId\|"theme" | `types.ts` passim, `exam-print.ts:12-52` |

Native: `String`-raw-value enums with tolerant decoding (unknown raw value → preserve as `.unknown(String)` or fall back
per `normalizeState` behaviour; strict decode would brick import of newer backups).

## 4. AppState and types.ts interfaces

#### `AppState` — `src/lib/types.ts:788-823` (20 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `version` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 (STATE_VERSION=9) | — |
| `onboardingComplete` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `decks` | `Deck[]` | no | `[Deck]` | Relationship → DeckEntity (ordered, sortIndex) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `courses` | `Course[]` | no | `[Course]` | Relationship → CourseEntity (ordered, sortIndex) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `courseProgress` | `Record<string, CourseProgress>` | no | `[String: CourseProgress]` | Relationship → CourseProgressEntity keyed by courseId | C+B2+v1 | — |
| `modules` | `Module[]` | no | `[Module]` | Relationship → ModuleEntity (ordered, sortIndex) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `moduleProgress` | `Record<string, ModuleProgress>` | no | `[String: ModuleProgress]` | Relationship → ModuleProgressEntity keyed by moduleId | C+B2+v1 | — |
| `cheatSheets` | `import("./cheat-sheets").CheatSheet[]` | no | `[CheatSheet]` | Relationship → CheatSheetEntity (ordered, sortIndex) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `settings` | `Settings` | no | `Settings` | To-one SettingsEntity (singleton) / Transformable | C+B2+v1 | — |
| `progress` | `Progress` | no | `Progress` | To-one ProgressEntity (singleton) | C+B2+v1 | — |
| `history` | `SessionSummary[]` | no | `[SessionSummary]` | Relationship → SessionSummaryEntity (ordered; cap 200) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `leagueXpByWeek` | `Record<string, number>` | no | `[String: Int]` | Transformable [String:Int] | C+B2+v1 | — |
| `results` | `QuizResult[]` | no | `[QuizResult]` | Relationship → QuizResultEntity (ordered; cap 50) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `savedQuizSessions` | `SavedQuizSession[]` | no | `[SavedQuizSession]` | Relationship → SavedQuizSessionEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `templates` | `PromptTemplate[]` | no | `[PromptTemplate]` | Relationship → PromptTemplateEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `journal` | `JournalEntry[]` | no | `[JournalEntry]` | Relationship → JournalEntryEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `timetable` | `TimetableSlot[]` | no | `[TimetableSlot]` | Relationship → TimetableSlotEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `labels` | `import("./labels").BinderLabel[]` | no | `[BinderLabel]` | Relationship → BinderLabelEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `papers` | `import("./papers").PaperRecord[]` | no | `[PaperRecord]` | Relationship → PaperRecordEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `readingHighlights` | `ReadingHighlight[]` | no | `[ReadingHighlight]` | Relationship → ReadingHighlightEntity (ordered) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `Question` — `src/lib/types.ts:38-63` (17 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id; keep verbatim on import (not necessarily UUID) |
| `type` | `QuestionType` | no | `QuestionType (String enum)` | Attr String (raw value) | C+B2+v1 | 9 raw values §3; drives which optional fields are meaningful |
| `question` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `answer` | `string` | no | `String` | Attr String | C+B2+v1 | Single string even for multi-answer types; per-type encoding must be audited (Phase 0 chunk B) |
| `options` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | MC/MS/TF; order is authored order — shuffle at display, never persist shuffled |
| `correctOptions` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | multiple-select only; all must be chosen |
| `explanation` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `incorrectExplanation` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `difficulty` | `Difficulty` | no | `Difficulty (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `concept` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `hint` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `tags` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `tutor` | `TutorNotes` | yes | `TutorNotes` | Transformable TutorNotes (Codable JSON Data) | C+B2+v1 | — |
| `items` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | ordering only, correct sequence |
| `pairs` | `MatchPair[]` | yes | `[MatchPair]` | Transformable [MatchPair] | C+B2+v1 | matching only |
| `blanks` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | word-bank only, in blank order |
| `wordBank` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | word-bank pool incl. distractors |

#### `MatchPair` — `src/lib/types.ts:16-19` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `left` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `right` | `string` | no | `String` | Attr String | C+B2+v1 | — |

#### `TutorNotes` — `src/lib/types.ts:25-36` (5 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `simple` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `whyCorrect` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `mnemonic` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `example` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `whyWrong` | `{ option: string; why: string }[]` | yes | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `Deck` — `src/lib/types.ts:184-223` (23 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `description` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `color` | `string` | no | `String` | Attr String | C+B2+v1 | Colour token/hex string (e.g. var(--deck-N) possible via timetable comment) — do not parse as hex blindly |
| `tags` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `isSTEM` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `needsEquations` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `needsGraphs` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `labelIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | BinderLabel ids; dangling-id risk |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `lastStudiedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `favorite` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `questions` | `Question[]` | no | `[Question]` | Relationship → QuestionEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `masteredIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Question ids; may dangle after question delete — prune/ignore on read |
| `bookmarks` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Question ids; dangling-id risk as above |
| `notes` | `Record<string, string>` | no | `[String: String]` | Transformable [String:String] (questionId→note) | C+B2+v1 | — |
| `srs` | `Record<string, import("./srs").SrsCard>` | yes | `[String: SrsCard]` | Relationship → SrsCardEntity keyed by questionId (or Transformable map v1) | C+B2+v1 | — |
| `suspended` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Question ids excluded from review/due counts |
| `linkedModuleIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Module ids; bidirectional with Module.linkedDeckIds — keep both in sync or derive one |
| `learningPath` | `LearningPath` | yes | `LearningPath` | Relationship → LearningPathEntity (to-one, cascade) or Transformable | C+B2+v1 | — |
| `autoGenerateLearningPath` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `remixedFromPublishedId` | `string` | yes | `String` | Attr String | C+B2+v1 | Public-library provenance; local-only until publish |

#### `LearningPath` — `src/lib/types.ts:73-91` (14 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `deckId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `description` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `source` | `"auto" \| "smart" \| "manual" \| "imported"` | no | `String enum (auto/smart/manual/imported)` | Attr String (raw value) | C+B2+v1 | — |
| `lengthPreset` | `LengthPreset` | yes | `LengthPreset (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `stages` | `LearningStage[]` | no | `[LearningStage]` | Relationship → LearningStageEntity (ordered by index; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `completedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `totalMasteryPct` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `conceptsCovered` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `estimatedMinutes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `reinforcementQuestionIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |

#### `LearningStage` — `src/lib/types.ts:94-113` (13 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `index` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `description` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `purpose` | `StagePurpose` | no | `StagePurpose (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `objectives` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `concepts` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `prerequisiteConcepts` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `difficultyTarget` | `Difficulty` | no | `Difficulty (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `progress` | `StageProgress` | no | `StageProgress` | Transformable StageProgress | C+B2+v1 | — |
| `activities` | `LearningActivity[]` | no | `[LearningActivity]` | Relationship → LearningActivityEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `masteryPct` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `estimatedMinutes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `StageProgress` — `src/lib/types.ts:116-123` (6 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `status` | `"not-started" \| "in-progress" \| "completed"` | no | `String enum (not-started/in-progress/completed)` | Attr String (raw value) | C+B2+v1 | — |
| `completedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `startedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `totalQuestionsAnswered` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `correctAnswers` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `questionsRequiringReinforcement` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `LearningActivity` — `src/lib/types.ts:126-138` (10 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `type` | `ActivityType` | no | `ActivityType (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `description` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `objective` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `questions` | `ActivityQuestionReference[]` | no | `[ActivityQuestionReference]` | Transformable [ActivityQuestionReference] (or child entity) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `estimatedMinutes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `masteryPct` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `completed` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `completedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |

#### `ActivityQuestionReference` — `src/lib/types.ts:141-149` (6 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `questionId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `isReinforcement` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `mastered` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `attempts` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `correctAttempts` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `lastAnsweredAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |

#### `TimelineContent` — `src/lib/types.ts:247-249` (1 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `events` | `{ date: string; label: string; detail?: string }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `WorkedProblemContent` — `src/lib/types.ts:251-256` (4 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `problem` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `hint` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `steps` | `{ title?: string; body: string }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `answer` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `ComparisonTableContent` — `src/lib/types.ts:258-262` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `columns` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `rows` | `{ label: string; cells: string[] }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `FlowchartContent` — `src/lib/types.ts:264-272` (1 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `steps` | `{ label: string; kind?: "start" \| "step" \| "decision" \| "end"; detail?: string; branch?: string; }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `BlockChoiceQuestion` — `src/lib/types.ts:274-280` (4 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `question` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `options` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `answer` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `explanation` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `ChartContent` — `src/lib/types.ts:282-288` (5 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `chartType` | `"bar" \| "line" \| "pie"` | no | `String enum (bar/line/pie)` | Attr String (raw value) | C+B2+v1 | — |
| `labels` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `values` | `number[]` | no | `[Double]` | Transformable [Double] / Binary blob | C+B2+v1 | Order is meaningful; persist sortIndex |
| `unit` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `questions` | `BlockChoiceQuestion[]` | yes | `[BlockChoiceQuestion]` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `ReadingPassageContent` — `src/lib/types.ts:290-296` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `passage` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `lineOffset` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `questions` | `(BlockChoiceQuestion & { lineStart?: number; lineEnd?: number })[]` | yes | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `VocabularyContent` — `src/lib/types.ts:298-300` (1 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `entries` | `{ word: string; pronunciation?: string; definition: string; example?: string }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `FormulaContent` — `src/lib/types.ts:302-307` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `latex` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `variables` | `{ symbol: string; meaning: string }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `example` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `MindMapContent` — `src/lib/types.ts:309-312` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `center` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `branches` | `{ label: string; children?: string[] }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `ScenarioContent` — `src/lib/types.ts:314-317` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `situation` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `choices` | `{ label: string; outcome: string; verdict?: "best" \| "okay" \| "poor" }[]` | no | `[InlineStruct] (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `CourseBlock` — `src/lib/types.ts:341-359` (11 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `type` | `CourseBlockType` | no | `CourseBlockType (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `markdown` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `highlightedText` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `tone` | `"info" \| "tip" \| "warning" \| "definition"` | yes | `String enum (info/tip/warning/definition)` | Attr String (raw value) | C+B2+v1 | — |
| `title` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `url` | `string` | yes | `String` | Attr String | C+B2+v1 | image blocks; may be remote URL or data URL — file-vs-URL decision needed |
| `alt` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `caption` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `questionId` | `string` | yes | `String` | Attr String | C+B2+v1 | checkpoint → lesson question id |
| `content` | `ContentBlockData` | yes | `ContentBlockData` | Transformable ContentBlockData (tagged JSON Data; discriminator=type) | C+B2+v1 | Payload shape selected by type; untyped union in TS (no discriminant inside content) |

#### `CourseLesson` — `src/lib/types.ts:361-371` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `summary` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `objectives` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `estimatedMinutes` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `blocks` | `CourseBlock[]` | no | `[CourseBlock]` | Relationship → CourseBlockEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `questions` | `Question[]` | no | `[Question]` | Relationship → QuestionEntity (ordered; owner=lesson) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `linkedDeckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |

#### `CourseAssessment` — `src/lib/types.ts:373-379` (5 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `questions` | `Question[]` | no | `[Question]` | Relationship → QuestionEntity (ordered; owner=assessment) or Transformable snapshot | C+B2+v1 | Order is meaningful; persist sortIndex |
| `passingScore` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `timeLimitMinutes` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `CourseModule` — `src/lib/types.ts:381-389` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `summary` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `objectives` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `lessons` | `CourseLesson[]` | no | `[CourseLesson]` | Relationship → CourseLessonEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `quiz` | `CourseAssessment` | yes | `CourseAssessment` | Transformable CourseAssessment (or to-one entity) | C+B2+v1 | — |
| `linkedDeckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |

#### `CourseSource` — `src/lib/types.ts:391-395` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `content` | `string` | no | `String` | Attr String | C+B2+v1 | — |

#### `Course` — `src/lib/types.ts:397-425` (22 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `description` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `level` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `color` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `emoji` | `string` | yes | `String` | Attr String | C+B2+v1 | Optional here but required on Module/NotebookMeta — asymmetry to preserve |
| `tags` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `isSTEM` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `needsEquations` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `needsGraphs` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `labelIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `favorite` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `objectives` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `estimatedMinutes` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `sources` | `CourseSource[]` | no | `[CourseSource]` | Relationship → CourseSourceEntity (ordered) or Transformable | C+B2+v1 | Order is meaningful; persist sortIndex |
| `modules` | `CourseModule[]` | no | `[CourseModule]` | Relationship → CourseModuleEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `finalExam` | `CourseAssessment` | yes | `CourseAssessment` | Transformable CourseAssessment (or to-one entity) | C+B2+v1 | — |
| `linkedDeckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `archived` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |

#### `CourseLessonProgress` — `src/lib/types.ts:427-442` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `status` | `"not-started" \| "in-progress" \| "completed"` | no | `String enum (not-started/in-progress/completed)` | Attr String (raw value) | C+B2+v1 | — |
| `openedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `completedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `readFraction` | `number` | yes | `Double` | Attr Double | C+B2+v1 | — |
| `srs` | `Record<string, import("./srs").SrsCard>` | no | `[String: SrsCard]` | Relationship → SrsCardEntity keyed by questionId (or Transformable map) | C+B2+v1 | — |
| `notes` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `bookmarks` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `Module` — `src/lib/types.ts:444-470` (22 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `color` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `emoji` | `string` | no | `String` | Attr String | C+B2+v1 | Required (cf. Course.emoji optional) |
| `tags` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `isSTEM` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | Required booleans on Module vs optional on Deck/Course — preserve |
| `needsEquations` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `needsGraphs` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `objectives` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `blocks` | `CourseBlock[]` | no | `[CourseBlock]` | Relationship → CourseBlockEntity (ordered, sortIndex; cascade) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `questions` | `Question[]` | no | `[Question]` | Relationship → QuestionEntity (ordered; owner=module) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `linkedDeckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `estimatedMinutes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `difficulty` | `1 \| 2 \| 3` | no | `Int (1–3; validate)` | Transformable (Codable JSON Data) | C+B2+v1 | 1\|2\|3 |
| `notes` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `notebookId` | `string` | yes | `String` | Attr String | C+B2+v1 | Textbook notebook hosting this module; inverse of NotebookMeta.moduleIds |
| `labelIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `favorite` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `archived` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |

#### `ModuleProgress` — `src/lib/types.ts:472-482` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `moduleId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `status` | `"not-started" \| "in-progress" \| "completed"` | no | `String enum (not-started/in-progress/completed)` | Attr String (raw value) | C+B2+v1 | — |
| `openedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `completedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `readFraction` | `number` | yes | `Double` | Attr Double | C+B2+v1 | — |
| `questionStats` | `Record<string, { attempts: number; correct: number; lastAnsweredAt: number }>` | no | `[String: InlineStruct (see §5)]` | Transformable map | C+B2+v1 | — |
| `notes` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `bookmarks` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `CourseAssessmentResult` — `src/lib/types.ts:483-492` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `assessmentId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `score` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `total` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `percentage` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `passed` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `durationMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `CourseProgress` — `src/lib/types.ts:494-501` (6 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `courseId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `startedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `lastStudiedAt` | `number` | yes | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `lessons` | `Record<string, CourseLessonProgress>` | no | `[String: CourseLessonProgress]` | Relationship → CourseLessonProgressEntity keyed by lessonId (or Transformable map) | C+B2+v1 | — |
| `questionStats` | `Record<string, { attempts: number; correct: number; lastSeen: number }>` | no | `[String: InlineStruct (see §5)]` | Transformable map | C+B2+v1 | — |
| `assessments` | `Record<string, CourseAssessmentResult[]>` | no | `[String: [CourseAssessmentResult]]` | Transformable map [String:[CourseAssessmentResult]] (cap 20/assessment) | C+B2+v1 | — |

#### `AnswerRecord` — `src/lib/types.ts:503-514` (10 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `questionId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `deckId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `type` | `QuestionType` | no | `QuestionType (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `difficulty` | `Difficulty` | no | `Difficulty (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `concept` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `correct` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `skipped` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `overridden` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | — |
| `timeMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `given` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `QuizConfig` — `src/lib/types.ts:516-539` (17 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `deckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `questionCount` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `types` | `QuestionType[]` | no | `[QuestionType (String enum)]` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `difficulties` | `Difficulty[]` | no | `[Difficulty (String enum)]` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `shuffle` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `perQuestionSeconds` | `number \| null` | no | `Int?` | Attr Integer 64? | C+B2+v1 | null = no per-question timer |
| `totalMinutes` | `number \| null` | no | `Int?` | Attr Integer 64? | C+B2+v1 | null = no total timer |
| `unlimited` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `passingScore` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `xpEnabled` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `instantFeedback` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `feedbackOnNextQuestion` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `bookmarkedOnly` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `roundPauses` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `questionsPerRound` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `pauseAutoAdvanceSeconds` | `number \| null` | no | `Int?` | Attr Integer 64? | C+B2+v1 | null/0 semantics: 0 = manual only (comment); null also allowed — audit |
| `pauseAfterSubtopic` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |

#### `SavedQuizSession` — `src/lib/types.ts:542-557` (13 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `savedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `pool` | `Question[]` | no | `[Question]` | Transformable [Question] snapshot (NOT relationship — must survive deck edits) | C+B2+v1 | Full Question snapshot copy, not ids |
| `config` | `QuizConfig` | no | `QuizConfig` | Transformable QuizConfig | C+B2+v1 | — |
| `answers` | `AnswerRecord[]` | no | `[AnswerRecord]` | Transformable [AnswerRecord] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `currentIndex` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `hearts` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | Omitted in older saved sessions |
| `totalElapsedMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `deckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `deckTitles` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `combo` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `bestCombo` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `xp` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `QuizResult` — `src/lib/types.ts:559-572` (12 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `deckIds` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `deckTitles` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `config` | `QuizConfig` | no | `QuizConfig` | Transformable QuizConfig (snapshot) | C+B2+v1 | — |
| `answers` | `AnswerRecord[]` | no | `[AnswerRecord]` | Transformable [AnswerRecord] (snapshot) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `durationMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `xpEarned` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `score` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `total` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `percentage` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `passed` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |

#### `SessionSummary` — `src/lib/types.ts:574-601` (12 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `date` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `mode` | `"study" \| "quiz"` | no | `String enum (study/quiz)` | Attr String (raw value) | C+B2+v1 | — |
| `deckTitles` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `answered` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `correct` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `skipped` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `durationMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `xpEarned` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `percentage` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `isDuelWinBonus` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | 0 answered, +25 XP, league-XP only routing |
| `isLiveRoom` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 | Live-room XP routing differs (league + race days, no generic feed entry) |

#### `Progress` — `src/lib/types.ts:603-625` (19 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `xp` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `lifetimeXp` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `totalAnswered` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `totalCorrect` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `totalIncorrect` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `totalSkipped` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `studyTimeMs` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `streak` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `longestStreak` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `lastStudyDay` | `string \| null` | no | `String?` | Attr String? | C+B2+v1 | Day-key string or null; timezone-sensitive |
| `studyDays` | `Record<string, number>` | no | `[String: Int]` | Transformable [String:Int] (dayKey→count) | C+B2+v1 | Day-key → count; keys are local dates |
| `nightOwl` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `earlyBird` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `unlockedAchievements` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `perfectQuizzes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `quizzesCompleted` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `bestAccuracy` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `bestCombo` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `conceptStats` | `Record<string, { correct: number; total: number }>` | no | `[String: InlineStruct (see §5)]` | Transformable [String:ConceptStat] | C+B2+v1 | — |

#### `QuizWidgets` — `src/lib/types.ts:627-638` (10 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `progress` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `timer` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `questionNumber` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `accuracy` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `score` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `xp` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `combo` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `remaining` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `difficulty` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `concept` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |

#### `Settings` — `src/lib/types.ts:643-749` (46 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `displayName` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `gradeLevel` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `school` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `avatarEmoji` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `avatarImage` | `string \| null` | no | `String?` | File (managed) + Attr relative path; data URL only on wire | C ✓ (in-memory data URL) · B2 ✓ top-level + duplicated in state · v1 ✗ nulled · autosave ✗ nulled (own IDB) | — |
| `focusSubjects` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `studyReason` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `dailyGoal` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `confirmBeforeExit` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `documentTheme` | `ExamTheme` | yes | `ExamTheme (String enum, 35 cases)` | Attr String (raw value) | C+B2+v1 | ExamTheme shared by module/course reading + print |
| `profileSyncPending` | `boolean` | yes | `Bool` | Attr Boolean | C+B2+v1 (not stripped — transient flag travels; gap §10) | — |
| `colorTheme` | `string` | no | `String` | Attr String | C+B2+v1 | Legacy palette id, kept for old backups |
| `customTheme` | `{ background: string; surface: string; surface2: string; foreground: string; primary: string; accent: string; }` | no | `InlineStruct (see §5)` | Transformable palette struct | C+B2+v1 | Legacy palette, kept so older backups restore |
| `customThemes` | `{ id: string; label: string; mode: "dark" \| "light"; colors: { background: string; surface: string; surface2: string; foreground: string; primary: string; accent: string; }; }[]` | yes | `[InlineStruct] (see §5)` | Transformable [CustomTheme] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `accent` | `string` | no | `String` | Attr String | C+B2+v1 | Colour string |
| `wallpaper` | `string \| null` | no | `String?` | File (managed) + Attr relative path; data URL only on wire | C ✓ · B2 ✓ top-level + duplicated in state · v1 ✓ (not nulled — asymmetry) · autosave ✗ nulled (own IDB) | — |
| `wallpaperOpacity` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `wallpaperBlur` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `fontScale` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `density` | `"compact" \| "cozy" \| "spacious"` | no | `String enum (compact/cozy/spacious)` | Attr String (raw value) | C+B2+v1 | compact/cozy/spacious |
| `radius` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `buttonSize` | `"sm" \| "default" \| "lg"` | no | `String enum (sm/default/lg)` | Attr String (raw value) | C+B2+v1 | sm/default/lg |
| `animationSpeed` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `potatoMode` | `boolean` | no | `Bool` | NOT in Core Data account store — device pref (UserDefaults) | ⛔ device-only (see §2.1; ⚠ leaks into backup-v2 state today, ignored on import) | — |
| `theme` | `ThemeMode` | no | `ThemeMode (String enum)` | Attr String (account value) + separate device pref override | C+B2+v1 = account value; device override never leaves device (§2.2) | — |
| `showProgressBars` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `sidebarCollapsed` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `sidebarGroups` | `{ id: string; label: string; visible: boolean }[]` | yes | `[InlineStruct] (see §5)` | Transformable [SidebarGroup] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `reducedMotion` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `highContrast` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `colorblindPalette` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `focusIndicators` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `timerMultiplier` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `autoReveal` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `shuffleStudy` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `showHints` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `showExplanations` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `srs` | `import("./srs").SrsConfig` | no | `SrsConfig` | Transformable SrsConfig | C+B2+v1 | — |
| `defaultQuizConfig` | `QuizConfig` | no | `QuizConfig` | Transformable QuizConfig | C+B2+v1 | — |
| `quizWidgets` | `QuizWidgets` | no | `QuizWidgets` | Transformable QuizWidgets | C+B2+v1 | — |
| `xpEnabled` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `achievementPopups` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `developerMode` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 carried, but import/reset preserve current device value → effectively device-local on apply | — |
| `hiddenWidgets` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Dashboard widget ids |
| `dashboardLayout` | `import("./dashboard-layout").DashboardLayout` | no | `DashboardLayout` | Transformable DashboardLayout | C+B2+v1 | — |
| `launcherApps` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Candidate ids in order; empty = auto-rank by usage |

#### `PromptTemplate` — `src/lib/types.ts:751-755` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `name` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `body` | `string` | no | `String` | Attr String | C+B2+v1 | — |

#### `JournalEntry` — `src/lib/types.ts:759-769` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `body` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `mood` | `JournalMood` | no | `JournalMood (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `tags` | `string[]` | no | `[String]` | Transformable [String] | C+B2+v1 | Order is meaningful; persist sortIndex |
| `sessionId` | `string` | yes | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |

#### `ReadingHighlight` — `src/lib/types.ts:771-782` (9 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `documentType` | `"module" \| "course"` | no | `String enum (module/course)` | Attr String (raw value) | C+B2+v1 | — |
| `documentId` | `string` | no | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `locationId` | `string` | no | `String` | Attr String | C+B2+v1 | Module block id, or course lesson+block id (composite encoding — audit exact format) |
| `quote` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `prefix` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `suffix` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `startOffset` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | Character offset; quote+prefix+suffix are the re-anchor fallback |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |

## 5. Inline structs (fields nested inside the interfaces above)

| Inline struct | Fields (name: type) | Source | Native / Core Data |
|---|---|---|---|
| `TutorNotes.whyWrong[]` | `option: string`, `why: string` | `types.ts:35` | Codable struct inside parent Transformable |
| `TimelineContent.events[]` | `date: string`, `label: string`, `detail?: string` | `types.ts:248` | Codable struct inside parent Transformable |
| `WorkedProblemContent.steps[]` | `title?: string`, `body: string` | `types.ts:254` | Codable struct inside parent Transformable |
| `ComparisonTableContent.rows[]` | `label: string`, `cells: string[]` | `types.ts:260` | Codable struct inside parent Transformable |
| `FlowchartContent.steps[]` | `label: string`, `kind?: start\|step\|decision\|end`, `detail?: string`, `branch?: string` | `types.ts:265-271` | Codable struct inside parent Transformable |
| `ReadingPassageContent.questions[] (extends BlockChoiceQuestion)` | `lineStart?: number`, `lineEnd?: number` | `types.ts:295` | Codable struct inside parent Transformable |
| `VocabularyContent.entries[]` | `word: string`, `pronunciation?: string`, `definition: string`, `example?: string` | `types.ts:299` | Codable struct inside parent Transformable |
| `FormulaContent.variables[]` | `symbol: string`, `meaning: string` | `types.ts:305` | Codable struct inside parent Transformable |
| `MindMapContent.branches[]` | `label: string`, `children?: string[]` | `types.ts:310` | Codable struct inside parent Transformable |
| `ScenarioContent.choices[]` | `label: string`, `outcome: string`, `verdict?: best\|okay\|poor` | `types.ts:315` | Codable struct inside parent Transformable |
| `ModuleProgress.questionStats{}` | `attempts: number`, `correct: number`, `lastAnsweredAt: number (epoch ms)` | `types.ts:478` | Codable struct inside parent Transformable |
| `CourseProgress.questionStats{}` | `attempts: number`, `correct: number`, `lastSeen: number (epoch ms)` | `types.ts:499` | Codable struct inside parent Transformable |
| `Progress.conceptStats{}` | `correct: number`, `total: number` | `types.ts:624` | Codable struct inside parent Transformable |
| `Settings.customTheme / customThemes[].colors` | `background: string`, `surface: string`, `surface2: string`, `foreground: string`, `primary: string`, `accent: string` | `types.ts:670-688` | Codable struct inside parent Transformable |
| `Settings.customThemes[]` | `id: string`, `label: string`, `mode: dark\|light`, `colors: palette (above)` | `types.ts:679-689` | Codable struct inside parent Transformable |
| `Settings.sidebarGroups[]` | `id: string`, `label: string`, `visible: boolean` | `types.ts:717` | Codable struct inside parent Transformable |
| `BackupManifest.counts` | `decks: number`, `cards: number`, `courses: number`, `modules: number`, `sessions: number`, `notebooks: number`, `notebookPages: number`, `restorePoints: number`, `modulePrintPages: number` | `backup-v2.ts:38-48` | Codable struct inside parent Transformable |

## 6. SRS record shape (`src/lib/srs.ts`)

Two persisted shapes: `SrsCard` (per-question schedule, stored in `Deck.srs[questionId]` and
`CourseLessonProgress.srs[questionId]`; **absence of an entry = brand-new card, always due**) and `SrsConfig`
(in `Settings.srs`). Scheduler is a compact SM-2 variant; grades `again|hard|good|easy`, ease 1.3–3.0 starting 2.5,
leech threshold 3 lapses (`srs.ts:405`), Daily Review = overdue first, new cards capped by `dailyNewCardCap`
(default 20, clamp 0–100; other knobs clamped on merge: learningStepMinutes 1–60, easyBonus 1–1.6,
intervalModifier 0.5–2, maxIntervalDays 30–730 — `srs.ts:47-70`). Defaults: 10 min / 1.25 / 1.0 / 365 d / 20.
Derived, **not persisted**: `DeckSrs`, `DueItem`, `DailyReviewQueue`, `LeechItem`, `ForecastDay`, `ExamReadiness`
(`srs.ts:188-643`) — recompute natively, golden-test against source.

#### `SrsCard` — `src/lib/srs.ts:15-27` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `ease` | `number` | no | `Double` | Attr Double | C+B2+v1 | 1.3–3.0, starts 2.5 |
| `interval` | `number` | no | `Double` | Attr Double | C+B2+v1 | Days; 0 = relearning today; fractional possible via learning step |
| `due` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | Epoch ms |
| `reps` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `lapses` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `lastReviewed` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `streak` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `SrsConfig` — `src/lib/srs.ts:30-45` (5 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `learningStepMinutes` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `easyBonus` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `intervalModifier` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `maxIntervalDays` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `dailyNewCardCap` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | 0–100 clamp on merge; default 20 |

## 7. Reachable modules (cheat sheets, labels, papers, timetable, dashboard, exam/print)

#### `CheatSheetPoint` — `src/lib/cheat-sheets.ts:17-20` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `text` | `string` | no | `String` | Attr String | C+B2+v1 | — |

#### `CheatSheetSection` — `src/lib/cheat-sheets.ts:22-26` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `points` | `CheatSheetPoint[]` | no | `[CheatSheetPoint]` | Transformable [CheatSheetPoint] (ordered) or child entity | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `CheatSheet` — `src/lib/cheat-sheets.ts:28-36` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `color` | `string` | no | `String` | Attr String | C+B2+v1 | NOTE_COLORS hex palette shared with notebooks |
| `sections` | `CheatSheetSection[]` | no | `[CheatSheetSection]` | Relationship → CheatSheetSectionEntity (ordered) or Transformable | C+B2+v1 | Order is meaningful; persist sortIndex |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |

#### `BinderLabel` — `src/lib/labels.ts:8-14` (4 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `name` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `color` | `BinderLabelColor` | no | `BinderLabelColor (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `emoji` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `PaperSitting` — `src/lib/papers.ts:11-22` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `takenAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `score` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `total` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `percentage` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `minutes` | `number` | yes | `Double` | Attr Double | C+B2+v1 | — |
| `notes` | `string` | yes | `String` | Attr String | C+B2+v1 | — |

#### `PaperRecord` — `src/lib/papers.ts:24-36` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `options` | `ExamOptions` | no | `ExamOptions` | Transformable ExamOptions | C+B2+v1 | — |
| `questions` | `Question[]` | no | `[Question]` | Transformable [Question] snapshot (NOT relationship) | C+B2+v1 | Snapshot incl. on-paper edits; reprints exactly |
| `deckIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `labelIds` | `string[]` | yes | `[String]` | Transformable [String] | C+B2+v1 | Id references; dangling-id risk on delete |
| `sittings` | `PaperSitting[]` | no | `[PaperSitting]` | Relationship → PaperSittingEntity (ordered) or Transformable | C+B2+v1 | Order is meaningful; persist sortIndex |

#### `TimetableSlot` — `src/lib/timetable.ts:6-22` (11 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `day` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | 0=Mon … 6=Sun |
| `start` | `string` | no | `String` | Attr String | C+B2+v1 | "HH:MM" 24h string, not a time type |
| `end` | `string` | no | `String` | Attr String | C+B2+v1 | "HH:MM" 24h string |
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `room` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `teacher` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `deckId` | `string` | yes | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `courseId` | `string` | yes | `String` | Attr String | C+B2+v1 | Id reference; dangling-id risk on delete |
| `color` | `string` | yes | `String` | Attr String | C+B2+v1 | Deck colour token var(--deck-N) |

#### `DashboardLayout` — `src/lib/dashboard-layout.ts:145-148` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `order` | `DashboardPanelId[]` | no | `[DashboardPanelId (String enum, 20 cases)]` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `spans` | `Partial<Record<DashboardPanelId, number>>` | no | `[DashboardPanelId: Int]` | Transformable (Codable JSON Data) | C+B2+v1 | — |

#### `ExamOptions` — `src/lib/exam-print.ts:12-52` (29 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `title` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `subject` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `headerText` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `footerText` | `string` | yes | `String` | Attr String | C+B2+v1 | — |
| `date` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `studentName` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `studentClass` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `instructions` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `showNameLines` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `showInstructions` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `showPoints` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `pointsPerQuestion` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `columns` | `1 \| 2` | no | `Int (1–2; validate)` | Transformable (Codable JSON Data) | C+B2+v1 | — |
| `spacing` | `"compact" \| "roomy"` | no | `String enum (compact/roomy)` | Attr String (raw value) | C+B2+v1 | — |
| `answerLines` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `includeAnswerKey` | `boolean` | no | `Bool` | Attr Boolean | C+B2+v1 | — |
| `theme` | `ExamTheme` | yes | `ExamTheme (String enum, 35 cases)` | Attr String (raw value) | C+B2+v1 | — |
| `palette` | `ExamPaletteId \| "theme"` | yes | `String (literal "theme")` | Attr String (raw value) | C+B2+v1 | — |
| `printStyle` | `"design" \| "friendly"` | yes | `String enum (design/friendly)` | Attr String (raw value) | C+B2+v1 | — |
| `fontFamily` | `ExamFont` | no | `ExamFont (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `fontSize` | `"small" \| "normal" \| "large"` | no | `String enum (small/normal/large)` | Attr String (raw value) | C+B2+v1 | — |
| `fontSizePt` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `headerAlign` | `"left" \| "center"` | no | `String enum (left/center)` | Attr String (raw value) | C+B2+v1 | — |
| `numberStyle` | `"dot" \| "q" \| "paren"` | no | `String enum (dot/q/paren)` | Attr String (raw value) | C+B2+v1 | — |
| `optionCase` | `"upper" \| "lower"` | no | `String enum (upper/lower)` | Attr String (raw value) | C+B2+v1 | — |
| `paper` | `PaperSizeId` | yes | `PaperSizeId (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `orientation` | `PaperOrientation` | yes | `PaperOrientation (String enum)` | Attr String (raw value) | C+B2+v1 | — |
| `margins` | `PrintMarginsMm` | yes | `PrintMarginsMm` | Transformable (Codable JSON Data) | C+B2+v1 | — |
| `customPaper` | `CustomPaperSize` | yes | `CustomPaperSize` | Transformable (Codable JSON Data) | C+B2+v1 | — |

#### `CustomPaperSize` — `src/lib/print-options.ts:86-90` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `width` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `height` | `number` | no | `Double` | Attr Double | C+B2+v1 | — |
| `unit` | `CustomPaperUnit` | no | `CustomPaperUnit (String enum)` | Attr String (raw value) | C+B2+v1 | — |

#### `PrintMarginsMm` — `src/lib/print-options.ts:285-290` (4 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `top` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `right` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `bottom` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `left` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

## 8. Adjacent envelopes carrying AppState (restore points, backup-v2)

#### `RestorePoint` — `src/lib/cloud-local-content.ts:7-14` (6 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C+B2+v1 | Stable string id, keep verbatim |
| `label` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C+B2+v1 | — |
| `deckCount` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `cardCount` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `data` | `AppState` | no | `AppState (recursive)` | Binary Data (whole AppState JSON, external storage) — recursive snapshot | C+B2+v1 | — |

#### `CloudLocalContent` — `src/lib/cloud-local-content.ts:16-25` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `restorePoints` | `RestorePoint[]` | no | `[RestorePoint]` | Transformable (Codable JSON Data) | C+B2+v1 | Order is meaningful; persist sortIndex |
| `modulePrintPages` | `Record<string, string[]>` | no | `[String: [String]]` | Transformable (Codable JSON Data) | C+B2+v1 | — |
| `skippedEntries` | `number` | yes | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `BackupManifest` — `src/lib/backup-v2.ts:31-52` (6 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `version` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `appVersion` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `createdAt` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `owner` | `string` | no | `String` | Attr String | C+B2+v1 | — |
| `counts` | `{ decks: number; cards: number; courses: number; modules: number; sessions: number; notebooks: number; notebookPages: number; restorePoints: number; modulePrintPages: number; }` | no | `InlineStruct (see §5)` | Transformable (Codable JSON Data) | C+B2+v1 | — |
| `byteSize` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |

#### `BackupBundle` — `src/lib/backup-v2.ts:54-67` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `kind` | `"knowly-backup"` | no | `"knowly-backup"` | Transformable (Codable JSON Data) | C+B2+v1 | — |
| `version` | `number` | no | `Int` | Attr Integer 64 | C+B2+v1 | — |
| `manifest` | `BackupManifest` | no | `BackupManifest` | — (file format) | C+B2+v1 | — |
| `state` | `AppState` | no | `AppState (recursive)` | — (file format, not an entity) | C+B2+v1 | — |
| `notes` | `NotesBackup` | no | `NotesBackup` | — (file format; → notebook store on apply) | C+B2+v1 | — |
| `localContent` | `CloudLocalContent` | no | `CloudLocalContent` | — (file format) | C+B2+v1 | — |
| `avatar` | `string \| null` | no | `String?` | Attr String? | C+B2+v1 | — |
| `wallpaper` | `string \| null` | no | `String?` | Attr String? | C+B2+v1 | — |

Notes: `CloudLocalContent.skippedEntries` is diagnostic only and is stripped before C/B2 (`cloud-sync.tsx:279-285`,
`backup-v2.ts:104-115`). `BackupBundle.version` >2 must be refused, v1 raw state recognised separately
(`backup-v2.ts:176-259`). `applyBackupBundle` order: state → localContent → notes → avatar → wallpaper
(`backup-v2.ts:277-287`) — native apply must be transactional or replicate the failure semantics.

## 9. Proposed Core Data decomposition (summary; per-field proposal in tables)

Entities: `DeckEntity, QuestionEntity, LearningPathEntity, LearningStageEntity, LearningActivityEntity,
CourseEntity, CourseModuleEntity, CourseLessonEntity, CourseBlockEntity, CourseSourceEntity, ModuleEntity,
CourseProgressEntity, CourseLessonProgressEntity, ModuleProgressEntity, SrsCardEntity, SettingsEntity (singleton),
ProgressEntity (singleton), QuizResultEntity, SavedQuizSessionEntity, SessionSummaryEntity, PromptTemplateEntity,
JournalEntryEntity, TimetableSlotEntity, BinderLabelEntity, CheatSheetEntity (+Section), PaperRecordEntity (+Sitting),
ReadingHighlightEntity, RestorePointEntity, SyncMetadataEntity` + notebook entities (doc 02).
QuestionEntity needs a polymorphic owner (deck / lesson / module / assessment-snapshot) — either one entity with
optional owner relationships + `ownerKind`, or Transformable snapshots for assessment/paper/saved-quiz copies and a real
entity only for deck/lesson/module questions. **Snapshot copies (PaperRecord.questions, SavedQuizSession.pool,
QuizResult.answers) must not be relationships** — they must survive edits/deletes of the originals.
Delete rules: cascade deck→questions/path/SRS, course→modules→lessons→blocks, module→blocks; nullify label links
(labelIds arrays are id lists, not relationships — deleting a label leaves dangling ids today; native should prune on
label delete or tolerate). Uniqueness: `id` unique per entity; SRS unique on stored attributes (ownerId, questionId) — Core Data constraints cover attributes, not relationships;
progress unique on courseId/moduleId/lessonId. Every ordered relationship carries `sortIndex`.

## 10. Key findings / gaps / risks

1. **Backup-v2 leaks device-local + duplicates media**: raw state passed at `settings.tsx:645` puts
   `potatoMode/avatarImage/wallpaper` inside `bundle.state` as well as top-level avatar/wallpaper. Harmless on import
   today (potato/developerMode overridden), but native must strip on export and tolerate on import. (Fix in web app is out of scope here; flagged for Fred.)
2. **v1 asymmetry**: avatar nulled, wallpaper retained in legacy export — preserve or consciously break with a migration note.
3. **Avatar/wallpaper sync as data URLs inside the cloud snapshot** — native file storage must re-encode at the boundary; watch snapshot size/chunking.
4. **`developerMode` and `profileSyncPending` travel** despite being device/transient; import semantics (preserve current) are the only thing keeping developerMode local.
5. **Question is one struct for 9 types** with all-optional type-specific fields; `answer` is always one string. Per-type field relevance + answer encoding (MS/TF/ordering/matching/word-bank) needs the chunk-B audit before Codable design is frozen.
6. **ContentBlockData is an untagged union** — payload shape inferred from `CourseBlock.type`; tolerant decoding required, unknown block types must round-trip (preserve raw JSON) or newer content is destroyed on re-export.
7. **Id-reference arrays everywhere** (masteredIds, bookmarks, suspended, labelIds, linked*Ids, reinforcementQuestionIds, timetable deck/course) with no referential integrity; dangling ids must be tolerated/pruned consistently.
8. **Bidirectional links stored twice** (Deck.linkedModuleIds ↔ Module.linkedDeckIds; Module.notebookId ↔ NotebookMeta.moduleIds; Course/Module/Lesson linkedDeckIds) — pick a source of truth natively or keep both updated transactionally.
9. **Required-vs-optional asymmetries** (Module emoji/isSTEM required vs Course/Deck optional; Course.favorite optional vs Deck.favorite required) — normalize-on-import must supply defaults exactly as `normalizeState` does.
10. **History/results truncation** (200/50, assessments 20) is behaviour, not just storage: league XP depends on `leagueXpByWeek` accumulator surviving.
11. `ReadingHighlight.locationId` composite encoding for courses and `QuizConfig.pauseAutoAdvanceSeconds` null-vs-0 need source confirmation before mapping is final.
12. Legacy fields (`colorTheme`, `customTheme`) must round-trip for old backups even if native UI never shows them.
