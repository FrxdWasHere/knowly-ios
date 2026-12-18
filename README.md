# Knowly iOS

Native iOS rewrite of Knowly, the free local-first study workspace.
Swift + SwiftUI, iOS 16.0 minimum, iPhone 8 Plus first-class device.
Local study works offline with no account; Supabase is optional.
No analytics, tracking, ads, subscriptions, or in-app AI service.

## Status
- Phase 0 behavioral audit + follow-up: PR #1 (`phase0-audit`), open.
- Phase 1 foundation: `phase1-foundation` branch / PR, open.
  Plan and decision docs in `docs/phase1/`.
- Navigation Option C and notebook page ordering Option A approved
  18 Dec 2026 (docs/phase1/02 and 03).
- CI compiles for iOS 16 and tests on an iOS 18.6 simulator. That does
  not establish physical-device iOS 16 operation; device validation is a
  separate outstanding requirement (`docs/phase1/04-device-validation-checklist.md`).

## Building
The Xcode project is generated with XcodeGen and not committed:

```sh
brew install xcodegen
xcodegen generate
open Knowly.xcodeproj
```

Requires a Mac with Xcode 26.x (Xcode 27 drops iOS 16 support).
CI runs on standard GitHub-hosted macOS runners only, unsigned builds,
zero spending. Never use `-large`/`-xlarge` runner labels (billed even
on public repos).

## Licence
See LICENSE. (Licence ruling vs App Store terms still open.)
