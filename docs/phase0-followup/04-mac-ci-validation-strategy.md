# Knowly iOS — Mac / CI Validation Strategy (Phase 0 Follow-up 04)

**Date / sources accessed:** 18 December 2026
**Constraints taken as given:** Fred is Windows-only with no Mac; his test device is an
iPhone 8 Plus on iOS 16.7; minimum deployment target is iOS 16; budget is zero; the
`knowly-ios` repository is public. No native code is written or proposed here — the YAML
in §6 is a workflow *plan sketch* only.

---

## 1. The limitation, stated plainly

There is no way to compile, run, or debug a native iOS app on Windows. Xcode, the iOS
SDK, the Simulator, code signing, and device deployment exist only on macOS. So every
iOS build Knowly ever makes must happen on *someone else's Mac*: a GitHub-hosted runner,
a borrowed Mac, or (later, if budget appears) a paid Mac/cloud service.

That splits validation into three tiers, and the whole strategy is about not confusing them:

| Tier | Where | What it proves |
|---|---|---|
| **A. Compile + simulator tests** | GitHub-hosted macOS CI (free, public repo) | Code compiles for iOS 16 target; logic/unit/UI-smoke behaviour on *newer* iOS runtimes in a simulator |
| **B. Floor-runtime test** | CI, only if the iOS 16.x runtime download experiment (§5) works | Behaviour actually executing on an iOS 16.x simulator runtime |
| **C. Real-device truth** | Fred's iPhone 8 Plus (iOS 16.7), via sideload or a borrowed Mac | Performance, memory, touch/drawing feel, hardware features, real OS behaviour on the actual floor device |

Tier A is free and available today. Tier B is plausible but unproven. Tier C is the only
tier that validates the device Fred actually owns, and CI can never substitute for it (§7).

## 2. Verified GitHub terms (18 Dec 2026)

### 2.1 Cost: free for this repo, with one trap

- "Use of the standard GitHub-hosted runners is free and unlimited on public
  repositories." [1] GitHub's billing page repeats it: standard runners in public
  repositories "remain free independently and do not reduce the included compute
  usage." [2]
- **The trap: larger runners are billed even in public repositories** [2], and they
  require a payment method / Team or Enterprise plan. The macOS labels ending in
  `-large` (Intel 12-core) and `-xlarge` (M2 Pro 5-core) are larger runners. **Never use
  them.** Only the plain standard labels below are free.
- If the repo ever goes private, the free allowance is only $12/month of compute on
  GitHub Free, and macOS minutes cost $0.062/min — about 193 macOS minutes/month. [2]
  Keeping `knowly-ios` public is therefore a load-bearing part of this strategy, not a
  preference.
- Compute is free; **storage is metered separately.** Artifact storage shares a pooled
  allowance with GitHub Packages (500 MB on GitHub Free), billed hourly above the
  allowance at $0.25/GB-month; Actions cache has a separate 10 GB-per-repository
  allowance. [2] Practical consequence: short artifact retention (§6.4), or artifacts
  become the one thing that can generate a bill / blockage on a zero budget.

### 2.2 Runner labels and hardware (standard, free)

From GitHub's hosted-runners reference [1] and the runner-images repo [3]:

| Label | Arch | CPU / RAM / SSD | Status |
|---|---|---|---|
| `macos-15` | arm64 (M1) | 3 / 7 GB / 14 GB | GA; deprecation begins 2 Aug 2027, unsupported 29 Nov 2027 [4] |
| `macos-26` (= `macos-latest`) | arm64 (M1) | 3 / 7 GB / 14 GB | GA, current default |
| `macos-15-intel`, `macos-26-intel` | Intel x64 | 4 / 14 GB / 14 GB | GA; more RAM, slower/older arch — not needed |
| `xcode-27` | arm64 | 3 / 7 GB / 14 GB | Xcode 27 image — **avoid, see §4** |
| `macos-14` (+ `-large`/`-xlarge`) | — | — | **Retired 2 Nov 2026** [4][5]; any workflow still naming it fails |

