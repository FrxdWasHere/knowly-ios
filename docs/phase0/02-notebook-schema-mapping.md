# 02 — Notebook schema mapping (Knowly Native iOS, Phase 0 chunk A)

Baseline: `~/workspace/work/pr90/repo` (5.3.0, main 6383465 + PR93 fixes, missing only PR92 mobile UI), spec §8.
Sources: `src/lib/notes/types.ts` (329 lines), `db.ts` (574), `audio.ts` (98), `audio-recording.ts` (31), `pdf.ts` (184),
`render.ts` (820, ordering/render semantics). No native code — types, storage and risk proposals only.

**Counts: 16 interfaces (11 persisted schema + NotesBackup + 3 runtime/derived), 117 fields in tables below**
(plus the IndexedDB store/index definitions in §2, which are schema, not fields).

## 1. Shape at a glance

`NotebookMeta` (library card + structure) → `pageIds[]` (order) → `NotePage` (template/size/paper/background) →
`elements[]` (ordered union of 7 element types: stroke, text, sticky, tape, shape, image, audio).
Sections are OneNote-style tabs on the notebook; pages point at a section optionally. Textbook notebooks
(`type:"textbook"`) additionally host modules (`moduleIds`) alongside canvas pages, and notebooks can link to a
course/lesson/deck. Everything is JSON-serializable; media (image/audio/background) are **data URLs inline** today.

## 2. Storage today

| Item | Value | Source |
|---|---|---|
| IndexedDB database | `knowly.notes`, version 1 | `db.ts:12-13` |
| Object store `notebooks` | keyPath `id`, value `NotebookMeta`; indexes `by-updated` (updatedAt), `by-favorite` (favorite) | `db.ts:15-19,57-59` |
| Object store `pages` | keyPath `id`, value `NotePage`; index `by-notebook` (notebookId) | `db.ts:20-24,60-61` |
| Separate from AppState | Own DB; joined only at cloud-capture and backup-v2 assembly (`notes: NotesBackup`) | `cloud-sync.tsx:275-297`, `backup-v2.ts:54-66` |
| Writes | Whole-record `put` per notebook/page, 3 retries with 100/200/400 ms backoff; change listeners notify cloud sync | `db.ts:36-48,84-145` |
| Delete notebook | Transaction: notebook + all pages via by-notebook index | `db.ts:97-109` |
| Replace-all (cloud/backup apply) | Clear both stores, then put every notebook/page in one transaction | `db.ts:156-166` |
| Bundle import write order | Pages first, then notebook (never a notebook claiming missing pages). Pages missing from an *existing* notebook's `pageIds` are adopted on open; a failed bundle import instead leaves pages under a new notebook ID that does not exist, so there is no notebook to open and they are **not** recovered by opening anything — native importer should roll back or surface them explicitly | `db.ts:414-425` |
| PDF import write order | Pages first, then notebook; on failure, already-written pages are deleted (rollback) | `pdf.ts:28-51` |
| Tab sync | BroadcastChannel-style messages (page/notebook updated) — runtime only, not persisted | `tab-sync.ts:12-125` |

Native: notebook store must stay independently migratable/testable from the AppState store (spec §7.3), whether that is
a second Core Data store/configuration or a separate SQLite-backed document store. Incremental page loading is required
(iPhone 8 Plus): never fault in all pages/elements to open a notebook.

## 3. Field-by-field tables

