# Knowly Native iOS — Phase 0 Follow-up
## 03 · Backup-v2 fixture acquisition + validation plan (spec §9)

- **Status: plan only.** No fixtures generated, no native code, no contract change.
  Nothing in this plan silently alters the backup-v2 format; every place where
  native behaviour would differ from current web behaviour is labelled a
  **disclosed deviation** and left for Fred's ruling (§8, §11).
- **Inputs:** `phase0/03-backup-v2-fixture-inventory.md` (the 17-fixture proposal
  refined here), `phase0/01-appstate-field-mapping.md` (Potato/device-local,
  B2/v1/cloud stripping table), `phase0/02-notebook-schema-mapping.md` (inline
  data-URL media, replace-all notes apply), spec §9.1–9.5.
- **Baseline tree inspected:** `~/workspace/work/pr90/repo`, app version
  **5.3.0** (`package.json`). ⚠️ **Pin discrepancy to resolve before any
  generation:** the inventory cites main `6383465` + PR93 fixes; the tree as
  inspected is at `4232b19` ("Fix CodeRabbit findings on #93 (round 3)").
  Fixtures must be generated from one named commit, recorded per fixture
  (§6) — generation does not start until Fred/the parent confirms which
  commit is the fixture baseline. Do not mix fixtures from both.
- **Stale-copy warning honoured:** `~/workspace/sample-profile.ts` is **not**
  used. The only seed source is the in-repo `src/lib/sample-profile.ts`.

---

## 1. The core distinction: three fixture classes

The single most important rule in this plan: a fixture's **class** is recorded
in its provenance (§6) and its directory (§9), and no fixture may be presented
as something it is not. A hand-mutated file must never be cited as "what the
web app produces", and a source-generated file must never be quietly edited.

| Class | Meaning | Trust claim it can support |
|---|---|---|
| **A — source-generated** | Produced by running current TS backup code over synthetic seed data. Two sub-classes below. | "This is byte-for-byte what this commit of the web code emits for this seed." |
| **B — derived mutation** | A class-A fixture with one scripted, recorded mutation applied (field removed, version bumped, counts falsified…). | "This is a real bundle with exactly this one recorded change." |
| **C — synthetic-negative / hand-written** | Written by hand or by a small script from scratch; never passed through the exporter. Corrupt JSON, wrong `kind`, garbage internals, etc. | "This tests rejection/repair behaviour only." **Never** evidence about the real format. |

### Class A sub-classes (the honesty gradient inside "source-generated")

- **A1 — full assembly path.** `assembleBackupBundle(state, appVersion)`
  gathers notes/localContent/avatar/wallpaper from storage exactly as
  Settings does. This is the only class that can pin gather-time behaviour:
  `skippedEntries` stripping, restore-point Potato stripping via
  `exportCloudLocalContent`, avatar/wallpaper top-level placement.
- **A2 — pure builder path.** `buildBackupBundle(parts)` with `parts`
  constructed in the harness from seed builders. Envelope, manifest, counts
  and `byteSize` are genuinely source-generated; the storage-gathering step
  is bypassed and that bypass is disclosed in provenance. A2 is the workhorse
  (deterministic, no IndexedDB needed); A1 is required for at least F-01 and
  F-14 so the gather path itself is pinned once.

Anything that cannot be A1/A2 is B or C. In particular, **all** corrupt,
future-version, missing-field, lying-manifest and damaged-internals fixtures
are B/C by construction — the current exporter cannot emit them, and the plan
must not pretend otherwise.

---

## 2. Exact code surface the harness will call (verified by inspection)

All paths in the baseline tree. These are the only sanctioned entry points;
the harness must not reimplement envelope/manifest/count logic.

