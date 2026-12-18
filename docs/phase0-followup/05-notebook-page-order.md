# 05 — Notebook page order: `pageIds` vs `createdAt` (decision for Fred)

Baseline: `~/workspace/work/pr90/repo`. Follow-up to `phase0/02-notebook-schema-mapping.md` §6.1/§10.1.
No native code; nothing here is decided — §7 is a recommendation only.

## 1. The question

A notebook's page order is stored **twice, and the two copies can disagree**:

- `NotebookMeta.pageIds: string[]` (`src/lib/notes/types.ts:167`) — the order the editor displays.
- `NotePage.createdAt: number` (`types.ts:145`) — the order `listPages` returns and bundle export uses.

Which one is authoritative in the native schema: an explicit order index (seeded from `pageIds`),
`createdAt`, or both preserved verbatim (bug-compatible)? The answer decides whether a user's
reordering survives bundle export/import, and what native must write back to cloud/backup so the
web app doesn't see a silently changed order.

## 2. Original web behaviour (evidence)

### 2.1 Display: `pageIds` wins, orphans appended in `createdAt` order
- `listPages(notebookId)` fetches via the `by-notebook` index and sorts **only** by `createdAt`:
  `pages.sort((a, b) => a.createdAt - b.createdAt)` (`src/lib/notes/db.ts:109-114`). No secondary key.
- The editor then re-orders that list by `meta.pageIds`, appending any page not listed in
  `pageIds` (orphans) at the end, in the `createdAt`-sorted order `listPages` returned
  (`src/routes/_authenticated/notes.$notebookId.tsx:431-444`). Same reconstruction in
  `refreshFromDisk` (`notes.$notebookId.tsx:519-526`).
- On open, dangling `pageIds` (pointing at deleted pages) are cleaned and orphans adopted:
  `cleanedPageIds = ordered.map(p => p.id)` is written back if it differs
  (`notes.$notebookId.tsx:445-468`). So opening a notebook **rewrites `pageIds`** to
  "listed pages in `pageIds` order, then orphans in `createdAt` order" — a repair, but also a
  silent normalisation native must replicate or consciously drop.
- Displayed order drives: thumbnail rail + page numbers (`visiblePages` = section-filtered
  `pages`, `notes.$notebookId.tsx:410-412`, numbered at `:2558-2560`), PDF export
  (`exportNotebookPdf(notebook.title, pages, …)`, `:2167-2174`), PNG filename page number
  (`:2153`), study-prompt text order (`collectNotebookText(pages)`, `:2117-2133`).

### 2.2 Reorder UI exists — and writes only `pageIds`
- Yes: Move page up/down buttons on the active thumbnail (`notes.$notebookId.tsx:2569-2585`)
  call `movePage(id, ±1)` (`:1076-1090`), which swaps the page with its neighbour **within the
  active section** in the global `pages` array and persists via
  `touchNotebook({ pageIds: next.map(p => p.id) })`. It does **not** touch either page's
  `createdAt`. There is no drag-to-reorder for pages (drag in that file is element dragging).
- Creation also diverges by design: `addPage` inserts the new page **after the current page**
  (section-aware, `:996-1029`) and `duplicatePage` inserts the copy after its source
  (`:1031-1049`); both write the resulting order to `pageIds` only. The new page's
  `createdAt` is `Date.now()` (`emptyPage`, `types.ts:296-317`; duplicate sets `createdAt: now`,
  `notes.$notebookId.tsx:1033-1041`), i.e. the newest timestamp in the notebook — so
  `createdAt` order puts it **last**, `pageIds` order puts it mid-notebook.
- `removePage` filters the page out and rewrites `pageIds` + bookmarks (`:1051-1074`);
  `movePageToSection` changes only `sectionId` (`:1147-1165`), leaving global order untouched,
  so a page's position within its new section is wherever it already sat globally.
- Notebook creation: `pageIds: []` then `[page.id]` (`notes.index.tsx:705-708, 416`);
  PDF import: `pageIds = pages.map(id)` in PDF order (`notes.index.tsx:258-261`), with
  `createdAt = now + pageNumber` (`src/lib/notes/pdf.ts:168`) — deliberately staggered so the
  two orders agree at birth.

### 2.3 Bundle export/import: reorder is lost on round-trip
- `exportNotebookBundle` (`db.ts:240-253`) embeds the notebook record **verbatim** (so
  `notebook.pageIds` is the displayed order) but sets `pages = await listPages(notebookId)` —
  the `pages[]` array is in **`createdAt` order**. A reordered notebook exports a bundle whose
  two orderings disagree with each other.