Notes: arm64 is the right default (matches iPhone architecture, faster simulator).
GitHub warns macOS jobs may queue longer at peak demand. [1] Images update weekly, so
exact patch versions drift — pin what matters (§6.5) and log the rest.

### 2.3 Xcode versions and simulator runtimes actually installed

From the current image READMEs (image version 20261207.x) [4][5]:

**`macos-15` (arm64)** — Xcode 16.0–16.4 (**16.4 is the default**) plus 26.0.1, 26.1.1,
26.2, 26.3. Preinstalled iOS simulator runtimes: **18.5, 18.6, 26.0, 26.1, 26.2**
(devices include iPhone 16 family and iPhone SE 3rd gen on 18.x).

**`macos-26` (arm64)** — Xcode 26.0.1–26.6 (**26.6 default**), nothing older.
Preinstalled iOS simulator runtimes: **26.2, 26.4, 26.5** only.

**Crucial answer: no current GitHub-hosted image ships an iOS 16 (or 17) simulator
runtime.** The oldest preinstalled runtime anywhere is iOS 18.5/18.6 on `macos-15`.
GitHub's policy is at most three major.minor platform/simulator versions per image [3],
so old runtimes will never come back. §5 covers the download workaround.

### 2.4 Limits that apply even though minutes are free

- Concurrency (GitHub Free): 20 concurrent jobs total, **max 5 concurrent macOS jobs**
  account-wide. [6] A big matrix will queue, not fail — keep matrices small (§6.5).
- Each hosted job: 6-hour execution ceiling; a matrix can generate at most 256 jobs. [6]
  Irrelevant if jobs are sized sanely; set `timeout-minutes` anyway so a hung simulator
  dies in ~30 min, not 6 hours.
- Artifact/log retention: default 90 days; public repos can configure 1–90 days. [7]
  Cache: 10 GB per repository, entries evicted after 7 days without a read (default). [2][7]
- Runner disk is small (14 GB SSD spec [1]) with several Xcodes and runtimes already on
  it. Disk headroom is a real constraint for DerivedData, SPM checkouts, and especially
  the §5 runtime download.

## 3. Deployment target 16 vs. runtime testing — the distinction that matters

Three different version numbers are easy to conflate:

1. **Deployment target (iOS 16.0)** — the oldest iOS the built app will install on.
   Set in the project; the compiler enforces it: calling an API newer than iOS 16
   without an availability check is a compile error/warning. This works in CI today,
   on any runner, with any modern Xcode. Apple lists Xcode 26.6's supported deployment
   targets as iOS 15–26.5, so iOS 16 is comfortably inside the range. [8]
2. **Base SDK (e.g. iOS 26.2 / 26.5)** — the SDK the code is compiled *against*,
   determined by the Xcode version. Since 28 Apr 2026, App Store Connect uploads must
   be built with Xcode 26+ / iOS 26 SDK [9] — so the release toolchain must be Xcode
   26.x regardless of the iOS 16 floor. Note `macos-15`'s **default** Xcode is 16.4,
   which would silently produce a non-submittable build; Xcode must be pinned
   explicitly (§6.5).
3. **Simulator runtime (18.6 / 26.x, maybe 16.x via §5)** — the iOS version the app
   actually *executes* on during tests. This is the only one that catches runtime
   behaviour differences: SwiftUI/UIKit behaviour changes, deprecated-API quirks,
   availability-check branches actually taking the old path, performance
   characteristics of old frameworks.

**So: CI compile-checks the iOS 16 floor for free, but out of the box it only
*runs* the app on iOS 18.6+.** A green CI run means "compiles for iOS 16, runs on
18.6/26.x." It does not mean "runs on Fred's iPhone." Every availability-guarded code
path (the iOS 16 fallback branches) is dead code in default CI until Tier B or C
exercises it. That gap must be named in every status report, not smoothed over.

