# Phase 5 — Notebooks and media

Spec §8 + §15 Phase 5; UI draft §2.12; Phase 0 notebook schema mapping
(02) and page-order follow-up (05, Option A approved by Fred).
Stacked on Phase 4 (`phase4-courses-modules`); PR base is that branch.
Nothing merged without Fred.

## What shipped

- **Notebook list / sections / pages**: create (title, subject, emoji,
  colour, template, page size), favourite, duplicate, delete; section
  tabs with add/rename/reorder/delete (pages kept, fall back to the
  default section); page grid with rendered thumbnails; page
  add-after/duplicate/delete/bookmark/move-earlier/move-later (within
  section, web `movePage` semantics)/move-to-section, with VoiceOver
  custom actions as the non-drag alternative. `sortIndex` is canonical
  and renormalized `0..<count` on every mutation; `createdAt` is
  historical only (duplicate stamps a new `createdAt`, order never
  reads it).
- **Templates / paper modes**: all 8 templates (blank, lined, grid,
  dotted, cornell, checklist, graph, music), 4 page sizes, light/dark
  paper recorded per page (legacy pages render light, ink never
  bulk-rewritten), pattern strength 0–100 (0 = hidden, preserved).
- **Custom canvas, not PencilKit**: stored `[x, y, pressure]` triples
  are the source of truth and render directly. Pen/pencil/highlighter
  with web palettes, width, opacity; highlighter hoists under all
  elements (multiply on light paper, screen on dark — web render.ts);
  eraser (whole-element, segment-distance hit rule `10 + width/2`);
  selection with drag-move and resize handle; shapes
  (rect/ellipse/line/arrow, signed width/height preserved); finger
  drawing with simulated pressure, stylus force when present,
  coalesced touches, two-finger pinch/pan, pan tool, zoom reset.
  Committed ink renders in one Canvas, the live stroke in a separate
  overlay, so drawing never re-renders the whole page; pages load per
  notebook on open (incremental), thumbnails lazy, image cache capped
  and cleared on memory warning (A10 rule).
- **All 7 element variants editable**: stroke (tool/colour/width/
  opacity), text (content/size/bold/italic/align/colour), sticky
  (text/colour), tape (label/revealed/colour; tap toggles reveal),
  shape (kind/stroke/fill/width), image (alt text), audio
  (label/manual transcript). Z-order bring-forward/send-backward,
  duplicate, delete; Objects list names every element (accessible
  path). Undo/redo snapshot stack, depth 50, payloads not bitmaps.
- **PDF import/annotation (PDFKit)**: ≤50 MB, ≤100 pages with
  truncation notice, progress semantics via plan math; each page
  rasterized scale 1.5 on white, JPEG 0.86, as page `background`,
  template blank, size = PDF page size, `searchText` extracted —
  the web raster-background behaviour. Annotations are ordinary
  elements overlaid on the background and round-trip in bundles;
  the PDF itself is never modified. Source PDF is additionally
  retained as a managed file with a device-local index (never in the
  wire payload) for PDFKit viewing/navigation.
- **Audio**: record (AAC .m4a, mic permission string in project.yml),
  10-minute auto-stop cap, 100 ms peak sampling → 48-bar waveform,
  playback from element chip, manual transcript (typed/pasted, ≤10,000
  chars). No speech-to-text is invented or implied.
- **Search / study text**: page-text search (typed, sticky, tape
  label, transcript, PDF `searchText`; notebook title excluded, web
  rule) with snippets and page numbers; study-text extraction in
  display order with `--- Page N ---` headers; summary/flashcard/quiz
  prompt share/copy.
- **Bundle import/export**: sanitize-on-import replicated from web
  `db.ts` (repair-or-drop, defaults, caps); import re-ids
  notebook/pages, keeps section/element ids, remaps bookmarks,
  seeds order from `pageIds` (Option A); export writes `pageIds` and
  `pages[]` in display order. Import persists in one Core Data save —
  a failed import leaves no orphan pages (web gap fixed).
- **Media file-backed**: image/audio/background bytes live in the
  Phase 2 file service (media area, content-addressed, deduped);
  payloads carry `knowly-media:<file>` refs locally and re-encode to
  data URLs at bundle/backup boundaries. Backup import extracts,
  backup export resolves. Inserted images downscale to 1600px
  (PNG stays PNG, else JPEG 0.85). Remote http(s) image srcs pass
  through untouched.
- **Autosave**: debounced; meta + pages + sections persist in one
  Core Data save, so an interrupted autosave cannot leave `pageIds`
  claiming unsaved pages or a half-renumbered `sortIndex`.

## Deviations / decisions (named)

1. Bundle `pages[]` in display order, not web's createdAt order —
   approved intentional bug fix (Option A); native bundles open
   correctly in web's importer, web bundles keep author order here.
2. Duplicate `pageIds` entries de-duplicated (first wins), dangling
   ids dropped at import, orphans appended in bundle order.
3. Audio transcripts are searchable (web `audio.ts` promises it;
   `db.ts` haystack omitted it — inconsistency resolved toward the
   promise, Phase 0 doc 02 §10.6).
4. Source PDF retained locally for PDFKit viewing (web discards it);
   raster background remains the wire representation, so bundle/
   backup round-trips are unchanged. The local index is device-only
   and does not sync — a synced notebook keeps its raster pages.
5. Stroke rendering approximates perfect-freehand (thinning 0.55
   pen/pencil, 0 highlighter) with variable-width segments; stored
   triples are never altered, so export fidelity is exact even where
   outline rendering differs slightly from web.
6. Eraser deletes whole elements (web element model); it does not
   split strokes. Highlighter hit-testing uses array order (topmost
   first) although it paints underneath — web ambiguity kept and
   documented in code.
7. Flashcard/quiz study prompts are self-contained text (web builds
   them through `prompt.ts` schema machinery); summary prompt is
   verbatim. Prompt Forge proper is Phase 6.
8. WebM/Opus audio recorded in web browsers may not decode in
   AVAudioPlayer; playback surfaces an error and the label/transcript
   remain. Native recordings are AAC .m4a, which web can play.
9. Untrusted-bundle limits added: ≤2000 pages, ≤10000 elements/page,
   ≤300000 stroke numbers/element.

## Stubs / not in Phase 5

- Handwriting recognition (Vision, UI draft [P] proposal): not built;
  study text is typed/transcript/PDF text only, stated in UI.
- Textbook module hosting UI (moduleIds/linked ids preserved in
  payload and shown as counts; opening linked modules is later).
- Notebook print/PDF export of pages: Phase 6 Print Studio.
- Cloud sync of notebooks: Phase 7 (payload + data-URL boundary are
  ready; media refs never leave the device).
- Physical-device drawing/performance validation: outstanding,
  separate from CI/simulator (docs/phase1/04). Simulator screenshots
  are `phase5-*` attachments from Phase5ScreenshotTests.

## Tests

`Phase5GoldenTests`: constants/paper, sanitize repair/drop, reordered
bundle fixture (`Fixtures/Notebooks/reordered-bundle.json`: pageIds ≠
createdAt, duplicate + dangling ids, orphan page, all 7 variants,
unknown/bad elements) import seeding + export round-trip, search
(incl. transcript) + study prompts, audio/PDF rule math, hit-test/
simplify/undo, media extract/resolve/dedupe, store page ops keeping
sortIndex consistent across reload + bundle round-trip, PDF import
creating an annotated raster page with searchable text.
