# Notebook page ordering — decision required (persistence not frozen)

Evidence base: Phase 0 follow-up doc 05. Web stores order twice:
`NotebookMeta.pageIds` (display truth, reorder UI writes only this) and
`NotePage.createdAt` (listPages/bundle-export order). Bundle round-trip
loses reorder today; backup/cloud preserve both verbatim; opening a
notebook silently repairs `pageIds` (orphans adopted, dangling dropped).

## What this PR does about it
Nothing, deliberately: **Core Data v1 has no notebook entities and no
page-order fields.** Adding a `sortIndex` now would pre-decide Option A;
storing only `createdAt` would pre-decide B. Notebook persistence lands
after Fred's ruling, as its own model version with migration.

## Options (summary; full analysis in Phase 0 follow-up doc 05)
- **A. Explicit order index seeded from `pageIds`** (recommended there):
  single source of truth, reorder survives every path, `createdAt` kept as
  data. Core Data: `NotebookPageEntity.sortIndex` + import seeding rules
  (orphans appended, dangling dropped, duplicates de-duplicated — named
  deviations). Bundle `pages[]` written in displayed order.
- **B. `createdAt` canonical:** no new field, but silently reorders every
  existing reordered notebook on first import unless timestamps are
  rewritten (falsifying creation times). Highest silent-change risk.
- **C. Dual verbatim (bug-compatible):** store both, replicate display,
  export, and on-open repair exactly, including bundle order loss.
  Core Data: `pageIds` blob + `createdAt`, no index. Zero behaviour
  change; decision revisitable with data intact.

**Decision needed from Fred: A, B, or C** (plus, under A, bundle-import
seeding source and on-open repair replication).
