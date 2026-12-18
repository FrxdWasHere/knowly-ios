# Unsigned .ipa + Sideloadly — preview route (Fred, 18 Dec 2026)

Fred asked for an .ipa he can sideload with Sideloadly. CI now packages one
from the existing unsigned device build and uploads it as the
`Knowly-unsigned-ipa` workflow artifact (`Knowly-unsigned.ipa`).

## What the artifact is

- A plain zip containing `Payload/Knowly.app`, built Release,
  `generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`, deployment target
  iOS 16.0, on a standard GitHub-hosted macOS runner (zero spending).
- **Unsigned**: no certificate, no provisioning profile, no entitlements
  are baked in. It cannot be installed as-is; Sideloadly re-signs it.

## Sideloadly notes (Fred's side)

- Needs a computer (Windows or Mac) with Sideloadly, iTunes/Finder drivers
  as applicable, the iPhone connected by cable, and Fred's Apple ID.
  Credentials go into Sideloadly on Fred's computer only — never into this
  repo, CI, or chat.
- **Free Apple ID signing expires after 7 days.** The app stops launching
  until it is refreshed/reinstalled through Sideloadly. A paid Apple
  Developer account would change this; that ruling is still open.
- Free accounts cap at 3 sideloaded apps on-device at once (Apple's
  limit; may change).
- The GitHub artifact download is a zip *containing*
  `Knowly-unsigned.ipa` — unzip once, then give the .ipa to Sideloadly.
  The artifact's 7-day retention is a separate clock from the app's
  7-day signing expiry.
- On Windows, Sideloadly needs Apple's mobile-device drivers (the
  non-Microsoft-Store iTunes).
- **No push/APNs** or other entitlement-gated capabilities (Sign in with
  Apple, iCloud, App Groups) work under free sideload signing. Chat push
  remains an open decision regardless.
- Sideloadly may rewrite the bundle ID (e.g. append a team-specific
  suffix) so the free provisioning profile matches. The placeholder
  `com.FrxdWasHere.knowly` is still unverified with Apple
  (docs/phase1/05-bundle-id-and-signing.md); a rewritten ID is expected
  under sideloading and is not a registration claim.
- On the phone, the developer profile may need trusting in
  Settings → General → VPN & Device Management before first launch.
- On iOS 16, Developer Mode must also be enabled before a sideloaded
  app will launch: Settings → Privacy & Security → Developer Mode,
  turn it on, restart the phone when prompted, then confirm activation
  after the restart (the toggle may only appear after the first
  install attempt). This is separate from trusting the developer
  profile above; both may be required.
- Updating = sideload the newer .ipa over the old one; whether local data
  survives depends on the bundle ID staying the same across installs.

## Verify before signing (required)

CI builds this same-named artifact from pull-request code as well as
from branches, so the artifact name alone does not prove the .ipa came
from a revision Fred approved. Before signing — on first install and
on every 7-day refresh — verify the exact GitHub Actions run the
artifact came from: a green (successful) run on `main` at the exact
approved/merged commit SHA. The one PR exception: a PR head Fred
explicitly named, built by a manually dispatched (`workflow_dispatch`)
run on that PR branch whose provenance summary shows that exact head
SHA, green, with the summary's SHA-256 matching the downloaded .ipa.
Dispatch builds the branch tip at dispatch time, so if the branch
moved after Fred named the SHA the summary will not match: discard,
do not rationalize. (Dispatch needs a same-repo branch; a fork PR
cannot use this exception.) An ordinary `pull_request` run does not qualify: CI checks
out GitHub's synthetic merge revision, so its summary SHA is the merge
commit (base-branch changes included), not the PR head Fred named —
that artifact is acceptable only if Fred explicitly approves that
exact merge SHA after checking which base and head it combines.
Note the run ID/date with the download; discard every other PR,
branch, stale, or failed-run artifact (the .ipa is uploaded before
tests run, so a red run can still leave a signable artifact). Do not sign
or install an .ipa from an untrusted or unreviewed PR run: whoever
controls that code would control what runs on the phone under the
locally provisioned app identity. Signing/installation itself stays
on Fred's computer; CI uploading an artifact cannot install anything
or obtain Fred's Apple credentials.

## Honesty limits

- CI compilation, simulator tests, and packaging this .ipa do **not**
  establish successful physical-device operation on iOS 16. Device
  validation on the iPhone 8 Plus remains a separate outstanding
  requirement (docs/phase1/04-device-validation-checklist.md); a
  successful sideload + launch by Fred would be the first real device
  evidence, and performance/accessibility validation would still follow.
- This is a preview route, not distribution: it does not settle the
  distribution-vs-no-app-stores ruling, TestFlight, or App Store.