A related trap, stated precisely: **Xcode 27 drops iOS 16 *testing*, not the
iOS 16 deployment target.** Apple's table lists Xcode 27 deployment targets
as iOS 15–27, so an iOS 16.0 deployment target still builds fine under
Xcode 27 [8]. What floors at iOS 17 is device/simulator support: Xcode 27
cannot run an iOS 16 simulator or debug Fred's iPhone 8 Plus at all. So the
three axes above stay separate — deployment target (iOS 16, buildable under
Xcode 27), base SDK, and simulator/device testing (iOS 17+ under Xcode 27).
The `xcode-27` runner label and any future default that moves to Xcode 27
must be avoided **for iOS 16 device/simulator testing** — Fred's iPhone
debugging still needs Xcode ≤26.x — but Xcode 27 does not by itself force
raising the deployment floor. Pinning Xcode 26.x protects floor *testing*,
not floor *buildability*.

## 4. Recommended runner/Xcode pairing

- **Primary PR gate: `macos-15` + Xcode 26.3 (pinned).** Rationale: oldest
  preinstalled runtime (18.6) for unit/UI tests = closest available proxy to the
  floor; Xcode 26.3 satisfies the App Store SDK rule [9]; image supported until
  Nov 2027 [4], so no forced migration soon.
- **Secondary (nightly/manual, non-blocking at first): `macos-26` + Xcode 26.6
  (pinned, not `macos-latest`).** Catches newest-SDK breakage and iOS 26.x runtime
  behaviour early, before it becomes the only option.
- **Never:** `macos-latest` (moves under you), `macos-14` (retired), `-large`/`-xlarge`
  (billed), `xcode-27` (kills iOS 16 device/simulator testing, though the
  iOS 16 deployment target still builds under it — §3), Intel labels (no
  benefit here).

## 5. Tier B experiment: downloading an iOS 16.x simulator runtime in-job

Apple supports installing previously released simulator runtimes from the command
line: `xcodebuild -downloadPlatform iOS -buildVersion <version>` [10], and Xcode
26.6's simulator support range is iOS 15 or later [8], so an iOS 16.x runtime is
*within* the supported range — it is simply not preinstalled. GitHub's own mitigation
advice for missing runtimes is exactly this download step. [11]

Proposed experiment (manual `workflow_dispatch`, non-blocking):

1. On `macos-15` with Xcode 26.3 selected, check free disk, then attempt
   `xcodebuild -downloadPlatform iOS -buildVersion 16.7` (matching Fred's device;
   fall back to 16.4 if 16.7 is not served).
2. Verify with `xcrun simctl list runtimes`, create/boot an iPhone 8 Plus-class
   simulator (or nearest device type the runtime offers), run the unit-test suite
   and a launch smoke test against it.
3. Record: download size/time, disk headroom before/after, boot reliability, test
   duration. Repeat on three separate days before trusting it.

Known risks, honestly: the runtime is roughly 7–8 GB against a 14 GB-SSD runner that
already carries multiple Xcodes [1] — disk may simply not fit alongside DerivedData;
Apple may stop serving old runtime builds without notice; download time eats job
minutes (free, but slow feedback); caching the runtime image in Actions cache would
consume most of the 10 GB cache allowance [2] and evict the SPM cache. If it works,
promote it to a nightly floor job, and only later consider PR-blocking. If it fails,
record that the iOS 16 floor is validated only at Tier C, and design availability
fallbacks to be few, simple, and unit-testable without the old runtime.

Even if Tier B works, an iOS 16.7 *simulator* on an M1 runner is not an iPhone 8 Plus:
different CPU/GPU, effectively unlimited RAM, no thermal limits. It validates API
behaviour, not performance or feel.

## 6. Workflow design (plan sketch, no native code)

### 6.1 Jobs

| Job | Trigger | Runner / Xcode | Purpose |
|---|---|---|---|
| `build-and-unit` | push + PR | `macos-15`, Xcode 26.3 | Unsigned simulator build (deployment target 16.0) + unit tests on iOS 18.6 simulator |
| `device-compile` | push + PR (can be a step in above) | same | `generic/platform=iOS` build, signing disabled — proves arm64 device slice compiles/links, catches simulator-only API misuse |
| `ui-smoke` | PR | same | Small XCUITest smoke subset (launch, core navigation, one study flow) on 18.6 |
| `nightly-latest` | schedule + manual | `macos-26`, Xcode 26.6 | Full unit + UI suite on iOS 26.5 |
| `floor-runtime` | manual, later nightly | `macos-15`, Xcode 26.3 | §5 experiment: iOS 16.x runtime unit + launch smoke |
| `lint-format` | push + PR | `ubuntu-latest` (free, fast) | SwiftFormat/lint, JSON/fixture validation — keep everything possible off macOS |

