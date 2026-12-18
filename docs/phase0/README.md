# Knowly Native iOS — Phase 0 behavioral audit

Commissioned by Fred 18 December 2026 (spec dropped in chat). Spec: `~/workspace/user/files/Knowly_Native_iOS_Rewrite_Specification_v1.0.md` v1.0, §15 Phase 0 deliverables only. **No native feature coding yet.**

Constraints honored throughout: iOS 16.0 minimum, iPhone 8 Plus primary device, Swift/SwiftUI, Core Data not SwiftData, local-first, Supabase optional, backup-v2 contract, no analytics/ads/AI service, Paper & Ink identity. Standing rules: open PRs never merge; specialist hires + CodeRabbit routine on future PRs; no Xcode/device test claims — there is no Mac yet (Windows-only dev, macOS CI route proposed).

## Baseline

Local tree `~/workspace/work/pr90/repo` — Knowly 5.3.0, main `6383465` + pre-final PR #93 sync fixes, tree `4232b19`; merged head `7486c0e` was **not** the audited tree, and sync-adjacent conclusions are unproven until the `4232b19 → 7486c0e` delta is itemised. **Known gap: PR #92 mobile UI (`7711b60`, in current main `e12f1dc`) is not in this tree** and must be re-audited before Phase 1. No clone/fetch was attempted. The 5.0.0 clone at `~/workspace/knowly-repo` was not used.

## Deliverables

| # | File | Spec § | Contents |
|---|---|---|---|
| 01 | [01-appstate-field-mapping.md](01-appstate-field-mapping.md) | 6, 7 | 77 interfaces/inline structs, 581 fields, every field → Swift type + Core Data proposal + sync/backup inclusion; enum catalogue; SRS shape |
| 02 | [02-notebook-schema-mapping.md](02-notebook-schema-mapping.md) | 8 | 15 interfaces, 117 fields, 7 element variants, templates/sizes/palettes, IndexedDB schema, bundle/backup formats, PencilKit-vs-custom risks |
| 03 | [03-backup-v2-fixture-inventory.md](03-backup-v2-fixture-inventory.md) | 9 | Exact envelope/manifest/counts, replace-only semantics, shallow validation, Potato leak, 17-fixture proposed set (0 exist as files) |
| 04 | [04-supabase-inventory.md](04-supabase-inventory.md) | 10 | 9 migrations (1,921 lines), tables/RLS/RPCs/triggers/buckets/realtime, 158 client call sites, chunked-sync constants, repo≠backend gap |
| 05 | [05-feature-route-service-map.md](05-feature-route-service-map.md) | 11 | 84 route files → feature → services → native phase; 124 lib + 35 social + 8 notes modules; §11 coverage (Google OAuth not found) |
| 06 | [06-golden-test-catalog.md](06-golden-test-catalog.md) | 14 | 231 test files, 2,949 declarations by domain; golden candidates per §14.1; thin spots (backup-v2: 7) |
| 07 | [07-visual-token-extraction.md](07-visual-token-extraction.md) | 12 | Paper & Ink light/dark tokens exact hex, fonts, radius/density/motion, dark box/paper rules, Astryx, SwiftUI token mapping |
| 08 | [08-license-dependency-review.md](08-license-dependency-review.md) | 12.3, 16 | CC BY-NC-SA 4.0 flag, 69 direct deps all permissive, ~10 native equivalents needed, fonts OFL, distribution tension |
| 09 | [09-gaps-and-open-decisions.md](09-gaps-and-open-decisions.md) | 15, 16 | Blockers + 12 decisions for Fred (bundle ID, SDK version, sync timing, social staging, Mac route, distribution, licence…) |

## Headline findings

- Backup-v2 is replace-only, shallowly validated, non-transactional on web, and leaks `potatoMode` into the file (import ignores it). Native staged import would be a disclosed improvement.
- Repo ≠ live backend: migrations create 3 of ~30 tables, 4 of 22 RPCs. A live Supabase schema/RLS dump is a Phase 0 blocker for social.
- Google OAuth does not exist in the current client despite spec §10.5; email/password + PKCE is parity.
- Conflict model is whole-snapshot CAS, not spec §10.4 per-domain merge.
- Workspace visual truth is the Bound Edition (`DESIGN.md` + styles.css), not the marketing brand guide; Fred ruling needed on native loudness.
- Features in tree but not in spec §11 (Arena, Papers, Report, merge/split, Format, public Library, rivalry, Shortcuts) need scope rulings.

## Phase 0 exit status

Not yet met. Blockers: live Supabase dump, Mac access route, backup-v2 fixture generation, PR #92 re-audit, baseline delta `4232b19 → 7486c0e` itemisation (sync-adjacent conclusions). Notebook page-order Option A has since been approved by Fred (follow-up doc 05 §7); its seeding/repair sub-decisions remain open. See doc 09. Static audit only — suite catalogued not run, no Swift compiled, no device tested.
