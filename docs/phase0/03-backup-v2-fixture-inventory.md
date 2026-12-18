# Knowly Native iOS — Phase 0 Audit Chunk B (1/2)
## 03 · Backup-v2 fixture inventory (spec §9)

- **Spec:** `~/workspace/user/files/Knowly_Native_iOS_Rewrite_Specification_v1.0.md` §§9.1–9.5.
- **Source audited:** `~/workspace/work/pr90/repo` (5.3.0, main `6383465` + PR93 fixes, per task brief; not fetched/cloned).
- **Primary files:** `src/lib/backup-v2.ts` (287 lines), `src/lib/backup-v2.test.ts`, `src/lib/storage.ts`,
  `src/lib/notes/db.ts`, `src/lib/notes/types.ts`, `src/lib/cloud-local-content.ts`,
  `src/lib/avatar-store.ts`, `src/lib/wallpaper-store.ts`, `src/lib/schema.ts`,
  `src/lib/types.ts`, `src/store/knowly.tsx`, `src/routes/_authenticated/settings.tsx`.
- No native code. Behaviour below is **as implemented**, including where it falls short of spec §9.2.

---

## 1. Envelope — exact fields (`src/lib/backup-v2.ts`)

`BACKUP_BUNDLE_VERSION = 2`. A bundle is plain JSON (portable file, no compression, no checksum):

```jsonc
{
  "kind": "knowly-backup",        // literal discriminator
  "version": 2,                    // number, = BACKUP_BUNDLE_VERSION when written
  "manifest": { … },               // BackupManifest, below
  "state": { … },                  // AppState blob (the whole v1 backup content)
  "notes": { "notebooks": [NotebookMeta…], "pages": [NotePage…] },
  "localContent": {
    "restorePoints": [RestorePoint…],
    "modulePrintPages": { "<moduleId>": ["page text", …], … }
  },
  "avatar": "data:image/…" | null,    // data URL
  "wallpaper": "data:image/…" | null  // data URL
}
```

### 1.1 Manifest (`BackupManifest`)

| Field | Type | Written value |
|---|---|---|
| `version` | number | `2` (duplicates envelope `version`) |
| `appVersion` | string | Caller-supplied package version (`__KNOWLY_VERSION__` in `settings.tsx`; 5.3.0 in this tree) |
| `createdAt` | string | `new Date().toISOString()` at build time |
| `owner` | string | `state.settings.displayName ?? ""` — display name only, **not** account id/email |
| `counts` | object | See §1.2 |
| `byteSize` | number | UTF-8 byte length of the compact `JSON.stringify(bundle)` serialised with `byteSize: 0` placeholder, then assigned — see caveat below |

**byteSize caveat (must replicate or consciously fix):** `buildBackupBundle` serialises the
bundle with `byteSize: 0` placeholder, measures the UTF-8 byte length of that compact JSON, then
assigns the result to `manifest.byteSize`. Final compact length is therefore
`byteSize + (digits(byteSize) − 1)`, **not** `byteSize` itself for multi-digit values. The Settings
download additionally writes
`JSON.stringify(bundle, null, 2)` (`src/routes/_authenticated/settings.tsx`, filename
`knowly-full-backup-YYYY-MM-DD.json`). So the manifest `byteSize` is **not** the size of the file
the user actually gets, despite the comment claiming it is. Native export must decide: reproduce
compact-size semantics (round-trip-safe, preview-only field) or fix and accept manifest drift.
Parse never validates `byteSize` against the actual text (see §3).

### 1.2 Counts (`manifest.counts`) — exact derivations

| Count | Derivation in `buildBackupBundle` |
|---|---|
| `decks` | `state.decks.length` |
| `cards` | Σ `deck.questions.length` over decks (non-array `questions` counts 0) |
| `courses` | `state.courses.length` |
| `modules` | `state.modules.length` |
| `sessions` | `state.history.length` (history is capped at 200 in the store — `HISTORY_LIMIT`, `src/store/knowly.tsx` — so this is retained sessions, not lifetime) |
| `notebooks` | `notes.notebooks.length` |
| `notebookPages` | `notes.pages.length` |
| `restorePoints` | `localContent.restorePoints.length` |
| `modulePrintPages` | `Object.keys(localContent.modulePrintPages).length` — **number of modules with saved pages, not total pages** |

