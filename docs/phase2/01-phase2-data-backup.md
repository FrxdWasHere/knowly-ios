# Phase 2 — Data and backup compatibility (spec §15)

Stacked on `phase1-foundation` (PR #2). Local-first; no backend touched.

## What shipped
- **Core Data model v2** (`Knowly 2.xcdatamodel`, lightweight migration
  from v1: only optional attributes/entities added). Entities store
  verbatim JSON payloads (`payloadJSON`) + extracted query columns
  (id/title/sortIndex/dates). AppState residual (settings/progress/
  history/journal/…) lives in `LibraryStateEntity`; decks/courses/
  modules/cheatSheets/notebooks/pages/restore points are entities.
  Unknown fields survive round-trips by construction.
- **Repositories** (`CoreDataLibraryStore`): deck/course/module/notebook
  CRUD (upsert by id), ordered notebook pages, whole-library snapshot,
  single-transaction replace-all.
- **File storage** (`FileStorageService`): Application Support areas
  media/recovery/quarantine/staging, atomic writes, traversal guard,
  data-URL boundary conversion for backup media.
- **Backup-v2 codec** (`BackupV2`): parse/preview/encode mirroring web
  `src/lib/backup-v2.ts` @ 4232b19 (envelope, counts, error strings,
  compact `byteSize` quirk, replace-only).
- **Import** (`BackupImportService` + `BackupSettingsView`): preview
  (owner/date/app version/counts/warnings) → confirm replace →
  pre-import recovery point file → staged file → one Core Data
  transaction → count verification. Corrupt input never mutates.
- **Corruption quarantine**: a store that fails to load is moved intact
  to `KnowlyFiles/quarantine/` (never deleted/overwritten), fresh store
  created, error surfaced; restore from backup is the recovery path.
- **JSON schema validation** (`SchemaValidation`): deck/course/module/
  question-pack ported from web Zod schemas incl. per-type question
  rules and web wording. Validation only; object building is Phase 3/4.
- **Notebook Option A**: `sortIndex` seeded from `pageIds` on import
  (orphans appended by createdAt), `pageIds` + `pages[]` exported in
  display order, `createdAt` untouched. Reordered fixture F-01a proves it.

## Disclosed deviations (pending Fred where noted)
- **D-POTATO-1 — IMPLEMENTED as stripping.** Native export strips
  `state.settings.potatoMode` and restore-point copies; import ignores
  the field and preview warns when present. Rationale: Fred's standing
  rule (Potato device-local, never synced/backed up) + every other web
  boundary strips it; only web backup-v2 export leaks it (fixture
  F-14a documents the leak). Formal D-POTATO-1 approval still Fred's;
  flipping to preserve-and-flag is a one-line change in `BackupV2.encode`.
- **D-PREVIEW-1**: preview counts recomputed from payload, manifest
  mismatch warns (web trusts lying counts, F-11c).
- **D-STRICT-1**: damaged internals (garbage/duplicate/orphan, F-17)
  rejected pre-mutation with a problem list (web shallow-parses/repairs).
- Avatar/wallpaper duplication (D-MEDIA-1): preserved as-is in Phase 2
  (top-level + state copy both round-trip); no collapsing.

## Fixtures (21)
`KnowlyTests/Fixtures/BackupV2/` + `manifest.json` provenance/hashes.
Class A2 ×5 (real web `buildBackupBundle` over sample-seed subsets;
storage-gather bypassed and disclosed — no A1 claim), Class B ×13
(scripted mutations, `Fixtures/generate_derived.py`), Class C ×3
(synthetic-negative, never format evidence). Baseline web commit
4232b19 (tree inspected); main e12f1dc was not present in local trees,
so the 4232b19→e12f1dc delta is unverified. Harness preserved at
`Fixtures/backup-fixture-harness.test.ts.txt`. F-01b/F-16 remain
generate-on-demand (not committed). Import-schema fixtures in
`KnowlyTests/Fixtures/Imports/` (synthetic, labelled).

## Stubbed / not in Phase 2
Study/grading/SRS (P3), course/module readers+editors (P4), notebook
canvas/media editing (P5), Prompt Forge/print (P6), Supabase/auth/sync/
social (P7). Schema validators return errors/warnings only.
Physical iPhone 8 Plus / iOS 16 validation remains outstanding;
CI simulator ≠ device validation.
