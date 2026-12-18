# Bundle ID and signing — placeholder pending Apple verification

Fred's decision (18 Dec 2026): reuse the existing Knowly identity, pending
verification of Apple's bundle identifier and signing requirements.
This PR uses `com.FrxdWasHere.knowly` (the Tauri app id) as a
**placeholder**. Nothing here claims it is registered with Apple.

## Verified requirements (web check, 18 Dec 2026)
- Bundle ID format: letters, digits, hyphens, periods only; reverse-DNS
  convention; treated case-insensitively; must be unique. The placeholder
  satisfies the format rules. (freeCodeCamp Apple Code Signing Handbook;
  Microsoft .NET MAUI iOS distribution docs.)
- An App ID is Apple's record of the bundle ID under a developer team
  (Team ID prefix + capabilities). Explicit App IDs are required for
  capabilities such as Push Notifications (APNs — relevant to chat push,
  still an open decision), Sign in with Apple, iCloud, App Groups.
  Wildcard App IDs cannot use those capabilities.
- Signing/distribution needs: Apple Developer Program membership for
  App Store/TestFlight distribution, a signing certificate, and a
  provisioning profile linking App ID + certificate (+ registered devices
  for development builds). The bundle ID in the app must exactly match
  the registered App ID.
- Unsigned simulator builds (what CI produces) need none of this and
  cannot be installed on a physical iPhone.

## Still unverified / undecided
- Whether `com.FrxdWasHere.knowly` is available to register under Fred's
  (future) Apple team — only checkable inside an Apple Developer account.
- Whether Fred will join the Apple Developer Program (fee/eligibility),
  use a free Personal Team with 7-day sideload expiry via a borrowed Mac,
  or defer distribution (distribution-vs-no-app-stores ruling still open).
- Capabilities list (APNs etc.) — depends on chat-push decision.

Changing the bundle ID later is disruptive (App ID, profiles, keychain,
universal links), which is why it is decided before feature work — but
registration itself waits for an Apple account and a Mac.