Preview line (`describeBackupPreview`): `"<decks> deck(s), <cards> card(s), <notebooks> notebook(s), <restorePoints> restore point(s) — replaces your current library?"` — the word "replaces" is the merge/replace policy in one line (§4).

### 1.3 `state` (AppState, `src/lib/types.ts:788`, `STATE_VERSION = 9` in `src/lib/defaults.ts`)

Top-level fields: `version` (9), `onboardingComplete`, `decks[]`, `courses[]`,
`courseProgress{}`, `modules[]`, `moduleProgress{}`, `cheatSheets[]`, `settings`, `progress`,
`history[]`, `leagueXpByWeek{}`, `results[]`, `savedQuizSessions[]`, `templates[]`, `journal[]`,
`timetable[]`, `labels[]`, `papers[]`, `readingHighlights[]`.
Persisted locally under key `studyforge.state.v1` in IndexedDB `knowly-db` v1 / store `data`
(localStorage fallback) via `src/lib/storage.ts`; corrupt-load quarantine key
`studyforge.state.v1.corrupt`; sync marker `knowly.has-local-state.v1`.

### 1.4 `notes` (`NotesBackup`, `src/lib/notes/db.ts`)

`exportAllNotes()` dumps both object stores of IndexedDB `knowly.notes` v1
(`notebooks` keyPath `id`, indexes `by-updated`, `by-favorite`; `pages` keyPath `id`, index
`by-notebook`) verbatim — no sanitisation on export **or on backup import** (contrast the
single-notebook bundle import, §6.3).

- `NotebookMeta` (`src/lib/notes/types.ts:156`): `id, title, subject, color, emoji, tags[],
  favorite, createdAt, updatedAt, lastOpenedAt` (epoch ms), `pageIds[], bookmarkedPageIds[],
  defaultTemplate, width, height`, optional `sections[] {id,name,color,createdAt}`,
  `type?: "notebook"|"textbook"`, `moduleIds?`, `linkedCourseId?/linkedLessonId?/linkedDeckId?`.
- `NotePage` (`types.ts:122`): `id, notebookId, template` (blank/lined/grid/dotted/cornell/
  checklist/graph/music), `width, height, elements[]`, optional `paperMode ("dark"|"light")`,
  `sectionId`, `background` (**data URL** — PDF/image page background), `templateOpacity` 0–100,
  `searchText`, `createdAt, updatedAt`.
- `NoteElement` union (7 kinds): `stroke {tool, points[] (x,y,pressure triples), color, width,
  opacity}`, `text`, `sticky`, `tape`, `shape`, `image {src data URL}`, `audio {src data URL,
  label, durationMs?, waveform?, transcript?}`. **Attachments are inline data URLs** — there are
  no external files to verify (spec §9.2 "verify file attachments exist" is vacuous for v2;
  the real check is data-URL well-formedness/size, which current code does not do on this path).

### 1.5 `localContent` (`CloudLocalContent`, `src/lib/cloud-local-content.ts`)

Same shape as the cloud-sync local content (shared code path — a backup fixture and a sync
snapshot fixture differ only in envelope).

- `restorePoints: RestorePoint[]` where `RestorePoint = { id, label, createdAt (epoch ms),
  deckCount, cardCount, data: AppState }` — each restore point embeds a **full AppState copy**
  (nested; this is the main size driver). Stored locally as JSON in localStorage
  `studyforge.snapshots.v1`.
- `modulePrintPages: Record<moduleId, string[]>` — saved printed text pages per module.
  Stored one key per module: `knowly.module-print-pages.v1.<moduleId>` (IndexedDB via
  `storage.ts`, localStorage fallback read).