#### `NotebookMeta` — `src/lib/notes/types.ts:156-181` (21 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `title` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `subject` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `emoji` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `tags` | `string[]` | no | `[String]` | Transformable [String] | C (notes) + B2 (notes) + notebook bundle | Order is meaningful; persist sortIndex |
| `favorite` | `boolean` | no | `Bool` | Attr Boolean | C (notes) + B2 (notes) + notebook bundle | — |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |
| `lastOpenedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |
| `pageIds` | `string[]` | no | `[String]` | Relationship → NotePageEntity (ordered, sortIndex) — pageIds is the order source | C (notes) + B2 (notes) + notebook bundle | Authoritative page order (listPages sorts by createdAt instead — conflict, doc 02 §6) |
| `bookmarkedPageIds` | `string[]` | no | `[String]` | Transformable [String] | C (notes) + B2 (notes) + notebook bundle | Id references; dangling-id risk on delete |
| `defaultTemplate` | `PageTemplate` | no | `PageTemplate (String enum)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `sections` | `NotebookSection[]` | yes | `[NotebookSection]` | Relationship → NotebookSectionEntity (ordered, sortIndex) | C (notes) + B2 (notes) + notebook bundle | Order is meaningful; persist sortIndex. Section wire ID is owner-scoped — Core Data uniqueness constraint over stored attributes `(notebookId, wireId)` (owner ID stored on the child; constraints cover attributes, not relationships), no global unique constraint (bundle import keeps section IDs) |
| `type` | `"notebook" \| "textbook"` | yes | `String enum (notebook/textbook)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | notebook\|textbook; missing = notebook (legacy) |
| `moduleIds` | `string[]` | yes | `[String]` | Transformable [String] | C (notes) + B2 (notes) + notebook bundle | Id references; dangling-id risk on delete |
| `linkedCourseId` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Id reference; dangling-id risk on delete |
| `linkedLessonId` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Id reference; dangling-id risk on delete |
| `linkedDeckId` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Id reference; dangling-id risk on delete |

#### `NotebookSection` — `src/lib/notes/types.ts:149-154` (4 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `name` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |

#### `NotePage` — `src/lib/notes/types.ts:122-147` (13 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `notebookId` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Id reference; dangling-id risk on delete |
| `template` | `PageTemplate` | no | `PageTemplate (String enum)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `elements` | `NoteElement[]` | no | `[NoteElement]` | Relationship → NoteElementEntity (ordered, zIndex=sortIndex) or per-page Binary blob (see doc 02 §7) | C (notes) + B2 (notes) + notebook bundle | Order is meaningful; persist sortIndex. Element wire ID is owner-scoped — Core Data uniqueness constraint over stored attributes `(pageId, wireId)` (owner ID stored on the child; constraints cover attributes, not relationships), no global unique constraint (bundle import keeps element IDs) |
| `paperMode` | `NotePaperMode` | yes | `NotePaperMode (String enum)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | Missing = light (legacy); never bulk-rewrite ink |
| `sectionId` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Id reference; dangling-id risk on delete |
| `background` | `string` | yes | `String` | File (managed image) + Attr relative path; data URL only on wire | C (notes) + B2 (notes) + notebook bundle | PDF/image page background data URL (JPEG 0.86 for PDF import) |
| `templateOpacity` | `number` | yes | `Int` | Attr Integer 64 | C (notes) + B2 (notes) + notebook bundle | 0–100, default 100; 0 is deliberate (hidden pattern) |
| `searchText` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Extracted PDF text; typed text indexed separately |
| `createdAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |
| `updatedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |

#### `StrokeElement` — `src/lib/notes/types.ts:18-27` (7 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"stroke"` | no | `"stroke"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `tool` | `"pen" \| "pencil" \| "highlighter"` | no | `String enum (pen/pencil/highlighter)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | pen\|pencil\|highlighter (subset of NoteTool) |
| `points` | `number[]` | no | `[Double]` | Binary Data (packed [Double]/Float32 triples) on element entity | C (notes) + B2 (notes) + notebook bundle | Flat [x,y,pressure] triples, page coords; ≥6 numbers, len%3==0 enforced on import |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `opacity` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |

#### `TextElement` — `src/lib/notes/types.ts:29-42` (12 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"text"` | no | `"text"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `text` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `fontSize` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `bold` | `boolean` | yes | `Bool` | Attr Boolean | C (notes) + B2 (notes) + notebook bundle | — |
| `italic` | `boolean` | yes | `Bool` | Attr Boolean | C (notes) + B2 (notes) + notebook bundle | — |
| `align` | `"left" \| "center" \| "right"` | yes | `String enum (left/center/right)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | — |

#### `StickyElement` — `src/lib/notes/types.ts:44-53` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"sticky"` | no | `"sticky"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `text` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |

#### `TapeElement` — `src/lib/notes/types.ts:55-65` (9 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"tape"` | no | `"tape"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `color` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `revealed` | `boolean` | no | `Bool` | Attr Boolean | C (notes) + B2 (notes) + notebook bundle | Study-tape reveal state persists |
| `label` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |

#### `ShapeElement` — `src/lib/notes/types.ts:67-78` (10 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"shape"` | no | `"shape"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `shape` | `"rect" \| "ellipse" \| "line" \| "arrow"` | no | `String enum (rect/ellipse/line/arrow)` | Attr String (raw value) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | May be negative (line/arrow direction); bounds use abs() |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | May be negative (line/arrow direction) |
| `stroke` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `fill` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `strokeWidth` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |

#### `ImageElement` — `src/lib/notes/types.ts:80-89` (8 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"image"` | no | `"image"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `src` | `string` | no | `String` | File (managed image) + Attr relative path; data URL/URL only on wire | C (notes) + B2 (notes) + notebook bundle | Data URL (downscaled ≤1600px) or URL |
| `alt` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |

#### `AudioElement` — `src/lib/notes/types.ts:91-111` (11 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `id` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Stable string id, keep verbatim |
| `type` | `"audio"` | no | `"audio"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `x` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `y` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `width` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `height` | `number` | no | `Double` | Attr Double | C (notes) + B2 (notes) + notebook bundle | — |
| `src` | `string` | no | `String` | File (managed audio) + Attr relative path; data URL only on wire | C (notes) + B2 (notes) + notebook bundle | Data URL (base64 recording, ~10MB cap) |
| `label` | `string` | no | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | — |
| `durationMs` | `number` | yes | `Int` | Attr Integer 64 | C (notes) + B2 (notes) + notebook bundle | 10-min cap; clamped on import |
| `waveform` | `number[]` | yes | `[Double]` | Transformable [Double] (≤192 stored, 48 nominal) | C (notes) + B2 (notes) + notebook bundle | 0–1 peaks; 48 bars nominal |
| `transcript` | `string` | yes | `String` | Attr String | C (notes) + B2 (notes) + notebook bundle | Manual transcript ≤10,000 chars; feeds study prompts + search |

#### `NotebookBundle` — `src/lib/notes/types.ts:199-205` (5 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `format` | `"knowly-notebook"` | no | `"knowly-notebook"` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `version` | `1` | no | `1` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `notebook` | `NotebookMeta` | no | `NotebookMeta` | Transformable (Codable JSON Data) | C (notes) + B2 (notes) + notebook bundle | — |
| `pages` | `NotePage[]` | no | `[NotePage]` | Relationship → NotePageEntity (ordered, sortIndex) | C (notes) + B2 (notes) + notebook bundle | Order is meaningful; persist sortIndex |
| `exportedAt` | `number` | no | `Date (epoch-ms on wire)` | Attr Date | C (notes) + B2 (notes) + notebook bundle | — |

### Adjacent / derived types

#### `NotesBackup` — `src/lib/notes/db.ts:33-36` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `notebooks` | `NotebookMeta[]` | no | `[NotebookMeta]` | Relationship → NotebookMetaEntity (ordered, sortIndex) | C (notes) + B2 (notes) | Order is meaningful; persist sortIndex |
| `pages` | `NotePage[]` | no | `[NotePage]` | Relationship → NotePageEntity (ordered, sortIndex) | C (notes) + B2 (notes) | Order is meaningful; persist sortIndex |

#### `NoteSearchHit` — `src/lib/notes/db.ts:162-166` (3 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `notebook` | `NotebookMeta` | no | `NotebookMeta` | Transformable (Codable JSON Data) | — (runtime/derived, not persisted) | — |
| `page` | `NotePage` | no | `NotePage` | Transformable (Codable JSON Data) | — (runtime/derived, not persisted) | — |
| `snippet` | `string` | no | `String` | Attr String | — (runtime/derived, not persisted) | — |

#### `ImportPdfProgress` — `src/lib/notes/pdf.ts:47-50` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `page` | `number` | no | `Int` | Attr Integer 64 | — (runtime/derived, not persisted) | — |
| `total` | `number` | no | `Int` | Attr Integer 64 | — (runtime/derived, not persisted) | — |

#### `PdfTruncatedInfo` — `src/lib/notes/pdf.ts:55-60` (2 fields)

| TS field | TS type | Opt? | Native Swift type | Core Data proposal | Sync/backup | Notes/risks |
|---|---|---|---|---|---|---|
| `imported` | `number` | no | `Int` | Attr Integer 64 | — (runtime/derived, not persisted) | — |
| `total` | `number` | no | `Int` | Attr Integer 64 | — (runtime/derived, not persisted) | — |

`NotesDB` (`db.ts:15-25`) is the IndexedDB schema itself (stores/indexes in §2), not a persisted record.

## 4. Constants: templates, sizes, colours, paper

