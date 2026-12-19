# TestFlight and Sideloadly

## Current route: unsigned IPA + Sideloadly (Fred's ruling)

CI packages `Knowly-unsigned.ipa` (Payload/Knowly.app from the
unsigned Release device build) with a `.sha256` beside it. Verify
the hash, then Sideloadly re-signs with Fred's Apple ID on his
computer. Free-account signing expires after 7 days and must be
refreshed from a computer; push/APNs and other entitlement-gated
capabilities do not work. Packaging in CI does not establish
physical-device iOS 16 operation — Fred's sideload + launch on the
iPhone 8 Plus is that validation (checklist bucket B).

## TestFlight (prepared, gated on Fred rulings)

Requires: Apple Developer Program enrolment (paid — zero-spending
rule means Fred explicitly approves first), registered bundle ID
(replacing the placeholder), distribution certificate + provisioning
profile in CI secrets (none exist today; CI is unsigned by design),
App Store Connect record with doc 03/04 metadata, export-compliance
answer (standard HTTPS only), and a build number that increases on
every upload (1.0.0 (8) is the Phase 8 baseline; bump
CURRENT_PROJECT_VERSION per upload).

Steps once ruled: archive signed Release build -> upload via Xcode
Organizer or `xcrun altool`/Transporter -> internal testing group ->
install on the iPhone 8 Plus -> run checklist bucket B -> external
testing only after internal passes. TestFlight builds expire after
90 days. Nothing in this repo uploads anything today.
