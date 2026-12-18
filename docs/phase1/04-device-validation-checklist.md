# Device validation — separate outstanding requirement

Fred's acceptance clarification (18 Dec 2026): **CI compilation and
simulator tests do not establish successful physical-device operation on
iOS 16.** This checklist is the only path to that claim. Status: entirely
outstanding; physical-device testing is deferred until borrowed Mac access
is available (approved build-infrastructure decision).

## What CI proves (Tier A)
Compiles for iOS 16.0 deployment target (API availability enforced);
unit tests execute on iOS 18.6 simulator, the oldest runtime on the
`macos-15` image. No current GitHub image ships an iOS 16/17 simulator
runtime (Phase 0 follow-up doc 04). Tier B (downloading an iOS 16.x
runtime in-job) is an unproven experiment, not yet attempted.

## Outstanding device checklist (iPhone 8 Plus, iOS 16.7.x, borrowed Mac)
- [ ] Signed build installs and launches (Personal Team / sideload path TBD).
- [ ] Cold launch to usable dashboard; target < 3s after setup (spec 3.4).
- [ ] Deck list / flashcard session open; target < 1s typical library.
- [ ] Memory behaviour with a large library; low-memory termination recovery.
- [ ] Background/foreground during study; interrupted-write safety.
- [ ] Touch targets and layout on 5.5" Home-button safe areas, Dynamic Type
      at largest sizes, VoiceOver pass, Reduce Motion + Potato behaviour.
- [ ] Touch ID flows if/when a biometric gate is built.
- [ ] Notebook finger-drawing feel/latency (Phase 5), audio record/playback.
- [ ] Dark/light appearance, paper surfaces light in both modes.
- [ ] Offline study with no account and no network.

Until every applicable box is checked on the physical device, status
reports must say "CI-verifiable foundation; device validation outstanding,"
never "runs on iPhone 8 Plus."