| Constant | Values | Source |
|---|---|---|
| `PageTemplate` (8) | blank, lined, grid, dotted, cornell, checklist, graph, music | `types.ts:15-16,213-222` |
| `PAGE_SIZES` (4) | a4 794×1123, letter 816×1056, square 900×900, wide 1280×800 (page-coordinate units, ~CSS px @96dpi) | `types.ts:207-212` |
| `NOTE_COLORS` (8) | #6d8cff #35c2a1 #f2a65a #e06c9f #9b7bf7 #e35d6a #42a5f5 #8aa35a (notebook/section/cheat-sheet palette) | `types.ts:225-234` |
| `PEN_COLORS` (8) | #1f2937 #2563eb #dc2626 #059669 #7c3aed #d97706 #f8fafc #cbd5e1 | `types.ts:236-245` |
| `HIGHLIGHTER_COLORS` (5) | #fde68a #bbf7d0 #bfdbfe #fecdd3 #e9d5ff | `types.ts:245` |
| `NotePaperMode` | light \| dark; `NOTE_PAPER_PAIR` light paper #fffefa/ink #1f2937, dark paper #201e1a/ink #e7e4de | `types.ts:249-262` |
| `NoteTool` (12, UI-only) | pen, pencil, highlighter, eraser, select, move, text, sticky, tape, shape, image, pan — only pen/pencil/highlighter persist (on StrokeElement) | `types.ts:1-13` |
| Default section | name "Notes", colour = notebook colour, created on repair (`withDefaultSection`) | `types.ts:183-197` |
| New page defaults | `emptyPage`: templateOpacity 100, paperMode as passed (default light), elements [] | `types.ts:296-317` |
| Image downscale | Stored images capped at 1600px max dimension | `render.ts:62-65` |

