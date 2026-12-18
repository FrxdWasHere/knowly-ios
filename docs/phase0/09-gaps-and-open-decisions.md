# 09 — Gaps and open decisions (Phase 0 exit review)

Date: 18 December 2026. Spec: Knowly Native iOS Rewrite Specification v1.0 §15 Phase 0, §16.
No native feature coding has started. Nothing here was compiled, run on Xcode, or tested on a device — there is no Mac in this pipeline yet.

## Audit baseline and its one known gap

- Source audited: local tree `~/workspace/work/pr90/repo`, Knowly **5.3.0**, main `6383465` plus pre-final PR #93 sync-fix commits, tree `4232b19`; merged head `7486c0e` was **not** the audited tree, and sync-adjacent conclusions are unproven until the `4232b19 → 7486c0e` delta is itemised.
- **Missing vs current main `e12f1dc`: PR #92 mobile UI overhaul** (head `7711b60`, merged 17 Dec 2026). Mobile presentation evidence, app-shell/mobile-layout tests, and any tokens it touched must be re-audited against post-#92 main before Phase 1 freezes navigation/design. No fresh clone/fetch was attempted; this gap is named, not hidden.
- The older clone `~/workspace/knowly-repo` is 5.0.0 and was not used as evidence.
- Spec §2.1 counts check out against this tree: 231 test files, 9 Supabase migrations, backup-v2 present. `src/lib/types.ts` 823 lines, `schema.ts` 1,385, `srs.ts` 728, `notes/types.ts` 329, `backup-v2.ts` 287.

## Blockers (Phase 0 exit criteria not yet met)

1. **Live Supabase schema dump missing.** Repo migrations create only 3 of ~30 known tables and 4 of 22 client-called RPCs; the social schema/RLS/realtime came from out-of-repo combined/AIO SQL, and generated DB types are stale (no chunks/format_version). Social parity (Phase 7) cannot be specified from the repo alone. Needed: a schema + policies + functions dump from the live project (Fred-run SQL or dashboard export), plus confirmation of which migrations have actually run — pack-pass `20261217090000` run unconfirmed, unlimited-sync `20261217110000` re-run still pending after PR #93.
2. **No Mac access route.** Windows-only dev; GitHub macOS CI can compile/test but cannot do SwiftUI previews, Simulator debugging, provisioning, or device install. Phase 1 exit ("app launches on iOS 16") is unverifiable until a route exists: borrowed Mac, Mac mini, cloud Mac rental, or CI-only with Fred's iPhone 8 Plus as the sole device check via TestFlight. Cost/eligibility interacts with decision 6 below.
3. **Backup-v2 golden fixtures do not exist yet.** Zero stored fixture files; 7 in-code tests only. The 17-fixture set in doc 03 must be generated (from sample profile/notebook seeds, never Fred's real library) and round-trip-verified in TypeScript before Phase 2 can claim the contract.
4. **Notebook page-order ambiguity — ruled.** `NotebookMeta.pageIds` vs `listPages` createdAt sort (bundle export uses the latter). **Fred approved Option A** (explicit `sortIndex` seeded from `pageIds`; follow-up doc 05 §7); seeding/repair sub-decisions and duplicate-ID/dangling-ID deviations remain open (Phase 5 gate).
5. **PR #92 re-audit** (above) before design/navigation freeze.

## Open decisions for Fred

1. **Bundle ID / display name.** Tauri identifier is `com.FrxdWasHere.knowly`. Reuse it for iOS (same identity, OAuth/deep-link continuity) or register a new one? Display name "Knowly" assumed.
2. **Supabase Swift SDK version.** Spec §4.1: v3 line needs Xcode 26/Swift 6.2 (prerelease); evaluate stable v2 first. Cannot lock until build host/Xcode version is chosen (blocker 2). iOS 16 floor is the constraint.
3. **Sync timing.** Phase 7 as specced (after local parity), or pull chunked-sync forward right after the data layer (Phase 2) so Fred's real library can live on the phone early? Whole-snapshot CAS is the actual conflict model — spec §10.4 per-domain merge does not exist today and would be new behavior, not parity.
4. **Social staging.** All social in v1, or staged behind a parity milestone? Blocked on the live schema dump either way. Also: **Google OAuth does not exist in the current client** (no `signInWithOAuth` anywhere) despite spec §10.5 — email/password + PKCE deep links are parity; Google (and Sign in with Apple, if App Store rules require it alongside any third-party login) is a new-feature ruling.
5. **Mac access route** (blocker 2): borrowed / bought / rented cloud Mac / CI-only.
6. **Distribution vs the no-app-stores rule.** Fred's standing rule is GitHub Releases only, no app stores. iOS cannot sideload that way: real-device installs need Apple Developer Program membership (annual fee, age/eligibility to check for a student account), TestFlight (90-day builds, tester limits) or App Store review (privacy labels, account-deletion requirement — already implemented server-side — and licence interaction below). This rule needs an explicit iOS exception or the project stays a build exercise.
7. **Licence.** Web Knowly is CC BY-NC-SA 4.0 (source-available, not OSI FOSS). **Ruled 18 Dec 2026: MIT is intended for the knowly-ios repo; keep its `LICENSE`.** Remaining: ShareAlike + NonCommercial + no-additional-restrictions vs App Store terms/DRM for web material carried into native, and Fred-as-rightsholder vs unrecorded contribution/asset provenance — not legal advice, flagged in doc 08.
8. **Visual loudness.** Brand guide (marketing: 4px borders, hard shadows, tilts) vs Bound Edition workspace (`DESIGN.md` + styles.css: hairlines, soft elevation, one coral accent). Doc 07 D1: how much brand loudness does native carry? Also radius-scale contradiction (doc 07 D3) and web fontScale 0.85–1.30 vs Dynamic Type.
9. **Scope rulings for features in tree but not in spec §11:** Arena, Papers, study Report, deck merge/split, Format tool, public Library, rivalry seasons, Shortcuts page. In v1, staged, or dropped? Duplicate flows (`forge` vs `generate`, `modules.forge` vs `modules.prompter`) need one canonical native flow.
10. **Direct migration vs backup import.** Is JSON backup-v2 import enough for existing users, or is live web-account migration required in v1? (Spec §16.6.)
11. **Potato leak fix.** Backup-v2 export currently embeds raw state, so `state.settings.potatoMode` (plus avatar/wallpaper duplicates) lands in the file; import ignores it. Native exporter stripping it is a deliberate, disclosed deviation — confirm. Likewise native staged/transactional import improves on web's no-rollback replace; confirm that's wanted, not parity-breaking.
12. **Chat push.** `chat-push` edge function is Web Push only; native needs an APNs path (new backend work + Apple credentials) or chat notifications stay out of v1.

## Honest verification statement

Static audit only. Test suite was catalogued (231 files, 2,949 declarations), not run for this audit. No Swift was written or compiled. No Xcode, Simulator, or iPhone 8 Plus test has happened. Performance targets in spec §3.4 remain unmeasured proposals. Standing rules carry forward: open PRs, never merge; specialist hires + CodeRabbit routine on every future PR.