- `skippedEntries?: number` exists on the in-memory export type but is **stripped before
  bundling** (`assembleBackupBundle` destructures it out, logs a console warning). A bundle on
  disk never carries it; native import should tolerate it if present (unknown-field rule).

Export is fault-tolerant per entry: malformed restore points / print-page entries are skipped
and counted, never thrown (`exportCloudLocalContent`). Validation predicates:
`isRestorePoint` (string id/label, numeric createdAt/deckCount/cardCount, `data` object with
`data.decks` array) and print pages = array of strings.

### 1.6 `avatar` / `wallpaper`

Top-level data-URL-or-null, gathered by `assembleBackupBundle` via `loadAvatar()` /
`loadWallpaper()` from IndexedDB `knowly-assets` v1 / store `assets` (keys `avatar`,
`wallpaper`; localStorage fallbacks `knowly.avatar.v1`, `studyforge.wallpaper.v1`, with
one-time fallback→IDB migration on load). Avatar upload cap is 2 MB and `data:image/` prefix
checked at upload time (`fileToAvatarDataUrl`); **no validation at backup import**.
Note duplication: `state.settings.avatarImage` and `state.settings.wallpaper` also exist in the
state blob. On apply, `importState` first saves the state's avatar/wallpaper, then
`applyBackupBundle` overwrites with the top-level bundle values — **top-level wins** (order in §4).
The v1 `exportState` path nulls `avatarImage` in the blob; the v2 path does not strip it from
`state`, so a v2 file can carry the avatar twice.

---

## 2. Assembly (`assembleBackupBundle` / `buildBackupBundle`)

`assembleBackupBundle(state, appVersion)` gathers in parallel: `exportAllNotes()`,
`exportCloudLocalContent()`, `loadAvatar()`, `loadWallpaper()`; strips `skippedEntries`; then
`buildBackupBundle(parts)` computes manifest + counts + byteSize. The module itself never
touches storage for state — caller passes the live `state` object.
**Gap:** the caller (`settings.tsx`) passes the raw in-memory state, so
`state.settings.potatoMode` **is written into the v2 file** (see §5) — unlike cloud sync and
v1 export, which strip it. `buildBackupBundle` is pure and unit-tested; `assembleBackupBundle`
is not directly tested.

## 3. Validation / rejection rules (`parseBackupBundle`)

Returns `{ok:true, bundle, preview}` or `{ok:false, error}`; never mutates anything. Exact order:

1. `JSON.parse` throws → `"We can't read that file — is it the right backup file?"`
2. Parsed value not a plain object (null/array/primitive) → `"That file doesn't look like a Knowly backup."`
3. `kind !== "knowly-backup"`:
   - if `decks` is an array → legacy-v1 error (directs user to Snapshots & Backup; the Settings
     caller actually intercepts this message and imports v1 directly via `importState`, §4.2);
   - else → `"That file doesn't look like a Knowly backup."`
4. `version` not a finite number → `"…missing its version — it may be damaged."`
5. `version > 2` → refused: `"That backup was made by a newer Knowly (v<N>) — update the app before restoring it."` (spec §9.4 future-version row ✓)
6. `state` not a record or `state.decks` not an array → `"…missing its library…"`
7. `notes` not a record, or `notes.notebooks`/`notes.pages` not arrays → `"…missing its notebooks…"`
8. `localContent` not a record, or `restorePoints` not an array, or `modulePrintPages` not a
   record → `"…missing its restore points…"`

Then it casts and builds a preview. **What is NOT validated** (native must decide to match vs
tighten; tightening risks rejecting real user files the web app accepts):

- `manifest` entirely optional: missing/garbage manifest → preview defaults
  (`appVersion:"unknown"`, `createdAt:""`, `owner:""`, counts recomputed from payload,
  `byteSize` = actual text byte length). If `manifest.counts` **is** a record it is trusted
  verbatim — never recomputed or cross-checked, so a lying manifest previews wrong counts.
