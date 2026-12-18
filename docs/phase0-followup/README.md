# Knowly Native iOS — Phase 0 follow-up

Commissioned by Fred 18 December 2026 after reviewing the Phase 0 audit
(`../phase0/`). Instructions honoured: no native feature implementation, Phase 1
navigation not frozen, no invented backend behaviour, no silent compatibility
contract changes, work kept in an open PR, never merged.

| # | File | Contents |
|---|---|---|
| 01 | [01-pr92-reaudit.md](01-pr92-reaudit.md) | Current main `e12f1dc` re-audit: #92 mobile UI/app shell/responsive/tokens/tests vs Phase 0 baseline, #92 separated from #93, stale-test finding, native navigation options (not frozen) |
| 02 | [02-supabase-schema-checklist.md](02-supabase-schema-checklist.md) | Exact live-schema information required from Fred, read-only SQL-editor queries, pg_dump alternative, never-send list, redaction and safe-sending rules |
| 03 | [03-backup-v2-fixture-plan.md](03-backup-v2-fixture-plan.md) | Fixture acquisition/validation plan: source-generated vs derived vs synthetic-negative, determinism, provenance, Potato-leak deviation pending approval |
| 04 | [04-mac-ci-validation-strategy.md](04-mac-ci-validation-strategy.md) | Mac limitation + zero-budget GitHub macOS runner strategy, verified terms, iOS 16 simulator-runtime gap, what CI cannot validate |
| 05 | [05-notebook-page-order.md](05-notebook-page-order.md) | Page-order question with web evidence, divergence scenarios, options A/B/C; **Option A approved**, seeding/repair sub-decisions open |
| 06 | [06-revised-phase0-exit-and-decisions.md](06-revised-phase0-exit-and-decisions.md) | Revised Phase 0 exit checklist and all remaining decisions requiring Fred's approval (21 enumerated, ruled items marked) |

Headline: Phase 0 exit not yet met. Remaining items are named inputs/rulings —
live Supabase dump, fixture generation, Mac/device route, Fred's #92 phone
eyeball — not unknowns. Page-order Option A is approved; only its seeding/
repair sub-decisions remain open (Phase 5 gate, not Phase 0 exit). See doc 06.