| Function | File | Role in fixture generation |
|---|---|---|
| `assembleBackupBundle(state, appVersion)` | `src/lib/backup-v2.ts` | A1 generation (gathers via the four loaders below, strips `skippedEntries`, delegates to builder) |
| `buildBackupBundle(parts: BackupBundleParts)` | `src/lib/backup-v2.ts` | A2 generation; computes manifest, counts, `byteSize` (compact-JSON length — see §7.3) |
| `parseBackupBundle(text)` | `src/lib/backup-v2.ts` | Validation leg: every A/B fixture must parse with the recorded expected result; C negatives must fail with the recorded error |
| `describeBackupPreview(preview)` | `src/lib/backup-v2.ts` | Pins preview text per fixture |
| `applyBackupBundle(bundle, deps)` | `src/lib/backup-v2.ts` | TS round-trip leg with capturing mock `BackupApplyDeps` (§7.2) |
| `BACKUP_BUNDLE_VERSION` (= 2) | `src/lib/backup-v2.ts` | Version pin; harness asserts it equals 2 before generating |
| `buildSampleProfile(now)` | `src/lib/sample-profile.ts` (120,863 lines) | Synthetic lived-in `AppState` seed; display name "Alex Rivera", fictional school. Takes `now` — determinism hook (§5.2) |
| `buildSampleNotebooks(now)` | `src/lib/sample-notebooks.ts` | Synthetic `NotebookBundle[]` seed (nb-bio-lab, nb-math…); harness flattens to `NotesBackup {notebooks, pages}` |
| `DEFAULT_STATE` / `DEFAULT_SETTINGS` / `STATE_VERSION` (= 9) | `src/lib/defaults.ts` | Empty-library seed (F-13), restore-point `data` base |
| `exportAllNotes()` / `replaceAllNotes()` / `putNotebook()` / `putPage()` | `src/lib/notes/db.ts` | A1 seeding + gather of `knowly.notes` IndexedDB |
| `exportCloudLocalContent()` / `saveRestorePoints()` / `replaceCloudLocalContent()` / `stripRestorePointDeviceSettings()` | `src/lib/cloud-local-content.ts` | A1 seeding + gather; restore-point Potato stripping |
| `loadAvatar()` / `saveAvatar()` | `src/lib/avatar-store.ts` | A1 avatar gather/seed (`knowly-assets` IDB) |
| `loadWallpaper()` / `saveWallpaper()` | `src/lib/wallpaper-store.ts` | A1 wallpaper gather/seed |
| `withoutDeviceLocalSettings(state)` | `src/store/knowly.tsx` | Reference for what stripping *should* look like; used only to build the F-14 comparison expectation, **not** applied to A-class output |
| `exportState` (store method) | `src/store/knowly.tsx` | v1 legacy fixture F-12 generation (raw-state JSON, Potato stripped, `avatarImage: null`, wallpaper kept) |

Settings download serialisation to replicate exactly:
`JSON.stringify(bundle, null, 2)`, filename pattern
`knowly-full-backup-YYYY-MM-DD.json` (`src/routes/_authenticated/settings.tsx:645-649`).
Fixtures are frozen in that pretty-printed form because that is the file a
user actually holds; compact form is used only inside `byteSize` verification.

Existing in-code fixture (`parts()` in `src/lib/backup-v2.test.ts`, 7 tests)
is a stub with cast partial objects — useful as a harness skeleton, **not**
promotable to a golden file.

---

## 3. Refined fixture list (the inventory's 17, classed and tightened)

IDs F-01…F-17 are kept from the inventory so cross-references survive.
Refinements: every fixture gets a class; F-01 splits into a committable
trimmed form and the full-sample form (size, §3.1); F-16 becomes
generate-on-demand (§9.3); multi-variant fixtures get lettered sub-variants,
each its own file with its own provenance entry.

