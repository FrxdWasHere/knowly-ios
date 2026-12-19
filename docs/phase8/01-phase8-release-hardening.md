# Phase 8 — Release hardening

Branch `phase8-release`, stacked on Phase 7 (`phase7-cloud-social`),
PR base `phase7-cloud-social`. Never merged by Muse; Fred merges.
Spec sections 14–17. Version **1.0.0 (8)**, iOS 16.0 minimum,
Navigation Option C, notebook sortIndex Option A, Bound Edition +
homepage accents, bundled Knowly fonts, MIT. Standard GitHub-hosted
macOS runners only, zero spending. Device validation on the physical
iPhone 8 Plus (iOS 16.7.x) is separate and still outstanding;
simulator/CI evidence never substitutes for it.

## Performance pass (A10 budgets)

Budgets in `PerformanceBudgets` (spec 3.4): cold launch < 3 s to
usable dashboard, deck list < 1 s, study open < 1 s after load. These
are targets to measure on device (`LaunchMetrics` signposts +
`secondsSinceLaunchStart()` for Instruments/manual timing), not CI
measurements — CI cannot establish A10 timings and this phase does
not pretend otherwise.

Shape-of-work fixes CI does enforce:

- `LearningScreen`/`DraftScreen` use `LazyVStack`: every real screen
  rides these scaffolds, so long lists no longer materialise every
  row up front.
- Deck library paginates (`PagedWindow`, 50/page, "Show more decks"
  with remaining count, reset on search/filter/sort). Reusable for
  courses/notebooks/chat; those lists are lazy-stack bounded today.
- Daily Review tab badge memoised in state instead of rebuilding the
  SRS queue on every render.
- Notebook image cache: count 40, cost 48 MiB charged as **decoded
  bitmap bytes** (was compressed file bytes — a small JPEG can decode
  to tens of MB), ImageIO downsampled decode capped at 1600px so a
  full-resolution bitmap is never materialised for display, purge on
  memory warning retained. `BoundedCache` makes the bound a tested
  contract for future caches.

## Accessibility pass

- VoiceOver: error banners combine with an "Error:" label; progress
  rules expose label + clamped percent value; recovery notice is a
  contained element with a labelled dismiss; existing labels/hints
  (210 accessibility modifiers across features) retained.
- Dynamic Type: account font scale now shifts relative to the user's
  iOS text size (never replaces it; accessibility sizes stay
  reachable, clamped both ends).
- Reduced motion: OS + in-app + Potato three-state policy unchanged
  and applied to decorative animation/dot-grid.
- Contrast: every applied palette (standard / high-contrast /
  colorblind-safe / both, light + dark) asserted >= 4.5:1 for accent
  and muted text on paper and on-accent text on filled accents.
- Dark walk: `phase8-30…35` screenshots (home/review/library/chat/
  settings) plus dark high-contrast+colorblind `phase8-16/17`.
  Papers still render light paper in both modes; dark surfaces still
  collapse to the background (no-box rule).
- Still device-outstanding: a real VoiceOver walk, Dynamic Type at
  accessibility sizes on the 5.5" screen, Switch Control, and
  increased-contrast eyeball on hardware.

## Density / font-scale / high-contrast / colorblind (deferred from P6)

`AppearancePolicy` is the single resolution point, applied live from
the root view when account settings or OS contrast change:

- Density compact/cozy/spacious scales vertical rhythm and row
  height; compact rows stay >= 48pt, never below the 44pt floor.
- Font scale 0.8–1.6 shifts Dynamic Type steps relative to OS size.
- High contrast (account toggle OR iOS Increase Contrast) strengthens
  muted text, hairlines and accents.
- Colorblind-safe swaps coral/grape for a blue/amber pair
  distinguishable under deuteranopia/protanopia.
- Focus-indicators toggle drives the extra button focus ring.
- Paper/print tokens are never overridden.
- DEBUG launch arguments force each variant for the screenshot
  gallery (`-knowly-force-highcontrast/-colorblind/-compact/
  -spacious/-fontscale-large`); release builds ignore them.

## Migration, crash and recovery

- Core Data v1 -> current lightweight migration test: a store written
  with the v1 model opens through the app stack, rows survive, v2
  entities writable. Backup-v2 fixture round-trips remain Phase 2's
  suite; restore-point/recovery retention bounded (newest 5).
- Corrupt store: quarantined intact with WAL/SHM sidecars, never
  deleted, fresh store + surfaced error (Phase 2 behaviour, now
  regression-tested byte-for-byte).
- Interrupted writes: temp-then-rename everywhere managed; orphan
  temp files swept on launch; destination is always old-or-new
  complete, never torn (tested).
- Abnormal exit: session marker written on active, cleared on clean
  backgrounding (iOS killing a backgrounded app is normal, not a
  crash). A surviving marker shows a recovery notice pointing at
  Settings > Backup and restore.

## Privacy, metadata, distribution preparation

- `Knowly/Resources/PrivacyInfo.xcprivacy` ships in the bundle:
  no tracking, collected types only for optional account/sync/social,
  required-reason APIs UserDefaults (CA92.1) + file timestamps
  (C617.1, app-container metadata). CI lints it, asserts
  no-tracking, and fails packaging if it is missing from the IPA.
- App Store metadata prepared in `metadata/en-US/` + doc 03;
  screenshots listing prepared from the all-screens gallery.
  **Distribution/App Store ruling is still Fred's** — nothing is
  submitted, no account is enrolled, no URL is invented.
- Release notes 1.0.0 (doc 06), TestFlight + Sideloadly docs (05),
  security review + secret scan (07), licence notices (08),
  self-audit (09), release checklist (02) separating CI-verified /
  device-outstanding / Fred rulings.

## Self-audit note

Implementer self-audit only (doc 09). Formal specialist-hire round
and CodeRabbit review are still owed stack-wide (PRs #4, #6, #7, #8,
#9 and this one); skipped/rate-limited is not clean. Findings from
any round that lands get dispositioned in follow-up commits/PRs.
