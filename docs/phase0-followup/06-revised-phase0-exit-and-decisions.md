# 06 — Revised Phase 0 exit checklist and decisions for Fred

Date: 18 December 2026. Supersedes the exit status in `../phase0/README.md` and
`../phase0/09-gaps-and-open-decisions.md` where they conflict. No native feature
code written, Phase 1 navigation not frozen, nothing merged.

## What this follow-up closed

- [x] **PR #92 re-audit** (doc 01): current main `e12f1dc` audited via GitHub API;
  #92 (8 files, +414/−115) cleanly separated from #93 (7 sync files, zero overlap).
  Phase 0 docs 01–04 stand; corrections to 05/06/07 itemised in doc 01 §7.
- [x] **Supabase information checklist** (doc 02): exact read-only queries and
  redaction/sending rules ready for Fred to run. The dump itself is still owed.
- [x] **Backup-v2 fixture plan** (doc 03): source-generated vs derived vs
  synthetic-negative classes, generation and validation design. Fixtures not yet
  generated.
- [x] **Mac/CI strategy** (doc 04): zero-budget GitHub macOS runner design with
  verified terms; key finding — no current runner ships an iOS 16 simulator
  runtime, so CI compiles for iOS 16 but executes on iOS 18.6+ unless the
  floor-runtime download experiment works.
- [x] **Notebook page-order question** (doc 05): web behaviour evidenced
  (`pageIds` is display truth; bundle round-trip loses reorder today), options
  A/B/C with recommendation A. **Option A approved by Fred** (doc 05 §7);
  bundle-import seeding source, on-open repair replication, and the
  duplicate-ID/dangling-ID deviations remain open sub-decisions (below).

## Revised Phase 0 exit checklist

Spec §15 Phase 0 exit: "no critical domain model or persistence area remains
represented only by assumptions."

- [x] Full AppState field mapping (phase0/01)
- [x] Complete notebook schema mapping (phase0/02); page-order Option A approved
- [x] Backup-v2 fixture inventory (phase0/03) + acquisition plan (followup/03)
- [x] Supabase inventory from repo (phase0/04) — live backend still unknown
- [x] Feature-to-route-to-service map (phase0/05), corrected for #92 (followup/01)
- [x] Golden test catalog (phase0/06), counts corrected to 2,957 declarations
- [x] Visual token extraction (phase0/07), #92 token deltas (followup/01)
- [x] License/dependency review (phase0/08)
- [ ] **Live Supabase schema dump received and reconciled** (Fred runs doc 02)
- [ ] **Backup-v2 fixtures generated and TS round-trip verified** (doc 03 plan;
  needs baseline-commit confirmation and harness approval)
- [x] **Notebook page-order ruling** (doc 05): Option A approved. Open
  sub-decisions — bundle-import seeding source, on-open repair replication,
  duplicate-ID de-duplication and dangling-ID dropping at import — **do not
  block Phase 0 exit** (the schema question is settled), but must be ruled
  before the native notebook importer is implemented (Phase 5).
- [ ] **Mac/device validation route chosen** (doc 04 Tier C decision)
- [ ] Fred's phone eyeball of merged #92 mobile UI (outstanding since merge;
  also two stale test suites pinning removed strings found in doc 01 — web-repo
  fix, separate PR, not this one)

Phase 0 exit is therefore **not yet met**, but every remaining item is now a
named input or ruling rather than an unknown. Phase 1 foundation work that does
not freeze navigation could be scoped once Fred approves; this PR does not start it.

## Every remaining decision requiring Fred's approval

Carried from phase0/09, updated with follow-up findings. Items ruled by Fred
since are marked as ruled in place; the rest remain his decisions.

1. **Bundle ID / display name** — reuse Tauri `com.FrxdWasHere.knowly` or new?
2. **Supabase Swift SDK version** — stable v2 vs v3 (Xcode 26/Swift 6.2); gated on
   CI Xcode pinning in doc 04.
3. **Sync timing** — Phase 7, or right after data layer (Phase 2)? Whole-snapshot
   CAS is parity; per-domain merge would be new behaviour.
4. **Social staging + auth scope** — all social in v1 or staged? Google OAuth does
   not exist today; adding Google/Sign in with Apple is a new-feature ruling.
5. **Mac/device route** — doc 04: approve public-repo standard-runners-only CI,
   macos-15/Xcode 26.3 + macos-26/26.6 pairing, floor-runtime experiment, and
   Tier C choice (borrowed Mac + Personal Team / sideload / defer device testing).