| # | Fixture | Class | Seed / derivation | Expected result (TS today) |
|---|---|---|---|---|
| F-01a | Current v2 full backup, **trimmed-but-closed** sample subset (decks+courses+modules+history+notes+restore points+print pages+avatar+wallpaper all non-empty) | **A1** (one A2 twin optional) | `buildSampleProfile(FIXED_NOW)` subset per §3.1 + `buildSampleNotebooks(FIXED_NOW)` + seeded restore points/print pages/media | Parses; preview counts match manifest; round-trips (§7) |
| F-01b | Current v2 full backup, **entire** sample profile | **A2**, generate-on-demand, not committed if over size cap | Full `buildSampleProfile(FIXED_NOW)` | Parses; size/perf datapoint; feeds F-16 sizing |
| F-02 | Signed-out / no cloud account, owner `""` (and variant F-02b: local display name only) | **A2** | `DEFAULT_STATE`-derived small state, `displayName` cleared | Parses; owner empty in preview |
| F-03 | Notebooks with attachments: image + audio elements, PDF/image `background` data URL, all 7 element kinds, sections, textbook notebook with `moduleIds`, dark `paperMode` page | **A2** (notes part hand-seeded into `parts`, envelope source-generated; disclose) — A1 variant if IDB shim lands | Sample notebooks + harness-added elements with tiny deterministic media (§5.3) | Parses; media data URLs well-formed; IDs/refs intact |
| F-04 | ≥2 restore points, one whose `data.settings` carries `potatoMode: true` pre-export | **A1** (stripping happens in `exportCloudLocalContent`, so A2 would not pin it) | Seed `studyforge.snapshots.v1`, gather | Exported restore points have **no** `potatoMode` key |
| F-05 | Module print pages, ≥2 modules, multi-page, one empty-string page | **A1** preferred, A2 acceptable with disclosure | Seed `knowly.module-print-pages.v1.*` | `manifest.counts.modulePrintPages` = module count, not page count |
| F-06a/b | Custom avatar + wallpaper (tiny real PNG data URLs) / null + null | **A1** (a), **A2** (b) | Seed `knowly-assets`; nulls for b | Top-level media present/absent; note state-blob duplication if seed carries it |
| F-07a/b/c | Corrupt: truncated F-01a; non-object JSON (`[]`, `"x"`); empty file | **C** (a is B-derived truncation — label B; b/c are C) | Scripted truncation / hand-written | Rejected, exact error string recorded; library untouched (native leg) |
| F-08 | Future version (`version: 3`, manifest version 3) | **B** | Mutate F-01a | Rejected "newer Knowly (v3)…" |
| F-09 | Unknown optional fields: extra top-level, manifest, deck fields; `localContent.skippedEntries` present | **B** | Mutate F-01a | Parses today; record which unknowns survive TS apply/re-export — pins native forward-compat decision |
| F-10a–e | Missing required field, one per file: no `state.decks`, no `notes.pages`, no `localContent.restorePoints`, no `version`, wrong `kind` | **B** | Mutate F-01a per variant | Each rejected with its recorded error; no partial apply |
| F-11a–c | Missing manifest / garbage manifest / lying `counts` + wrong `byteSize` | **B** | Mutate F-01a | Parses today; preview falls back to payload counts (a/b) or trusts lying counts (c) — native must match or deviate disclosed |
| F-12 | v1 raw-state backup | **A** via store `exportState` logic over sample subset (if store harness proves heavy, A2-equivalent: replicate the three documented transforms and disclose — never hand-write) | Sample subset | `parseBackupBundle` reports legacy; Settings path imports state-only |
| F-13 | Empty library v2 (all counts zero, media null) | **A2** | `DEFAULT_STATE` + empty notes/localContent | Parses; replace-with-empty behaviour pinned |
| F-14a | **Potato leak document:** state with `potatoMode: true` exported exactly as web emits it | **A1** (Settings path: raw state into `assembleBackupBundle`) | Sample subset, Potato on | File **contains** `state.settings.potatoMode: true`; restore points in same file do not. See §8 |
| F-14b | Same seed, Potato off / never-set | **A1** | As above | Field present as `false` (or as seeded); import ignores either way |
| F-15 | Round-trip master — not a separate file: F-01a driven TS → native → native export → TS | — (procedure, §7.4) | Frozen F-01a | Semantic equality per §7.4 |
| F-16 | Large bundle, restore-point-heavy, >10 MB JSON | **A2, generate-on-demand only** (§9.3) | Scripted replication of sample decks/restore points with sequential IDs | Parses; drives staged-apply/quota tests; hash + generator committed, file not |
| F-17a–c | Damaged internals: garbage deck objects / orphan page (`notebookId` unknown) / duplicate IDs | **B/C — synthetic-negative, labelled as such** | Mutate F-01a | **Expected result undecided** — TS today: shallow parse accepts, `normalizeState` repairs state, notes unvalidated. Fixture exists to force the native leniency decision (§11), not to prejudge it |

### 3.1 Why F-01 splits

`buildSampleProfile` is a 120,863-line lived-in profile (25 decks, 23 courses,
23 modules, 12 weeks of history per its docstring). Frozen whole, F-01 would
likely be multi-megabyte before restore points — a poor everyday test fixture
and a repo-size problem (§9). So:

- **F-01a (committed, everyday):** a deterministic subset — proposed starting
  point: 2 decks, 1 course, 1 module, trimmed history/results — selected by
  explicit ID allowlist in the harness, **with referential closure checked**
  (courseProgress/moduleProgress/labels/highlights pointing at removed
  entities must be pruned by the harness and the pruning recorded; a subset
  with dangling references would silently become a class-B damaged fixture).
  Subsetting seed content does not demote the class: content is still
  seed-generated and the envelope/manifest are still built by
  `buildBackupBundle`/`assembleBackupBundle` — but the allowlist + pruning
  rules are part of provenance.
- **F-01b (full):** generated on demand for size/perf and as F-16's base;
  committed only if it fits the §9 caps, which is not expected.

---

## 4. Synthetic-data rule (absolute)

- Seeds come **only** from `buildSampleProfile`, `buildSampleNotebooks`,
  `DEFAULT_STATE`, and harness-invented filler with `fixture-` prefixed IDs.
- **Never** Fred's real library, never a real backup file, never content
  copied from his decks/notes, never his display name/email/school.
  The sample profile's persona ("Alex Rivera", "Riverside High School") is
  fictional seed data — still privacy-reviewed per §10 because it ships in
  the iOS repo.
- Harness runs against a throwaway profile/storage only. It must be
  impossible for the harness to read a real `knowly-db`/`knowly.notes`
  database: node-environment harness with stubbed storage (§5.1) satisfies
  this by construction; a browser-seeded manual export does not and is a
  last resort requiring explicit approval.

---

## 5. Generation method, step by step

### 5.1 Harness shape (decision + fallback)

**Recommended:** a script in the **web repo** (proposed
`scripts/generate-backup-fixtures.ts`, run with the already-present `tsx`),
on a dedicated branch/PR, output copied into the iOS repo's `Fixtures/`
tree with provenance. Rationale: `@/` alias, seed builders and backup code
live there; a cross-repo import from knowly-ios would be fragile and
unversioned. The script is a fixture tool, not product code — it must not
change any `src/` behaviour.

- A2 fixtures: pure calls, no storage. Straightforward under `tsx`.
- A1 fixtures: `assembleBackupBundle` reaches IndexedDB (`exportAllNotes`,
  `loadAvatar`, `loadWallpaper`) and localStorage/storage fallbacks
  (`exportCloudLocalContent`). Node has neither. Options, in order:
  1. **In-memory stubs** following the existing test patterns
     (`cloud-local-content.test.ts` stubs `localStorage` and mocks
     `@/lib/storage`; `notes-bug-bash2.test.ts` stubs `indexedDB`).
     A minimal IDB shim covering open/transaction/getAll/put/clear for the
     three databases is harness code, disclosed in provenance.
  2. **Vitest harness** (`environment: "node"` already configured) reusing
     `vi.stubGlobal`/`vi.mock`, writing files from a dedicated
     non-CI test file. Acceptable; file-writing tests must be excluded
     from the normal suite by name/flag.
  3. Adding a `fake-indexeddb` devDependency — cleaner shim, but a
     dependency change to Fred's repo: needs his explicit approval.
  4. Manual seeded-browser export — non-deterministic, real-profile risk:
     last resort only, and the fixture is then labelled A1-manual with
     reduced trust.
- Whichever route: the harness **asserts before generating** —
  `BACKUP_BUNDLE_VERSION === 2`, `STATE_VERSION === 9`, baseline commit
  matches the pinned value (§6), working tree clean for `src/`.

### 5.2 Determinism (byte-identical regeneration is the acceptance test)

- **Fixed clock:** one constant, e.g. `FIXED_NOW = Date.UTC(2026, 0, 15, 12, 0, 0)`,
  passed to `buildSampleProfile(FIXED_NOW)` / `buildSampleNotebooks(FIXED_NOW)`
  (both already accept `now`; all their timestamps derive from it — verified
  no `Math.random`/`crypto.randomUUID` in the seed builders beyond the
  default parameter). `Date` is frozen in the harness (stub `Date.now` and
  no-arg `new Date()`) so `manifest.createdAt` is fixed. `appVersion` is read
  from `package.json`, not hardcoded, and recorded.
- **IDs:** seed IDs are already deterministic (`deck-bio`, `nb-bio-lab`, …).
  Harness-created entities use sequential `fixture-…-001` IDs. No UUIDs,
  no randomness anywhere; if a future seed introduces randomness, generation
  halts until it is seeded or the fixture is reclassed.