Paper rules that must survive: legacy pages (no `paperMode`) render **light**; ink is never bulk-rewritten;
exports always render on the light pair with dark-page ink remapped (`render.ts:571-630`); highlighter blends
`multiply` on light paper, `screen` on dark (`render.ts:244-248`); near-black ink (#1f2937, luminance <0.05) is the
only colour nudged on dark paper (`types.ts:285-290`). Template pattern strength `templateOpacity` 0–100 clamped/rounded.

## 5. Bundle / backup / cloud formats

| Format | Shape | Identity semantics | Source |
|---|---|---|---|
| Notebook bundle (single) | `{format:"knowly-notebook", version:1, notebook, pages, exportedAt}` JSON | Import **re-ids everything**: new notebook id, new page ids (bookmarks remapped), title + " (imported)", favorite=false, timestamps=now; section ids **kept**; element ids kept unless missing/invalid | `types.ts:199-205`, `db.ts:226-239,433-574` |
| NotesBackup (in cloud + backup-v2) | `{notebooks: NotebookMeta[], pages: NotePage[]}` | Replace-all apply; ids preserved (account snapshot) | `db.ts:28-32,147-166` |
| Cloud snapshot | `notes` key alongside AppState + localContent; whole-library capture on any notes change | Last-writer snapshot sync, chunked/gzipped with the rest | `cloud-sync.tsx:275-309` |

Import repair (`sanitizeNoteElement`, `db.ts:258-412`) is part of the contract — native importer must replicate:
unknown element type dropped; boxed elements without finite x/y/width/height dropped; stroke needs ≥6 numbers,
len%3==0, all finite, else dropped; defaults pen/#1f2937/width 4/opacity 1, text fontSize 18, sticky #fef3a5,
tape #f8d477/revealed false, shape stroke #1f2937/strokeWidth 2 (invalid shape dropped), image/audio without src
dropped, audio label "Recording", durationMs clamped to 10 min, waveform/transcript normalized (below).
Page repair: template fallback "lined", size fallback A4, paperMode kept only if light/dark, templateOpacity
clamped 0–100 (0 preserved), sectionId kept only if it names an imported section, background/searchText strings only.
Notebook repair: title required (else whole bundle rejected), sections filtered (name trimmed ≤40 chars),
type textbook only if exactly "textbook", linked ids strings only.

## 6. Ordering and z-order (three different orders — do not conflate)

1. **Page order**: `NotebookMeta.pageIds` is the structural order, but `listPages` sorts by `createdAt`
   (`db.ts:111-116`) and bundle export uses `listPages`. Reorder-by-dragging that only rewrites `pageIds` would be
   invisible to `listPages` consumers. Native: single source of truth — `sortIndex` on page, seeded from `pageIds`
   (fall back to createdAt), and export `pageIds` in sortIndex order.
2. **Section order**: array order of `sections[]`; page→section via `sectionId`, missing/unknown ⇒ default (first) section.
3. **Element z-order**: array order of `elements[]` is paint order **except** highlighter strokes, which
   `renderPageToCanvas` hoists and paints **first** (under everything) regardless of array position
   (`render.ts:500-507`). Hit-testing/selection in the editor must be checked against this (chunk B): if selection
   uses reverse array order, a highlighter drawn last is visually bottom but hit-test top. Native: persist `zIndex`
   = array index, replicate highlighter-underlay as a render rule, not by reordering stored data.
   There is no explicit bring-to-front/send-to-back field; reorder = array rewrite.

Coordinates: page space, origin top-left, units = page width/height units (794×1123 for A4). Boxed elements use
x/y/width/height with **possibly negative width/height** (line/arrow direction; bounds normalize with abs,
`render.ts:682-711`). No rotation field anywhere — rotated content cannot round-trip today; do not invent one in v1
native schema without a wire-compat decision. Stroke hit tolerance = 10 + width/2 (segment distance).

## 7. Native mapping proposal

| Web shape | Native proposal | Why / risk |
|---|---|---|
| NotebookMeta | `NotebookEntity` (attrs + ordered relationships to sections/pages) | Library lists sort by updatedAt/favorite — index both |
| NotebookSection | `NotebookSectionEntity` (ordered, cascade with notebook) | Page.sectionId → relationship, nullify on section delete (= default section) |
| NotePage | `NotebookPageEntity` (attrs; background → managed file + relative path) | Fault elements lazily per page |
| NoteElement union | `NotebookElementEntity` single entity: `kind` discriminator + common box attrs + per-kind optional attrs + Binary payload (stroke points) + file refs (image/audio) | One entity keeps z-order trivial and queries simple; alternative per-kind entities complicate ordering/undo. Unknown future kinds: preserve raw JSON payload column for round-trip |
| Stroke points | Packed binary (Float32 triples) in Binary Data, external storage | JSON number[] is the wire format; convert at boundary. Pressure is third component, default 0.5 when missing in render (`render.ts:228`) |
| Image/audio/background src | Managed files in app container, relative path + mime + byte size + dimensions/duration metadata in Core Data | Data URLs inflate cloud snapshot/backup; re-encode to data URL only at C/B2/bundle export. Dedupe by hash is an opportunity (same PDF background repeated) — not current behaviour |
| searchText + text/sticky/tape-label/transcript | Denormalized `searchableText` attr per page (rebuild on element change) + Spotlight/CoreSpotlight optional | Current search scans all pages in memory (`db.ts:179-224`), limit 80; note audio transcript is in `textFromPage` but **not** in `searchNotesInMemory` haystack — inconsistency to resolve |
| Undo/redo, selection, tool state | Runtime only | Not persisted today; do not add to schema |

## 8. PencilKit vs custom canvas — risks

Current stroke model: flat `[x,y,pressure]` triples rendered through perfect-freehand `getStroke`
(size=width, thinning 0.55 pen/pencil / 0 highlighter, smoothing 0.55, streamline 0.5, simulatePressure except
highlighter — `render.ts:220-255`). PencilKit `PKStroke`/`PKDrawing` is an opaque, versioned archive with its own
point model (location, timeOffset, size, opacity, force, azimuth, altitude) and ink types; it is **not** a
serialization of the web triples.

| Risk | Detail |
|---|---|
| Round-trip loss | Web→PencilKit→web cannot preserve exact points/pressure; spec §8.2 requires an adapter without discarding data. If PencilKit is the editor, the web triples must remain the stored source of truth and PKDrawing a derived render cache — or export fidelity is silently degraded. |
| Tool semantics | Pencil (textured, thinning), pen, highlighter (multiply/screen blend, no thinning/simulated pressure) have no 1:1 PKInk equivalents; highlighter-under-everything paint rule (§6) conflicts with a single PKCanvasView layer — boxed elements (text/sticky/tape/shape/image/audio) need a custom layer above/below anyway. |
| Input model | Web strokes are mouse/touch/stylus-agnostic with simulated pressure; iPhone 8 Plus has no Apple Pencil. PencilKit finger-drawing exists but pressure/azimuth will be synthetic — parity tests must use finger input. |
| Geometry | Page coordinate space (794×1123 etc.) vs PKCanvasView content size/zoom; template/background/paper-mode rendering is custom either way. |
| Eraser/selection | Web eraser + element hit-testing (segment distance, bounds) operate on elements; PencilKit eraser operates on its own strokes. Mixed content (erase part of a stroke vs delete element) needs a product decision. |
| Recommendation | **Custom canvas** rendering stored triples (port getStroke outline maths or equivalent) keeps one source of truth, exact bundle/cloud round-trip, and identical export rendering. Use PencilKit only if a spike proves: triples→PK→triples within tolerance, highlighter blend/order parity, and boxed-element layering — with triples still stored. |

## 9. PDF and audio specifics

PDF import (`pdf.ts`): ≤50 MB, ≤100 pages (truncation reported), render scale 1.5, each page rasterized to JPEG
(data URL, quality 0.86) as `NotePage.background`, template "blank", page size = PDF viewport at scale 1,
`searchText` = extracted text (best-effort), `createdAt/updatedAt = now+pageNumber`. **The original PDF is not
retained** — native PDFKit proposal (spec §8.2) is a behaviour change: keeping the source PDF as a managed file
improves quality/search but breaks exact bundle round-trip unless background raster is still exported. Decide explicitly.
Annotations are ordinary elements over the background; there is no PDF-annotation object model to migrate.

Audio (`audio.ts`, `audio-recording.ts`): 10-minute cap (auto-stop), ~10 MB size cap, 1 s MediaRecorder timeslice,
waveform 48 bars (100 ms sampling, peak-per-bucket, 0–1; stored normalization keeps ≤192 values), transcript manual
≤10,000 chars (trimmed; empty ⇒ absent). Recording format is browser MediaRecorder output (typically webm/opus or
mp4/aac by platform) stored as data URL — native must sniff/preserve mime on import and choose an export mime the web
app can play. Duration/waveform/transcript are optional; older elements have none.

## 10. Key findings / gaps / risks

1. **Page order has two sources** (`pageIds` vs `createdAt` sort in listPages/export) — **ruled: Option A approved** (explicit `sortIndex` seeded from `pageIds`, follow-up doc 05 §7); seeding/repair sub-decisions open (§6.1).
2. **Highlighter z-order exception** is render-only; stored order ≠ visual order (§6.3).
3. **All media inline as data URLs** (image/audio/background) — cloud snapshot and backup size, no dedupe, no mime field (must parse data URL header). Native file extraction + re-encode boundary is the biggest notebook migration risk after strokes.
4. **No rotation, no element lock/group, no per-element timestamps** — schema is minimal; native features beyond this need wire-compat decisions.
5. **Bundle import re-ids notebook/pages but keeps section/element ids**; cloud/backup apply preserves all ids. Two identity regimes to implement and test separately. Native identity for sections/elements must therefore be owner-scoped via uniqueness constraints over stored attributes (`(notebookId, wireId)` / `(pageId, wireId)`, owner ID stored on the child) or internal-ID-plus-wire-ID-attribute; no global unique constraint on section/element wire IDs.
6. **Search inconsistency**: transcript feeds study text (`types.ts:318-329`) but not note search (`db.ts:195-203`); tape label is searched, shape/image alt/audio label are not.
7. **Textbook/module/link fields** (`type`, `moduleIds`, `linkedCourseId/LessonId/DeckId`) couple notebooks to AppState entities with dangling-id risk; deleting a module/course does not clean notebook links today (verify in chunk B).
8. **Sanitize-on-import is lossy by design** (drops invalid elements/pages fields) — native importer must match drop/repair decisions or golden bundle tests will diff.
9. `favorite` index in IndexedDB is on a boolean, but booleans are not valid IndexedDB keys: a record with `favorite: true` is stored yet produces no index entry, and `idb` does not coerce it to `1` — so the `by-favorite` index is effectively empty for boolean values. Native indexing the Bool attribute is therefore a (harmless) behaviour difference, not parity.
10. Orphan pages (bundle/PDF import failure, replace-all races) are a known state. Orphan adoption on open only covers pages missing from an *existing* notebook's `pageIds` (mirroring `withDefaultSection` repair); pages left by a failed bundle import sit under a notebook ID that does not exist and are **not** recovered by opening anything — native importer should roll back or surface them explicitly.