6. **Distribution vs no-app-stores rule** — explicit iOS exception needed for
   TestFlight/App Store + Apple Developer Program fee/eligibility, or the project
   stays a build exercise. Repo staying public is load-bearing for free CI.
7. **Licence** — **ruled 18 Dec 2026: MIT is intended for the knowly-ios
   repo** (keep its `LICENSE`); web Knowly remains CC BY-NC-SA 4.0. The
   remaining licence questions are the web licence's ShareAlike/
   NonCommercial interaction with App Store terms and contribution
   provenance (doc 08 §1), not the iOS repo's licence.
8. **Visual loudness** — brand guide vs Bound Edition; radius contradiction;
   fontScale vs Dynamic Type; #92 additions: 44px floor overriding preference,
   and the Large-preference phone side effect (doc 01) — intended or bug?
9. **Scope extras** — Arena, Papers, Report, deck merge/split, Format, public
   Library, rivalry, Shortcuts: in v1, staged, or dropped? Canonical forge flow?
10. **Direct account migration vs backup import only** for existing users.
11. **Disclosed deviations** — native Potato stripping in backup export
    (D-POTATO-1), avatar de-duplication (D-MEDIA-1), staged/transactional import
    improving on web replace-only, `byteSize` semantics, F-17 leniency,
    lying-manifest preview behaviour (doc 03 §11).
12. **Chat push** — APNs backend work or no chat notifications in v1.
13. **Notebook page order sub-decisions** — Option A is approved (doc 05 §7);
    still open: bundle-import seeding source, on-open repair replication,
    and explicit confirmation of duplicate-ID de-duplication / dangling-ID
    dropping at import. These gate the Phase 5 importer, not Phase 0 exit.
14. **Fixture generation approvals** — baseline commit pin (`6383465` vs tree
    `4232b19` discrepancy in doc 03), harness route, possible `fake-indexeddb`
    devDependency in the web repo.
15. **Supabase dump handling** — Fred runs doc 02 queries; raw dump stays out of
    the public repo; approve committing only a derived redacted summary.
16. **Stale web tests** — `app-shell-mobile-nav.test.ts` and `routes/index.test.ts`
    pin removed #92 strings; approve a separate web-repo fix PR (CI unit tests are
    currently skipped behind pre-existing lint failures, which is how this merged).

## Verification statement

Static audit and planning only. No Swift written or compiled, no Xcode/Simulator/
device test, no Supabase query run against the live project, no fixtures generated.
Web terms in doc 04 verified against official sources 18 December 2026.

## Addendum (hire review, 18 Dec 2026) — decisions 17–21 and gate split

The "16 decisions" above were not complete. Added:

17. **Publishable-summary classification** — what, if anything, derived from the
    Supabase dump (RLS matrix, auth settings, versions) may ever be committed to
    the public repo. Default until ruled: private-only.
18. **Native navigation option** — doc 01 §6 options A/B/C; Fred's ruling before
    Phase 1 shell work (not frozen by this PR). Includes dock-label truncation.
19. **iOS 16 floor confirmation** — keep floor (Xcode 27 still builds an
    iOS 16 deployment target, but iOS 16 device/simulator testing needs
    Xcode ≤26.x; CI executes 18.6+) or raise it (doc 04 §9.5).
20. **Backup import UX** — preview/confirmation behaviour for v1 (doc 03 §11.7).
21. **CI governance** — workflow CODEOWNERS/branch protection, $0 Actions
    spending limit, fork-PR approvals, secret scanning, artifact/log privacy
    (public-repo artifacts are downloadable; no real/test-account data in UI
    tests, log redaction), small-screen simulator destination + CI a11y checks.

Gate split clarification: Phase 0 exit proper = dump reconciled + fixtures
generated/verified + page-order ruling (ruled: Fred approved notebook Option A
and display-order bundle export — doc 05 §7; duplicate-ID/dangling-ID
deviations pending explicit confirmation, gating Phase 5 import, not exit) + baseline delta `4232b19 → 7486c0e`
itemised and sync-adjacent conclusions reconciled. Mac route, licence, bundle
ID, #92 phone eyeball, and security/a11y acceptance bars are Phase 1 entry gates. Baseline
correction: Phase 0 tree was `4232b19`, not `7486c0e`-equivalent (doc 01 addendum);
sync-adjacent "docs stand" claim is unproven until that delta is itemised.