### 6.2 Build & test specifics

- **Unsigned builds only in CI.** `CODE_SIGNING_ALLOWED=NO` (and no certificates,
  provisioning profiles, or Apple credentials in GitHub secrets — on a public repo
  that is both a security and a zero-budget requirement). An unsigned simulator
  `.app` is a test artifact, not something Fred can install; an unsigned device
  build cannot be installed on the iPhone at all. Signing enters the picture only
  at Tier C (§8).
- Unit tests run headless on the simulator via `xcodebuild test` with a named
  destination (device + OS pinned, e.g. iPhone 16 / iOS 18.6) so image updates
  don't silently change the test environment; if the destination disappears, the
  job fails loudly and the pin gets updated deliberately.
- **UI tests: keep expectations low.** XCUITest works headless in CI, but simulator
  UI tests are the flakiest part of any iOS pipeline (animation timing, keyboard,
  permission dialogs, first-launch state). Mitigations: tiny PR smoke subset, full
  suite nightly, disable animations in test builds, fresh simulator state per run,
  upload `.xcresult` + screenshots only on failure, and treat a UI-test failure as
  "investigate" rather than auto-blocking until the suite proves stable. UI tests
  also cannot judge whether anything *feels* right (§7).
- Snapshot tests (if adopted) must pin simulator device + OS + Xcode, or every
  image update produces false diffs.

### 6.3 Caching (SPM)

- Cache the SwiftPM cache/checkouts keyed on `Package.resolved` hash + Xcode
  version; restore-keys for partial hits. Budget: the 10 GB/repo cache [2] is
  shared with everything else — SPM cache yes, DerivedData generally no (huge,
  stale-prone, and disk is tight), simulator runtime image only if §5 proves it
  and nothing else needs the space.
- Pin dependency versions in `Package.resolved` and commit it; CI must not resolve
  floating versions.

### 6.4 Artifacts & retention