- **Ordering:** preserve source array order; do not sort bundle content
  (sorting would make the fixture differ from a real export). Serialise
  exactly as Settings does: `JSON.stringify(bundle, null, 2)` + one
  trailing newline (recorded; the newline is a file-freezing convention,
  disclosed, and `byteSize` verification accounts for it — §7.3).
- **Regeneration check:** run harness twice into temp dirs; `diff -r` must
  be empty. Then regenerate-and-compare against committed fixtures in CI or
  pre-merge check for the iOS repo (hash comparison, §6) so silent drift
  between web code and frozen fixtures is caught, not discovered.

### 5.3 Media filler (avatar/wallpaper/attachments)

Tiny, deterministic, licence-clean bytes generated by the harness:
1×1 PNG (fixed base64) for avatar, small solid PNG for wallpaper/image
element, a few hundred ms of silent WAV (or the smallest valid container the
notebook audio element accepts) for audio, a minimal one-page PDF or PNG
for page `background`. Each recorded in provenance with byte length and
SHA-256. No stock photos, no real recordings, no EXIF (generated bytes have
none — verified in §10).

### 5.4 Mutation step (class B)

Mutations are **scripted transforms** in the harness (delete key, set
version, falsify counts…), each named (`mutate:remove-state-decks`) and
recorded in provenance with the parent fixture's hash. Hand-editing a frozen
file is forbidden — if it isn't reproducible from parent + named transform,
it is class C and labelled so.

---

## 6. Provenance metadata (per fixture, machine-readable)

One `Fixtures/BackupV2/manifest.json` in the iOS repo, one entry per file:

```jsonc
{
  "id": "F-01a",
  "file": "source/f01a-full-trimmed.knowly-backup.json",
  "class": "A1",                    // A1 | A2 | B | C
  "specRows": ["9.4:current-v2-full", "9.5:round-trip"],
  "generator": {
    "repo": "knowly (web)",
    "commit": "<full SHA of pinned baseline>",
    "appVersion": "5.3.0",
    "bundleVersion": 2,
    "stateVersion": 9,
    "entryPoint": "assembleBackupBundle",   // or buildBackupBundle / mutate:<name> / hand-written
    "harness": "scripts/generate-backup-fixtures.ts @ <commit>",
    "fixedNow": "2026-01-15T12:00:00.000Z",
    "seed": "buildSampleProfile+buildSampleNotebooks, allowlist v1 (ids listed in harness)",
    "storageStubs": ["indexedDB-shim", "localStorage-map"]   // A1 only; [] for A2
  },
  "parent": null,                   // B: { "id": "F-01a", "sha256": "…" }
  "generatedAt": "<date generation ran>",   // provenance only; not in fixture bytes
  "sha256": "<hash of frozen file>",
  "bytes": 123456,
  "expected": {
    "parse": "ok",                  // or exact error string
    "previewText": "2 decks, … — replaces your current library?",
    "counts": { "decks": 2, "cards": 0, "courses": 1, "modules": 1,
                "sessions": 0, "notebooks": 2, "notebookPages": 3,
                "restorePoints": 2, "modulePrintPages": 2 }
  },
  "privacyReview": { "reviewer": "…", "date": "…", "checklist": "§10 pass" },
  "notes": "Potato field present by design — see deviation D-POTATO-1"
}
```

Rules: hash mismatch = fixture is not the fixture (fail loudly, never
"update the hash to match" without regenerating + re-review). Regeneration
from a newer web commit creates a **new provenance generation** (old entries
kept in git history; manifest records superseded-by), never an in-place
silent refresh.

---

## 7. Validation pipeline

### 7.1 Pre-freeze (TS side, at generation time)

For every fixture, before it is committed anywhere:

1. `parseBackupBundle(fileText)` result equals `expected.parse` exactly
   (including exact error strings for B/C negatives).
2. **Independent manifest recount:** a small verifier (not reusing
   `buildBackupBundle` internals) recomputes all nine counts from the
   payload using the inventory §1.2 derivations — including the two traps:
   `modulePrintPages` counts modules, `sessions` counts retained
   `history.length`. A-class fixtures must match manifest exactly;
   F-11c must mismatch in exactly the recorded way.