- `normalizeImportedBundle` (`db.ts:453-574`) **ignores `rawNotebook.pageIds` entirely**. It
  maps `bundle.pages` in array order, re-ids each page (`:503-532`), preserves each page's
  `createdAt` if numeric (else `now + index`, `:528`), and sets
  `pageIds: pages.map(p => p.id)` (`:548`) — i.e. imported `pageIds` = bundle `pages[]` order.
- Net effect today: export a reordered notebook from web, re-import it (web), and the pages
  come back in `createdAt` order. The user's reordering — and any mid-notebook insertions —
  silently revert. Bookmarks are remapped by id (`:549-554`), so they survive; order does not.
- Import write order is pages-then-notebook (`db.ts:430-441`), so a failed bundle import
  leaves pages under a new notebook ID that does not exist: there is no notebook to open,
  so the editor's on-open orphan adoption (§2.1, which applies to pages missing from an
  *existing* notebook's `pageIds`) cannot recover them (doc 02 §2). Native importer must
  roll back or surface them explicitly.

### 2.4 Backup / cloud: both orders preserved verbatim, neither reconciled
- `exportAllNotes()` returns raw `db.getAll("notebooks")` / `db.getAll("pages")`
  (`db.ts:143-149`) — records verbatim, including each notebook's `pageIds` and each page's
  `createdAt`; the arrays themselves are in IndexedDB key order, which carries no page-order
  meaning. This feeds backup-v2 (`src/lib/backup-v2.ts:96-110`, `assembleBackupBundle`) and
  cloud capture (`src/store/cloud-sync.tsx:275-297`, `captureSnapshot`).
- `replaceAllNotes(backup)` clears both stores and `put`s every record verbatim
  (`db.ts:151-166`). So backup/cloud round-trips preserve the disagreement exactly, and the
  editor's `pageIds`-first reconstruction (§2.1) makes the restored notebook display as before.
  **This is the compatibility floor: native must not "fix" order during backup/cloud
  apply, or a restore changes what the user sees.**

### 2.5 Duplicate timestamps: no explicit tie-break
- `createdAt` is epoch-ms (`Date.now()`), so ties are realistic: rapid page adds, bundle
  import preserving equal timestamps, hand-edited/restored data. (PDF import and missing-
  timestamp import repair avoid ties by construction: `now + pageNumber` / `now + index`.)
- `listPages`' comparator returns 0 for ties; JS `Array.sort` is stable, so tied pages keep
  `getAllFromIndex` order — IndexedDB index order (index key, then primary key `id`). The
  effective tie-break is therefore **page-id lexicographic order**, an accident of storage,
  not a designed rule (`db.ts:111-113`). It only surfaces for orphans (§2.1) and bundle
  `pages[]` order (§2.3), since displayed order comes from `pageIds`.
- Native fetches (Core Data/SQLite) have no equivalent implicit order: any native
  `createdAt` sort **must** add an explicit secondary key or tied pages can shuffle between
  launches/devices.

## 3. Scenarios where the two orders diverge

| # | Scenario | `pageIds` (displayed) | `createdAt` (listPages/bundle `pages[]`) |
|---|---|---|---|
| 1 | Move page up/down (§2.2) | Swapped | Unchanged |
| 2 | Add page while viewing page 2 of 5 | Inserted at position 3 | Last (newest timestamp) |
| 3 | Duplicate page 2 of 5 | Copy at position 3 | Copy last |
| 4 | Bundle export → import (§2.3) | Rebuilt from `pages[]` ⇒ reverts to `createdAt` order | Preserved per page |
| 5a | Orphan page in an *existing* notebook (partial write) | Absent until next open adopts it at the end | Wherever its timestamp falls |
| 5b | Pages from a failed bundle import (notebook never written) | No notebook exists to open — not adopted, not recoverable by opening anything | Wherever its timestamp falls |
| 6 | Dangling `pageIds` entry (page deleted elsewhere) | Cleaned on open (§2.1) | n/a |
| 7 | Equal `createdAt` on ≥2 pages | Explicit | Id-lexicographic accident (§2.5) |
| 8 | Cross-section move, then reorder in new section | Global swap with section neighbour; other sections' pages interleaved between them stay put | Unchanged |
| 9 | Backup/cloud restore (§2.4) | Verbatim | Verbatim — divergence preserved, display unchanged |

Scenarios 1–3 are ordinary user actions, not edge cases: **any notebook where the user has
reordered, inserted, or duplicated a page already has divergent orders.** Scenario 4 means the
web app itself destroys that order on bundle round-trip today.

