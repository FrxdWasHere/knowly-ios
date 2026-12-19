# Phase 8 release checklist

Three buckets, kept separate on purpose. A check in bucket A never
implies bucket B or C.

## A. CI-verified (standard macOS runner, iOS 18.6 simulator)

- [ ] Build for generic iOS device, iOS 16.0 deployment target
      asserted, unsigned.
- [ ] Unit tests green, including Phase 8: appearance palettes AA in
      all four variants light+dark, density touch-target floor,
      font-scale shift/clamp, pagination bounds, bounded-cache
      oversize rejection, session-marker lifecycle, interrupted-write
      sweep, corrupt-store quarantine bytes preserved, Core Data
      v1 -> current migration, privacy manifest ships + no tracking.
- [ ] UI tests green; `phase8-*` screenshots exported (applied
      palettes/density/font-scale, privacy & licences, release
      readiness, dark walk) plus the all-screens gallery.
- [ ] Backup-v2 fixture hashes verified; round-trip suite green.
- [ ] Secret scan clean (no secret-shaped strings in source/docs).
- [ ] PrivacyInfo.xcprivacy lints, declares no tracking, present in
      the built app bundle.
- [ ] Unsigned IPA packaged from the Release device build; size +
      sha256 recorded in CI and beside the artifact; version 1.0.0
      build 8, minimum OS 16.0 read back from the bundle.

## B. Device-outstanding (physical iPhone 8 Plus, iOS 16.7.x)

- [ ] Sideload the unsigned IPA (Sideloadly, Fred's Apple ID),
      launch, first-run signed-out study offline.
- [ ] Cold launch / deck list / study-open timings vs A10 budgets
      (3 s / 1 s / 1 s) with a realistic library.
- [ ] VoiceOver walk (tabs, study, quiz, settings), Dynamic Type at
      accessibility sizes, Increase Contrast + colorblind palette
      eyeball, reduced-motion behaviour.
- [ ] Backgrounding mid-study, low-memory behaviour, interrupted
      import, storage pressure, audio record/playback, Touch ID
      device, Home-button safe areas, 5.5" layout.
- [ ] Backup export -> delete -> import round-trip on device;
      notebook drawing performance; print/share sheet output.
- [ ] Free-signing reality: 7-day expiry refresh, no push/APNs.

## C. Fred rulings / owed rounds

- [ ] Distribution route: App Store vs TestFlight vs Sideloadly-only
      (metadata prepared, nothing submitted).
- [ ] Bundle identifier registration / Apple Developer enrolment
      (placeholder `com.FrxdWasHere.knowly` until verified).
- [ ] APNs push backend (designed only; no push exists yet).
- [ ] Apple/Google sign-in (email/password only today).
- [ ] D-POTATO formal ruling (Potato behaviour implemented
      device-local; formal decision record owed).
- [ ] Formal specialist-hire round stack-wide (PRs #4, #6, #7, #8,
      #9, Phase 8) before merge, per standing rule.
- [ ] CodeRabbit rounds stack-wide: PR #10 reviewed and
      dispositioned (docs/phase8/10), re-review of fix head owed;
      PRs #4/#6/#7/#8/#9 still owed. Skipped is not clean.
- [ ] Support/privacy URLs and age-rating answers for App Store
      Connect (placeholders in metadata, deliberately not invented).
- [ ] Merge order for the stack (Phase 3 -> 8), Fred merges.