- PR runs: upload only failure diagnostics (`.xcresult`, logs) with
  `retention-days: 3–7`. Main-branch runs: simulator `.app` + test results,
  `retention-days: 14` max. Nothing at the 90-day default [7] — artifact storage
  above 500 MB is the one metered cost on a public repo [2], and old simulator
  builds have no value to Fred (he can't install them).
- Log toolchain provenance in every run: runner image version, `xcodebuild
  -version`, SDK, simulator runtime list. When CI breaks after a weekly image
  update [3], this is what makes it diagnosable from Windows.

### 6.5 Pinning & matrix discipline

- Pin runner label (`macos-15`, not `macos-latest`), Xcode version (explicit
  `xcode-select` to `/Applications/Xcode_26.3.app` or equivalent), simulator
  destination, and third-party action versions (by SHA on a public repo).
- Matrix stays at 2 legs maximum (primary + nightly-latest) — the 5-concurrent-macOS
  ceiling [6] is account-wide, and queueing delay is the real cost of "free."
- `concurrency` group per branch with cancel-in-progress for PRs; `timeout-minutes`
  on every job; `permissions: contents: read`; `pull_request` trigger only — never
  `pull_request_target` with checkout of fork code on a public repo.

### 6.6 YAML sketch (illustrative plan only)

```yaml
# PLAN SKETCH — not a committed workflow; versions to re-verify at implementation
name: ios-ci
on: [push, pull_request, workflow_dispatch]
concurrency:
  group: ios-${{ github.ref }}
  cancel-in-progress: true
permissions:
  contents: read
jobs:
  build-and-unit:
    runs-on: macos-15            # standard label = free on public repo; NEVER -xlarge
    timeout-minutes: 40
    steps:
      - uses: actions/checkout@<pinned-sha>
      - name: Select pinned Xcode (default on macos-15 is 16.4 — must override)
        run: sudo xcode-select -s /Applications/Xcode_26.3.app
      - name: Log toolchain provenance
        run: |
          xcodebuild -version; xcodebuild -showsdks
          xcrun simctl list runtimes; df -h
      - name: Cache SwiftPM (key: Package.resolved + Xcode version)
        uses: actions/cache@<pinned-sha>
        with: { path: ~/Library/Caches/org.swift.swiftpm, key: spm-... }
      - name: Build (simulator, unsigned, deployment target iOS 16.0)
        run: xcodebuild build -scheme Knowly -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
      - name: Build (device slice compile-check, unsigned)
        run: xcodebuild build -scheme Knowly -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO
      - name: Unit tests (iOS 18.6 — oldest preinstalled runtime)
        run: xcodebuild test -scheme Knowly -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6' CODE_SIGNING_ALLOWED=NO
      - name: Upload diagnostics on failure only
        if: failure()
        uses: actions/upload-artifact@<pinned-sha>
        with: { name: xcresult, path: '*.xcresult', retention-days: 7 }
  # nightly-latest: macos-26 + Xcode_26.6 + iOS 26.5 destination, full UI suite
  # floor-runtime: manual; xcodebuild -downloadPlatform iOS -buildVersion 16.7 (§5)
  unsigned-ipa:
    # Manual dispatch only — NOT every PR. Produces the unsigned device .ipa
    # the Windows sideloading route (§8.2) re-signs. WARNING: this repo is
    # public, so the uploaded artifact is downloadable by anyone and
    # re-signable by anyone; it must contain no account data, no test-account
    # credentials, and no secrets — it is a bare unsigned build only.
    if: github.event_name == 'workflow_dispatch'
    runs-on: macos-15
    timeout-minutes: 40
    steps:
      - uses: actions/checkout@<pinned-sha>
      - name: Select pinned Xcode
        run: sudo xcode-select -s /Applications/Xcode_26.3.app
      - name: Build (device, unsigned, deployment target iOS 16.0)
        run: xcodebuild build -scheme Knowly -destination 'generic/platform=iOS' -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO
      - name: Package unsigned .ipa (Payload/ zip of the device .app)
        run: |
          APP_PATH=$(find DerivedData/Build/Products -maxdepth 2 -name 'Knowly.app' -path '*iphoneos*' | head -n 1)
          test -n "$APP_PATH"
          rm -rf Payload Knowly-unsigned.ipa
          mkdir Payload
          cp -R "$APP_PATH" Payload/
          zip -r Knowly-unsigned.ipa Payload
      - name: Upload unsigned .ipa (short retention; public artifact — see warning above)
        uses: actions/upload-artifact@<pinned-sha>
        with: { name: Knowly-unsigned-ipa, path: Knowly-unsigned.ipa, retention-days: 7 }
```

## 7. What CI cannot validate (Tier C only — Fred's iPhone 8 Plus)

Apple itself warns simulators "don't replicate the performance or features of a
physical device." [12] Specifically unprovable in CI, and each needs a deliberate
on-device check before any release claim:

- **Performance/memory/thermal on A11 hardware:** launch time, scroll jank with a
  large library, deck import of thousands of questions, memory pressure and
  low-memory kills, backgrounding/termination and state restoration, battery/heat
  during long study sessions. The M1 runner is many times faster with far more RAM.
- **Touch and drawing feel:** finger drawing (PencilKit or custom canvas) latency,
  palm rejection, gesture conflicts, haptics (simulator has none), Touch ID /
  LocalAuthentication, Face ID absence handling.
- **Hardware & sensors:** camera/photo picker real captures, microphone/audio
  recording and playback routing, Bluetooth, NFC, motion sensors.
- **System integration:** push notifications (APNs requires signing + entitlements +
  a real device token), background modes, widgets/extensions on-device, iCloud /
  Sign in with Apple / associated domains entitlements, Keychain behaviour,
  local-network permission, share sheet with real apps.
- **Accessibility feel:** VoiceOver navigation order and gestures, real Dynamic Type
  at accessibility sizes on a 5.5" 1080p screen, Reduce Motion, contrast in sunlight.
  CI can check labels exist; it cannot check usability.
- **Signing & distribution:** provisioning, TestFlight, App Store submission/review,
  app thinning, install/upgrade/migration of real user data on device. These
  split by membership tier, and CI unsigned builds prove none of them:
  a free Personal Team covers development install/upgrade on Fred's own
  device (7-day profile expiry, app/device caps, no push/iCloud
  entitlements — §8.1), so on-device install/migration testing is **not**
  blocked on payment; paid Apple Developer Program membership is required
  for TestFlight/App Store distribution, restricted capabilities
  (push/iCloud/etc.), and, for upload, a signed archive — that part is out
  of scope at zero budget.
- **iOS 16.7-specific behaviour** unless/until §5 works — and even then, simulator
  ≠ device.

## 8. Zero-budget alternatives for Tier C

1. **Borrowed Mac (best option).** A friend's/school/library Mac with Xcode 26.x
   (must be ≤26.x to debug iOS 16 [8]) + Fred's free Apple Account as a Personal
   Team: build, sign, and install directly on the iPhone 8 Plus. Free-account
   limits: provisioning profiles expire after 7 days, max 3 apps per device, 10 App
   IDs / 3 devices per 7 days [13] — so each borrowed-Mac session buys a week of
   on-device testing, then the app stops launching until reinstalled. Plan device
   test sessions as batched checklists against that 7-day clock. No TestFlight, no
   push/iCloud entitlements on a free account.
2. **Sideloading from Windows (possible, with real caveats).** Tools in the
   AltStore/SideStore family re-sign an unsigned `.ipa` with a free Apple
   Account from Windows. CI produces that artifact only via the
   manual-dispatch `unsigned-ipa` job sketched in §6.6 (device `.app`
   packaged as `Payload/` zip, uploaded with short retention) — not on
   every PR; and because this repo is public, that artifact is downloadable
   by anyone and re-signable by anyone, so it must never carry account data
   or secrets. Installation runs under the same
   7-day / 3-app limits [13], with periodic refresh requiring the PC and phone on
   the same network. Caveats: it means giving Apple Account credentials to
   unofficial third-party software (security risk; never put them in CI secrets or
   the repo), capability/entitlement support is limited, refresh failures strand
   the app, and it is not an Apple-supported path. Viable as a stopgap for Fred's
   own device only; not a distribution method.
3. **Not viable / not recommended:** macOS VMs or Hackintosh on Fred's Windows PC
   (Apple licence restricts macOS to Apple hardware; unreliable, and Xcode 26
   needs a modern macOS); paid cloud Macs / larger runners / Xcode Cloud (budget
   is zero; Xcode Cloud also presupposes a paid developer membership); waiting
   for a free tier to appear.
4. **Later, if budget appears:** Apple Developer Program ($99/yr) unlocks TestFlight
   (90-day builds, no 7-day expiry), push/entitlements, and App Store submission —
   and a cheap used Apple-silicon Mac removes the borrowed-Mac dependency entirely.
   Neither is assumed anywhere in this plan.

## 9. Decisions needed from Fred

1. **Keep `knowly-ios` public and standard-runners-only** (`macos-15`/`macos-26`,
   never `-large`/`-xlarge`)? This is what makes CI free; going private caps macOS
   CI at ~193 min/month on the free plan. [2]
2. **Approve the primary/nightly pairing** (`macos-15` + Xcode 26.3 + iOS 18.6
   tests; `macos-26` + Xcode 26.6 nightly), accepting that default CI runs the app
   on iOS 18.6+, not 16.7?
3. **Approve the §5 floor-runtime experiment** as a manual, non-blocking job, with
   the understanding it may fail on disk/download and then iOS 16 runtime behaviour
   is device-only?
4. **Tier C route:** pursue a borrowed Mac for batched 7-day device-test sessions,
   accept Windows sideloading stopgap (with the credential caveat), or defer device
   testing and accept that performance/feel/hardware features stay unvalidated
   until a Mac is available?
5. **Confirm the iOS 16 floor stays** knowing Xcode 27 still builds an
   iOS 16 deployment target (deployment targets iOS 15–27 [8]) but cannot
   run/debug iOS 16 devices or simulators (support floors at iOS 17), so
   floor testing needs Xcode ≤26.x, and the floor forces
   availability-fallback code paths that CI mostly cannot execute — or is
   raising the floor (e.g. iOS 17/18) ever on the table if Tier B fails?

## 10. Sources (accessed 18 Dec 2026)

1. GitHub Docs — GitHub-hosted runners reference (labels, specs, free/unlimited on
   public repos): https://docs.github.com/en/actions/reference/runners/github-hosted-runners
2. GitHub Docs — GitHub Actions billing (public-repo free usage, larger runners
   billed, $12 Free allowance, $0.062 macOS minute, artifact/cache storage):
   https://docs.github.com/en/billing/concepts/product-billing/github-actions
3. actions/runner-images — image policy (weekly updates, ≤3 platform versions,
   label scheme): https://github.com/actions/runner-images
4. actions/runner-images — macOS 15 arm64 image README (Xcode 16.0–16.4 default
   16.4, 26.0.1–26.3; iOS runtimes 18.5/18.6/26.0–26.2; deprecation dates):
   https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md
5. actions/runner-images — macOS 26 arm64 image README (Xcode 26.0.1–26.6 default
   26.6; iOS runtimes 26.2/26.4/26.5; macOS 14 retirement announcement):
   https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md
6. GitHub Docs — Actions limits (concurrency 20 total / 5 macOS on Free, 6-hour
   job ceiling, 256-job matrix): https://docs.github.com/en/enterprise-server@3.15/actions/reference/limits
7. GitHub Docs — Managing GitHub Actions settings for a repository (90-day default
   retention, 1–90 days public; cache 10 GB default, 7-day eviction):
   https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-github-actions-settings-for-a-repository
8. Apple Developer — Xcode SDK and system requirements (Xcode 26.6: deployment
   targets iOS 15–26.5, simulator/device iOS 15+; Xcode 27: deployment
   targets iOS 15–27, simulator/device iOS 17+):
   https://developer.apple.com/support/xcode
9. Apple Developer — Upcoming Requirements (Xcode 26 / iOS 26 SDK required for
   App Store Connect uploads since 28 Apr 2026):
   https://developer.apple.com/news/upcoming-requirements/
10. Apple Developer Documentation — Downloading and installing additional Xcode
    components (`xcodebuild -downloadPlatform iOS -buildVersion <version>`):
    https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components
11. actions/runner-images issue #12541 — Xcode platform/runtime support policy and
    `downloadPlatform` mitigation: https://github.com/actions/runner-images/issues/12541
12. Apple Developer Documentation — Running your app on simulated or physical
    devices (simulators don't replicate performance/features):
    https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices
13. Apple Developer — Developer account overview / membership comparison (free
    Personal Team: 10 App IDs, 3 devices, 3 apps/device, 7-day profiles):
    https://developer.apple.com/support/compare-memberships/

---

## Addendum (hire review, 18 Dec 2026)

- Public-repo artifacts/logs are downloadable: no real or test-account data in UI tests, redact logs, treat unsigned build artifacts as re-signable. Workflow governance (CODEOWNERS, spending limit $0, fork approvals, secret scanning, `persist-credentials: false`) required before CI is implemented — doc 06 decision 21.
- Add a small-screen simulator destination (SE-class) to the PR gate; label/contrast/trait a11y checks are CI-able and should not all defer to device. YAML sketch fixes: set `-resultBundlePath`, scope `cancel-in-progress` to PRs, and keep the unsigned device `.app` packaged as the `.ipa` (`zip -r Knowly-unsigned.ipa Payload`) that the Windows sideload route in §6.6/§8 requires — do not drop the IPA packaging step.
- Tier C hygiene: borrowed-Mac separate user, sign-out, revoke Personal Team cert, wipe DerivedData; backup before 7-day profile expiry.