3. `describeBackupPreview` output recorded and matched.
4. Referential closure scan (F-01a subset especially): every
   `page.notebookId`, `notebook.pageIds`, print-page module ID,
   progress-map key resolves — except F-17, where the breakage is the point
   and is enumerated.
5. Privacy scan (§10) and size-cap check (§9.2).
6. Double-generation byte-identity (§5.2).

### 7.2 TS round-trip (apply leg)

`applyBackupBundle(bundle, capturingDeps)` with mock `BackupApplyDeps`
recording each of the five writes; assert: state JSON passed to
`importState` is semantically equal to `bundle.state` (canonical diff,
§7.4), notes/localContent/media captured verbatim, apply returns `true`;
for F-10/F-07 negatives, assert parse rejection means apply is never
reached. Where feasible, a second leg feeds captured parts back through
`buildBackupBundle` and diffs manifests (counts identical; `createdAt`/
`byteSize` allowed to differ only as §7.3/§7.4 specify).

**Third leg — test the stored result, not only the apply arguments
(required for F-09).** The capturing leg above asserts the state JSON
*passed to* `importState`, i.e. pre-normalization; fields dropped by
`normalizeState` during import are unobservable there, which is exactly
what F-09 exists to measure ("record which unknowns survive TS
apply/re-export", §3). So for F-09, additionally drive **every** documented unknown field —
extra top-level, manifest, and deck fields, plus
`localContent.skippedEntries` — through the apply path against stubbed
storage (`importState` for the state-bearing unknowns; the real
notes/localContent/media write path for the rest), then re-export the
resulting bundle and diff unknown-field survival against the fixture.
Record each unknown as surviving or dropped in the manifest expectation
(§6), including any field already discarded during parsing — a parse-time
drop is a recorded result, not an untested gap. The
five-write/apply-result assertions above still run unchanged. The
stubbing route is covered by the harness-dependency decision already
open in §11.8 — no new ruling is needed for this leg.

### 7.3 `byteSize` — pin, don't fix (yet)

Known quirk (inventory §1.1): `manifest.byteSize` is the **compact**
`JSON.stringify(bundle)` UTF-8 length; the downloaded file is pretty-printed,
so `byteSize` ≠ file size. Validation asserts the placeholder-aware
identity exactly (final compact length = `byteSize + (digits(byteSize) − 1)`,
per the addendum) for every fixture **except F-11c**, whose `byteSize` is
deliberately wrong (§3) and which is instead checked against its recorded
mismatch exactly — mirroring the §7.1.2 recount wording. File bytes are
recorded separately either way. Whether native export reproduces
compact-size semantics or writes true file size is a disclosed-deviation
decision for Fred (§11) — fixtures must pin current behaviour either way,
and F-11c proves parse never validates it.

### 7.4 Semantic diff (the §9.5 yardstick)

Byte equality is not required by spec; semantic equality is. Canonicaliser
(shared spec for TS and later Swift test code):

- Parse JSON; sort object keys recursively; **do not** reorder arrays
  except arrays of ID-bearing entities (decks, notebooks, pages, restore
  points…), which are compared as ID-keyed maps with order recorded
  separately (order loss is reported, not silently forgiven).
- Volatile/allowed-difference list, explicit and minimal:
  `manifest.createdAt`, `manifest.byteSize` (recomputed), key ordering,
  whitespace. Everything else — IDs, relationships, content, settings
  semantics, epoch-ms timestamps — must match exactly.
- Known lossy points to expect and enumerate, not hide: unknown fields
  inside `state` dropped by `normalizeState` (F-09 measures this on the TS
  leg first); `state.settings.potatoMode` absent in native re-export if
  D-POTATO-1 is approved (§8); avatar duplication collapse (top-level wins).

### 7.5 Native leg (later, Phase 2 — planned now so fixtures suffice)

XCTest per fixture, driven by `manifest.json` expectations: import →
assert counts/preview; export → semantic-diff vs original (§7.4); export →
TS `parseBackupBundle` + apply-capture in the web harness (the closing
§9.5 leg). Negatives: import attempt leaves a pre-seeded native library
hash-identical (spec §9.2 quarantine/no-overwrite), error surfaced matches
recorded expectation. F-16 additionally: staged apply + pre-import recovery
point behaviour under quota/size pressure. No native code is written under
this plan; this section only guarantees the fixture set can support it.

---

## 8. Potato Mode leak — disclosed deviation, pending Fred's approval

Facts (inventory §5, doc 01 §2.1): Potato is device-local
(`knowly.potato-mode.v1`), stripped at every serialisation boundary
**except** backup-v2 export, where Settings passes raw state into
`assembleBackupBundle`, so `state.settings.potatoMode` is written into the
file. Restore points in the same file are stripped. Import ignores the
field (`importState` forces the device value), so it is informational only.

Plan:

1. **F-14a documents the leak as-is.** The fixture is A1 source-generated
   with Potato on and *contains* the field. Stripping it from the fixture
   to make the format look cleaner would falsify the contract — not done.
2. **Deviation D-POTATO-1 (proposed, not adopted):** native exporter strips
   `state.settings.potatoMode` (matching cloud sync, v1 export, autosave,
   and the store's own stated intent); native importer ignores the field
   whether present or absent. Consequence: native-exported files differ
   from web-exported files in exactly one field; TS import accepts both
   (proven by F-14a/F-14b + a stripped variant through `parseBackupBundle`).
3. **Until Fred approves D-POTATO-1**, native export behaviour is undecided
   and no fixture asserts stripped output as "correct". If he rejects it,
   native reproduces the leak for byte-parity and F-14 remains the pin.
   Either way the decision is recorded in the manifest entry and doc 09
   (gaps/open decisions), not buried in code.
4. Same treatment, smaller stakes, for the avatar/wallpaper duplication
   (state-blob copy + top-level copy, top-level wins on apply): fixture
   records it; native collapsing to top-level-only is deviation
   D-MEDIA-1, same approval gate.

---

## 9. Storage in the knowly-ios repo

### 9.1 Layout

```
Fixtures/BackupV2/
  README.md                  # classes, how to regenerate, deviation pointers
  manifest.json              # §6 provenance + expectations (single source)
  source/                    # class A1/A2
    f01a-full-trimmed.knowly-backup.json
    f02-signed-out.knowly-backup.json
    …
  derived/                   # class B (parent + transform in manifest)
    f08-future-version.knowly-backup.json
    …
  synthetic-negative/        # class C — never cite as real format evidence
    f07b-non-object.json
    …
  generated/                 # gitignored; F-01b/F-16 land here on demand
```

Directory = class, so a reviewer can see provenance from the path alone.
Filenames carry fixture ID + slug; no dates in filenames (dates live in
provenance; a regenerated fixture keeps its name and gets a new hash +
generation entry).

### 9.2 Size limits

- Per committed fixture: **≤ 2 MB** target, hard cap 5 MB with justification
  in manifest. F-01a subset allowlist is tuned to fit comfortably under 2 MB.
- Total committed `Fixtures/BackupV2/`: **≤ 10 MB**.
- **Git LFS: not needed** if caps hold, and not adopted pre-emptively —
  LFS complicates CI/Xcode test-resource handling. Revisit only if a
  must-commit fixture breaches the hard cap; that breach itself needs
  Fred's sign-off.

### 9.3 Generate-on-demand (F-01b, F-16)

Committed: generator code reference, seed parameters, expected counts,
SHA-256 of the generated file. Not committed: the file. A documented
command regenerates into `generated/` (gitignored); tests that need it
skip-with-message when absent locally and generate it in CI. Hash check
after generation proves the on-demand file is the pinned one.

---

## 10. Privacy review checklist (per fixture, before commit)

Reviewer initials + date recorded in manifest. All must pass:

- [ ] Seed lineage is sample-profile/sample-notebooks/DEFAULT_STATE/harness
      filler only; no real library, backup, or account data touched.
- [ ] Grep for Fred's name, email patterns, real school names, and any
      `displayName`/`owner` value other than the fictional seed persona or `""`.
- [ ] No tokens, API keys, Supabase URLs/keys, device IDs, IP addresses,
      or account UUIDs anywhere in the file (including nested restore-point
      `data` and settings).
- [ ] Media data URLs decode to the recorded tiny generated bytes; no EXIF,
      no embedded filenames, no real photo/audio.
- [ ] Journal/history/results content is seed fiction (spot-read; the sample
      profile is "lived-in" and must read as Alex Rivera's, nobody real).
- [ ] File paths, usernames, or machine names from the generating machine
      appear nowhere (provenance uses repo + commit, not local paths).
- [ ] Class label correct: nothing in `source/` was hand-edited; every
      `derived/` entry names parent + transform; `synthetic-negative/`
      makes no format claim.

---

## 11. Open decisions for Fred (fixtures pin current behaviour regardless)

1. **Baseline commit:** `6383465` (inventory) vs `4232b19` (tree as
   inspected) — pick one before generation.
2. **D-POTATO-1:** native exporter strips `potatoMode` (§8) or reproduces
   the leak for parity?
3. **D-MEDIA-1:** native exporter keeps avatar/wallpaper duplication or
   top-level only?
4. **`byteSize` semantics:** reproduce compact-size quirk or write true
   file size (manifest drift vs web files)?
5. **F-17 leniency:** native matches web's shallow-parse + repair, or
   tightens (risking rejection of real files web accepts)? Fixtures record
   web behaviour; the native expectation is set only after this ruling.
6. **F-11 lying counts:** native preview trusts manifest (web parity) or
   recomputes (safer preview, visible behaviour change)?
7. **v1 import UX:** web imports v1 with no preview/confirmation; native
   presumably previews — confirm (format unchanged either way).
8. **Harness dependency:** IDB shim by hand vs `fake-indexeddb`
   devDependency in the web repo (§5.1), and harness PR in web repo vs
   vitest-file route.

---

## 12. Acceptance criteria (for the future generation task)

Generation is done when **all** hold:

1. Every F-01…F-17 entry exists as file(s) in §9.1 layout or, for
   F-01b/F-16, as pinned generate-on-demand entries; classes match §3.
2. `manifest.json` complete per §6; every hash verifies; baseline commit
   is the single Fred-confirmed pin across all A-class fixtures.
3. Double-generation byte-identical; regeneration-from-clean-checkout
   reproduces committed hashes.
4. §7.1 pre-freeze validation passes for all fixtures, including exact
   error strings, independent recount, closure scan, and the
   placeholder-aware `byteSize` identity for every fixture except F-11c,
   which is checked against its recorded mismatch exactly (§7.3).
5. §7.2 TS apply-capture round-trip passes for all parse-ok fixtures;
   negatives never reach apply.
6. F-14a demonstrably contains the Potato field and its restore points
   demonstrably do not; deviation status recorded, not assumed.
7. Privacy checklist (§10) signed per fixture; size caps (§9.2) hold;
   no LFS introduced.
8. README in `Fixtures/BackupV2/` explains classes, regeneration command,
   and points at deviations/open decisions — a new reader cannot mistake
   a synthetic-negative for a real backup.
9. No `src/` product behaviour changed by the harness; no native code;
   no contract change beyond Fred-approved deviations, each named.

**Explicitly out of scope for generation:** fixing the Potato leak or
`byteSize` in web code, tightening parse validation, native import/export
implementation, §9.3 schema fixtures (separate work item per inventory §3).

---

## Addendum (hire review, 18 Dec 2026) — corrections

1. **`byteSize` identity (§7.3/§12.4) corrected:** code computes `byteSize` over the bundle serialised with `byteSize: 0` placeholder, then assigns it. Correct identity: final compact length = `byteSize + (digits(byteSize) − 1)`. The placeholder-aware identity is the acceptance test; the quirk is pinned, not fixed.
2. **Baseline pin:** neither `6383465` nor tree `4232b19` is current main. Recommended pin is current main `e12f1dc` (doc 01 proves #92 did not touch backup code); generating from a non-main commit needs explicit justification. Fred confirms (doc 06 decision 14).
3. **A1 trust claim qualified:** A1-via-storage-shim is source-generated only if the shim replicates IndexedDB key-order `getAll` and structured-clone semantics (undefined dropped); otherwise label A1-shim in provenance. Pruned/hand-seeded content (F-01a, F-03) is synthetic content in a source-generated envelope — provenance must say so.
4. **F-12 fallback** replicating transforms is class B/C by this plan's definitions, however disclosed; label it so, or require the real `exportState` path.
5. Determinism also pins `TZ=UTC` + locale; order equality is a hard assertion in semantic diff (named exceptions only); staged-import deviation added to §11 decisions.