## 4. Implications for the native schema

- **Explicit order index** (e.g. `sortIndex` on the page entity / ordered relationship, as
  proposed in doc 02 §3/§6.1): one source of truth; reorder/insert/duplicate are index
  rewrites; display, PDF export, and bundle export all read the same order. `createdAt`
  returns to being just a timestamp. Costs: seeding rule on import (§5), index maintenance
  (renumber vs fractional keys), and deciding what to write back into `pageIds`/`createdAt`
  on cloud/backup export so web sees the same display order (writing `pageIds` in index order
  suffices — web display ignores `createdAt` except for orphans).
- **`createdAt` as order**: no new field, but reorder would have to rewrite timestamps
  (swap or re-stamp), destroying true creation times, needing sub-ms/fractional values for
  insert-between, and still needing a tie-break (§2.5). It also cannot represent the current
  displayed order of existing notebooks without rewriting their pages' `createdAt` on first
  import — a silent data change to every reordered notebook, visible to web via bundle
  `pages[]` order and any future created-date UI.
- **Both, verbatim**: native stores `pageIds` array + `createdAt` exactly as web, display
  reconstructs as §2.1. Zero migration risk, but the divergence — including bundle
  round-trip order loss — is inherited forever, and every native consumer must remember
  which order it wants.

## 5. Import/export compatibility rules (any option)

1. **Backup/cloud apply must not silently change displayed order.** Whatever native stores,
   applying a `NotesBackup` and re-exporting it must yield notebooks whose `pageIds`
   (as web would read them) produce the same displayed order as the input — including
   divergent, dangling, and orphan cases (§2.1, §2.4), or the repair must be the same
   on-open repair web performs, not an import-time rewrite.
2. **Bundle export**: web import follows `pages[]` array order and ignores
   `notebook.pageIds` (§2.3). So for a native-exported bundle to open correctly **in web**,
   `pages[]` must be in displayed order — which differs from web's own export
   (`createdAt` order). That is a deliberate, visible improvement, not a silent change, but
   it must be Fred's call: golden-file tests against web export will diff on any reordered
   notebook either way.