- `version` 0, 1, negative, or non-integer (e.g. 2.5 is >2 and refused; 1.5 passes) with
  `kind:"knowly-backup"` is **accepted** — only `> 2` is refused. `preview.tooNew` is always
  `false` on success (dead field on this path).
- `avatar`/`wallpaper` type unchecked (number/object passes parse; fails or misbehaves later in
  `saveAvatar`/`saveWallpaper`, which do not validate either).
- No deep validation: deck/course/module/notebook/page/restore-point internals, ID uniqueness,
  cross-references (`page.notebookId`, `notebook.pageIds`, print-page module ids), enum values,
  string/number sanity, total size limits — none checked at parse. Deep repair happens only for
  `state`, inside `importState` → `normalizeState` (`src/store/knowly.tsx:1195`), which fills
  defaults for missing fields rather than rejecting. Notes/localContent get only the shallow
  predicates of §1.5 at **apply** time (`replaceCloudLocalContent` throws if
  `isValidCloudLocalContent` fails; `replaceAllNotes` validates nothing).
- Unknown extra fields anywhere are preserved in the cast bundle (forward-compatible by
  accident); unknown fields inside `state` survive only if `normalizeState` keeps them
  (it rebuilds known fields — treat unknown state fields as dropped on import, a round-trip
  caveat for §9.5).

`src/lib/schema.ts` (Zod: `questionSchema`, `deckSchema`, `questionPackSchema`,
`validateDeckJson/validateQuestionsJson/validateCourseJson/validateModuleJson`, 9 question
types, caps e.g. question ≤20 000 chars, options ≤50×5 000, deck ≤10 000 questions) is **not used
by backup parse/apply at all** — it governs Prompt Forge / structured deck-course-module
imports (spec §9.3). Native backup validation therefore cannot lean on it; porting it is a
separate §9.3 work item with its own fixtures (`SAMPLE_DECK_JSON`, `SAMPLE_QUESTIONS_JSON`,
`SAMPLE_COURSE_JSON`, `SAMPLE_MODULE_JSON` in the same file).

## 4. Merge / replace semantics as implemented

### 4.1 v2 apply = total replace, no merge

