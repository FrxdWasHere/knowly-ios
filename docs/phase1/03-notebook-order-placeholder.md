# Notebook page ordering Option A — APPROVED (Fred, 18 Dec 2026)

Decision: explicit `sortIndex` on the notebook page entity, seeded from
existing web `pageIds`.

- `sortIndex` is canonical display order everywhere: editor, thumbnails,
  page numbers, PDF export, bundle export.
- `createdAt` is preserved verbatim as historical metadata; never used
  for ordering after seeding, never rewritten by reorder/insert/duplicate.
- Seeding: pageIds order first (duplicate ids keep first occurrence,
  dangling ids dropped — named deviations from web on-open repair), then
  orphan pages appended in createdAt order with id tie-break.
- Insertion, duplication, deletion, and reordering renormalize sortIndex
  to 0..<count consistently (`NotebookPageOrdering`).
- Bundles export `pages[]` and `pageIds` in display order. This differs
  from web bundle export (createdAt order, which loses reordering on
  re-import) as an **intentional bug fix**: native bundles open correctly
  in the web importer, and web bundles seed correctly in native.
- Backup-v2/cloud compatibility preserved: pageIds written in sortIndex
  order is exactly what web display reads; createdAt untouched.
- Fixtures/tests: `KnowlyTests/reordered-notebook-fixture.json` (synthetic
  reordered notebook) + `NotebookPageOrderingTests` covering seeding,
  export/import round-trip fixed point, web-shaped bundle seeding,
  orphans/dangling/duplicates, and mutation consistency.

Core Data: `NotebookEntity`, `NotebookSectionEntity`,
`NotebookPageEntity` (sortIndex + createdAt) in model v1. Page element
payloads (strokes/text/etc.) are Phase 5.