3. **Bundle import**: seeding native order from `notebook.pageIds` (when it validly lists
   the bundle's pages) preserves the author's displayed order; seeding from `pages[]`
   reproduces web's lossy result. The two differ exactly when the bundle came from a
   reordered notebook. Pick one explicitly; do not drift into it.
4. **`createdAt` values must round-trip unchanged** in backup/cloud and bundle import
   (web preserves them, `db.ts:528`), even if native order no longer uses them — other
   consumers (and web's orphan/bundle ordering) still read them.
5. Duplicate-`createdAt`, dangling-`pageIds`, duplicate-`pageIds`-entry, and orphan-page
   inputs need a defined native result matching §2.1/§2.5 or a documented deviation.

## 6. Options

### A. Explicit order index, seeded from `pageIds`
Native page entity carries `sortIndex`; on backup/cloud/bundle import it is seeded from
`pageIds` order, orphans appended in `createdAt` (+id tie-break) order, dangling ids dropped
(mirroring §2.1; this dangling-ID handling and duplicate-ID de-duplication are
the deviations §7 records as pending Fred's explicit confirmation). Export writes `pageIds` in index order; bundle `pages[]` also in index
order (rule 2). `createdAt` preserved verbatim, never used for order.
- Pros: single source of truth; reorder/insert/duplicate behave identically in display, PDF,
  bundle; bundle round-trip stops losing order (native↔native and native→web); matches doc 02.
- Cons/risks: bundle `pages[]` order differs from web export (golden diffs; a web→native→web
  bundle trip *changes* order relative to web→web — by preserving the author's order);
  seeding must handle every malformed-`pageIds` case; index renumbering on reorder;
  if Fred later wants web parity bug-for-bug, this is the option that deviates.

### B. `createdAt` canonical; `pageIds` derived
Native sorts by `createdAt` (+ explicit tie-break), derives `pageIds` on export, and
implements reorder/insert by rewriting timestamps.
- Pros: no new schema field; bundle `pages[]` and `pageIds` always agree; matches
  `listPages` as-is.
- Cons/risks: **changes displayed order of every existing reordered/inserted notebook on
  first native import** unless timestamps are rewritten to encode `pageIds` order — which
  falsifies creation times and propagates to web through cloud/backup; insert-between needs
  fractional ms or mass re-stamping; duplicate timestamps make order unstable without an
  invented tie-break; section-scoped reorder (§2.2) becomes timestamp surgery across
  interleaved sections. Highest silent-change risk of the three.

### C. Dual verbatim (bug-compatible)
Native stores `pageIds` + `createdAt` exactly as web; display, bundle export/import, and
on-open repair replicate §2.1–2.3 precisely, including bundle round-trip order loss.
- Pros: zero behavioural change anywhere; backup/cloud/bundle golden tests pass byte-for-byte
  in ordering; decision can be revisited later with data intact.
- Cons/risks: inherits a known data-loss-on-export bug; every native feature (search result
  order, print, share, widgets) must pick an order and document it; divergence can only grow
  as native reorder/insert writes `pageIds` only; eventual migration to A still needed if
  order loss is ever fixed, then with more divergent data.

## 7. Recommendation (approved by Fred — Option A)

**Option A**, because scenarios 1–3 (§3) show `pageIds` is already the order users see and
manipulate — the editor, PDF export, and page numbers all follow it — while `createdAt`
order is only observable through bundle `pages[]`, where it actively destroys user intent on
re-import (§2.3). A preserves displayed order through every path and keeps `createdAt` intact
as data, with two named deviations: (1) bundle `pages[]` in displayed order, which makes
native bundles open *correctly* in the existing web importer rather than incorrectly; and
(2) duplicate `pageIds` entries de-duplicated to first occurrence (web displays a duplicated
entry twice, with no de-duplication on repair), plus dangling IDs dropped at import.
**Approved by Fred** (recorded in PR #2's body): Option A and deviation (1),
display-order bundle export as an intentional bug fix. Deviation (2) —
duplicate-ID de-duplication to first occurrence and dropping dangling IDs at
import — is **not** mentioned in that approval and remains **pending Fred's
explicit confirmation**; do not treat it as approved in the exit checklist. B is the only option
that silently reorders existing notebooks; C is defensible only if bug-for-bug parity
outranks fixing order loss for v1. Sub-decisions bundled with A, also Fred's: bundle-import
seeding from `pageIds` vs `pages[]` (rule 3), and whether on-open orphan adoption/dangling
cleanup (§2.1) is replicated or replaced by import-time repair.

## 8. Tests / fixtures needed either way

Fixtures (small synthetic notebooks, ids/timestamps fixed):
1. Reordered notebook: `pageIds` ≠ `createdAt` order (scenario 1).
2. Mid-notebook insertion + duplicate (scenarios 2–3).
3. Orphan page in an existing notebook not in `pageIds` (adoptable on open, scenario 5a);
   pages from a failed bundle import whose notebook was never written (not adoptable,
   scenario 5b — assert rollback/explicit surfacing, not recovery by opening);
   dangling id in `pageIds`; duplicated id in `pageIds`; empty `pageIds` with pages
   present (scenario 6).
4. Equal `createdAt` on 3+ pages, ids chosen so id order ≠ `pageIds` order (scenario 7).
5. Multi-section notebook with interleaved global order + cross-section move (scenario 8).
6. Web-exported bundle of fixture 1 (notebook.pageIds reordered, `pages[]` in `createdAt`
   order) — the exact §2.3 shape.
7. `NotesBackup` containing fixtures 1+3+4 together (backup/cloud path, §2.4).

Tests:
- Display order after import/open for each fixture, per chosen option.
- Backup/cloud apply → re-export: displayed order unchanged; `createdAt` values unchanged;
  `pageIds` as web reads them unchanged (or diff explicitly approved under A).
- Bundle export → web-import simulation (follow `pages[]`, ignore `pageIds`): order result
  asserted; bundle export → native import: order result asserted; web bundle (fixture 6) →
  native import: seeding rule asserted.
- Reorder/insert/duplicate/delete/section-move operations: resulting order + persisted
  fields; reorder at section boundaries; delete of bookmarked page.
- Tie-break determinism: fixture 4 order stable across relaunch and re-import.
- On-open repair: fixture 3 written-back `pageIds` matches §2.1 (or documented deviation),
  and repair is idempotent (second open writes nothing).

---

## Addendum (hire review, 18 Dec 2026)

- Duplicate `pageIds` entries: web displays the page twice; on-open repair does not de-duplicate. Option A seeding must specify de-duplication (first occurrence recommended) as a named deviation.
- Option A dropping dangling IDs at import (vs web on-open repair) preserves displayed order but changes re-export-before-first-open; named deviation, pending Fred's explicit confirmation (§7).
- Option A should specify accessible reorder (VoiceOver custom actions, position announcements, non-drag alternative) and untrusted-bundle limits (duplicate/huge `pageIds`, sort-index collisions).