There is **no merge option** anywhere in the product. Spec §9.2 ("offer merge/replace only if
supported by the original") therefore resolves to: **replace only**, with preview + explicit
confirmation. `applyBackupBundle(bundle, deps)` order:

1. `importState(JSON.stringify(bundle.state))` — if it returns `false`, **nothing is written**
   and apply returns `false`. (In practice `importState` returns false only on JSON parse
   failure / non-object; `normalizeState` repairs almost everything else.)
2. `replaceLocalContent(bundle.localContent)` → `replaceCloudLocalContent`: validates shape
   (throws on invalid), writes restore points to localStorage (throws a quota-specific error if
   too large), deletes **all** existing `knowly.module-print-pages.v1.*` keys, writes the
   bundle's pages.
3. `replaceNotes(bundle.notes)` → `replaceAllNotes`: single IDB transaction clearing both
   stores then putting every notebook/page (IDs preserved verbatim).
4. `saveAvatar(bundle.avatar)` (null clears).
5. `saveWallpaper(bundle.wallpaper)` (null clears).

Semantics/gaps vs spec §9.2, stated plainly:

- IDs and references are preserved verbatim (no remapping) — spec §9.2 ✓.
- Preview before apply with owner/date/appVersion/counts ✓ (Settings dialog).
- **No transaction/rollback across the five steps and no pre-import recovery point** is created
  by this path. If step 2–5 throws (e.g. restore-point quota), the state from step 1 is already
  replaced and the UI shows a generic failure toast — a split library is possible. (Cloud-sync
  apply in `src/store/cloud-sync.tsx` does have preflight + rollback; backup apply does not.)
  Native should implement staged apply + pre-import recovery point per §9.2 — that is a
  deliberate improvement, not parity, and must not change the file format.
- Skipped/invalid items are not reported on import (export-side skips are console-only).
- `importState` side effects: forces device Potato value (§5), preserves current
  `developerMode` (backup's value ignored), seals the device-theme adoption marker, saves
  state-blob avatar/wallpaper (then overwritten by top-level values), clears the corrupt-blob
  quarantine + load-failed flag on success.

### 4.2 v1 legacy path

A raw AppState JSON file (no envelope, `decks` array) is detected by `parseBackupBundle` and,
in Settings, imported **directly with no preview and no confirmation** via `importState(text)`;
notebooks/restore points/avatar/wallpaper on the device are left untouched (only state is
replaced). Native must keep reading v1 state files (they are also the cloud plain payload shape,
see 04 §6) — or explicitly decide otherwise with Fred.

## 5. Device-local stripping (Potato Mode and friends)

- Potato Mode is device-local: authoritative value in localStorage `knowly.potato-mode.v1`
  (`src/lib/theme-dom.ts`), mirrored into `state.settings.potatoMode` for readers; store forces
  the device value onto every state transition (`withDevicePotatoMode`,
  `src/store/knowly.tsx:148`).
- Serialisation boundary helper `withoutDeviceLocalSettings(state)` **omits**
  `settings.potatoMode` entirely. It is applied: autosave blob, v1 `exportState`, cloud-sync
  snapshot capture (top-level + every restore point), restore-point save/export/replace
  (`stripRestorePointDeviceSettings` in `cloud-local-content.ts`).
- **Exception (bug-shaped): v2 backup export does not strip the top-level state.**
  `assembleBackupBundle` receives raw state from Settings and `buildBackupBundle` embeds it
  as-is, so `state.settings.potatoMode` (true/false) is in the file, contradicting the
  store comment that it is "never written into … a backup file". Restore points inside the
  same bundle **are** stripped (via `exportCloudLocalContent`).
- On import it is harmless: `importState` ignores the file's value and forces this device's
  (`getDevicePotatoMode() ?? false`); a never-set device stays off. So the leak is
  informational only — but a native exporter that strips it will produce files that differ
  from web exports in exactly one field, and a native importer must ignore it either way.
  Fixture F-14 below pins this.
- Theme: device theme choice (`DEVICE_THEME_KEY`) is likewise not mirrored into
  `settings.theme`; the account/backup `settings.theme` serialises normally and imports as the
  fallback value without becoming a device choice. Desktop zoom is also device-local
  (`src/lib/desktop-zoom.ts`) and is not in AppState at all.
- `developerMode` is in settings but preserved from the importing device, not the file.

## 6. Existing test fixtures

### 6.1 `src/lib/backup-v2.test.ts` (7 tests, the only backup-v2 tests)

One in-code fixture builder `parts()` — **not** a stored JSON file; no golden backup file exists
in the repo. Shape: `state` = `DEFAULT_STATE` spread with 1 deck (`deck-1`, "Biology",
3 empty-object questions), 0 courses/modules, 2 empty-object history entries;
`notes` = 2 stub notebooks (`{id}` only), 1 stub page; `localContent` = 1 stub restore point,
`modulePrintPages {m1:["a"]}`; `avatar:"data:image/png;base64,AAA"`, `wallpaper:null`,
`appVersion:"5.2.4"`. Casts (`as never` / `as unknown`) mean the fixture is deliberately
**not** a valid full AppState/NotebookMeta — it exercises envelope/count/parse/apply plumbing
only. Covered: manifest counts + byteSize>0; build→parse round-trip + preview text;
future version refused; v1 detected as legacy; garbage / kind-only / damaged-notes rejected;
apply writes all five parts (mock deps); apply writes nothing when `importState` fails.
Not covered: real-content round-trip, avatar/wallpaper non-null pair, missing manifest,
lying counts, version 1/1.5, quota failure mid-apply, Potato, large bundle.

### 6.2 Adjacent fixtures worth reusing

- `src/lib/cloud-local-content.test.ts`: real `RestorePoint` over `DEFAULT_STATE`
  (`restore-1`, label "1 decks · 2 cards"), stripped-settings expectation, malformed-entry
  skips, localStorage-fallback print pages, quota-false save. Best source for localContent
  fixture shapes.
- `src/store/knowly-potato-mode.test.ts`: device-value-wins, serialisation exclusion,
  stripped-state round-trip through `normalizeState`.
- `src/lib/defaults.ts` `DEFAULT_STATE` / `DEFAULT_SETTINGS`: canonical empty-library state.
- Sample content generators: `src/lib/sample-profile.ts` (huge; demo profile — stale copy
  warning in memory applies to `~/workspace/sample-profile.ts`, the in-repo one is live),
  `src/lib/sample-notebooks.ts`, `src/lib/onboarding-demos.ts` — realistic deck/notebook
  content for a full fixture without using Fred's real library.
- Notebook bundle tests (`src/lib/notes/db.ts` `normalizeImportedBundle` /
  `sanitizeNoteElement`, exercised via notes test files): element-level repair rules — relevant
  if native chooses to sanitise backup notes (web backup path does not).

### 6.3 Related but distinct formats (do not conflate)

Single-notebook bundle `{format:"knowly-notebook", version:1, notebook, pages, exportedAt}`
(`exportNotebookBundle`) imports with **new IDs**, title suffixed "(imported)", and full
element sanitisation — opposite ID policy from backup-v2. Deck/course/module JSON imports go
through `schema.ts` validators. Neither is the §9.4 matrix, but native import UI must not
misroute these files into the backup path (kind/format discriminators differ).

## 7. Proposed fixture set (spec §9.4 matrix + §9.5 round-trip)

Status key: **Exists** = usable today (in-code); **Generate** = must be created as a stored
golden file (none exist today — this is the main Phase 0/2 deliverable). Generation source is
the web app code path that must produce it, so fixtures stay honest. All generated fixtures
should be produced by running the TypeScript code (`buildBackupBundle`/`assembleBackupBundle`
with seeded stores, or Settings download in a seeded profile), then frozen; native tests import
the frozen file and re-export for the §9.5 leg
(`TS backup → native import → native export → TS import`, semantic equality: IDs, relationships,
content, settings semantics, timestamps).

| # | Fixture | §9.4 row / purpose | Status | Generation source |
|---|---|---|---|---|
| F-01 | Current v2 full backup: decks+courses+modules+history+notes+restore points+print pages+avatar+wallpaper | Current v2 full | **Generate** (only stub `parts()` exists) | Seed profile from `sample-profile.ts` + `sample-notebooks.ts`, Settings → download; freeze |
| F-02 | v2 backup, signed-out / no cloud account, owner `""` or local display name | No optional cloud account | **Generate** | Fresh profile, local-only, `assembleBackupBundle` |
| F-03 | Notebooks with attachments: image/audio elements, PDF `background` data URL, stroke/text/sticky/tape/shape, sections, textbook notebook w/ `moduleIds`, dark `paperMode` page | Notebooks + attachments | **Generate** (element shapes in `notes/types.ts`; sanitizer tests give minimal elements) | Seed `knowly.notes` IDB via `putNotebook/putPage`, export |
| F-04 | ≥2 restore points, one pre-Potato-change carrying `settings.potatoMode:true` inside `data` | Restore points; stripping on export | Partial: `cloud-local-content.test.ts` fixture | Seed `studyforge.snapshots.v1`, `exportCloudLocalContent` (expect stripped) |
| F-05 | Module print pages for ≥2 modules, multi-page, one empty-string page | Module print pages | Partial: test fixture `{module-1:["Extra page"]}` | Seed `knowly.module-print-pages.v1.*` keys, export |
| F-06 | Custom avatar + wallpaper (small real PNG data URLs), plus null/null variant | Avatar/wallpaper | Partial: stub avatar string in `parts()` | Seed `knowly-assets` IDB, `assembleBackupBundle` |
| F-07 | Corrupt JSON (truncated bundle; also non-object JSON `[]`, `"x"`) | Corrupt → rejected, data untouched | Exists in-code (`"not json"`) | Hand-write; assert library hash unchanged |
| F-08 | Future version (`version:3`, manifest version 3) | Unsupported future → rejected | Exists in-code (version+1) | Mutate F-01 |
| F-09 | Unknown optional fields: extra top-level key, extra manifest key, extra deck field, `localContent.skippedEntries` present | Forward-compatible where safe | **Generate** | Mutate F-01; document which unknowns survive native re-export (state unknowns likely dropped by `normalizeState` — pin actual TS behaviour first) |
| F-10 | Missing required field, one file per variant: no `state.decks`, no `notes.pages`, no `localContent.restorePoints`, no `version`, wrong `kind` | Missing required → no partial apply | Partial: kind-only + damaged-notes in-code | Mutate F-01 per variant |
| F-11 | Missing/garbage `manifest`; lying `manifest.counts`; wrong `byteSize` | Preview robustness (implemented leniency) | **Generate** | Mutate F-01; native must match preview-from-payload fallback |
| F-12 | v1 raw-state backup (AppState only) | Legacy path §4.2 | Exists in-code (`{decks:[],settings:{}}`) | `exportState()` from seeded profile for a realistic one |
| F-13 | Empty library v2 (0 decks/courses/modules/notes/restore points, avatar/wallpaper null) | Edge: counts all zero; replace-with-empty | **Generate** | `buildBackupBundle` over `DEFAULT_STATE` + empty notes/localContent |
| F-14 | Potato: state with `potatoMode:true` exported by web (field present in file); import on device with Potato off/on/never-set | Device-local rule §5 | Partial: `knowly-potato-mode.test.ts` (no backup file) | Settings download with Potato on; assert file contains field, import ignores it |
| F-15 | Round-trip master: F-01 → native import → native export → TS `parseBackupBundle` + `applyBackupBundle` into seeded TS store | §9.5 | **Generate** (needs F-01 + native build) | Frozen F-01; semantic-diff harness (IDs/timestamps/settings), not byte equality |
| F-16 | Large bundle: restore-point-heavy, >10 MB JSON (chunked-sync-sized library shape) | Size/perf; quota-failure apply path | **Generate** | Script-seed many decks/restore points; also drives §9.2 staged-apply test |
| F-17 | Damaged-internals bundle: parse-valid envelope, garbage deck objects, orphan page (`notebookId` unknown), duplicate IDs | Deep-validation decision (§3 gaps) | **Generate** | Mutate F-01; expected result must be decided (match web repair vs reject) before native coding |

**Counts:** 17 proposed fixtures; 0 stored golden files exist today; 4 rows partially covered by
in-code test fixtures (F-04/F-05/F-06/F-10), 3 covered in-code for rejection logic
(F-07/F-08/F-12), the rest must be generated. No fixture may contain Fred's real library;
sample-profile/sample-notebooks content is the sanctioned seed.

## 8. Key findings / gaps for native planning

1. Format is simple and fully specified above; the risk is **leniency**, not complexity:
   shallow parse, trusted manifest counts, unvalidated avatar/wallpaper/notes internals.
   Native tightening must be a conscious, fixture-pinned decision (F-11/F-17).
2. Replace-only semantics; no merge to port. Native adds staged apply + pre-import recovery
   point per spec §9.2 (web has neither; split-library failure mode exists today).
3. Potato field leaks into v2 files on export but is ignored on import (F-14); native exporter
   stripping it is safe for TS import.
4. `byteSize` ≠ actual file size (compact vs pretty JSON); preview-only, never validated.
5. `modulePrintPages` count = modules, not pages; `sessions` = retained history (≤200).
6. Attachments are inline data URLs everywhere (notes, avatar, wallpaper) — no file-reference
   verification needed; size is the constraint (F-16).
7. v1 raw-state files must still import (state-only replace, currently no preview on web).
8. `schema.ts` Zod validation is a separate import surface (§9.3), unused by backup.
