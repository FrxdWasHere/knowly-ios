# Privacy disclosures (draft for publication)

Knowly is local-first. Decks, courses, modules, notebooks and
progress are stored on your device and every core study feature
works signed out, offline, with no account.

- No analytics, no tracking, no advertising, no subscriptions, no
  in-app AI service. Prompt Forge generates prompts for a tool you
  choose; Knowly calls no AI API.
- Optional account/sync/social (Supabase): signing in starts sync
  automatically. Email address, user ID, library content (including
  notebook audio embedded in snapshots), chat messages and photos
  you send. Linked to your account, used only for app
  functionality, never for tracking or advertising. Signed out,
  nothing is uploaded.
- Microphone: voice notes you record on notebook pages. Photos:
  attachments you pick for chat. Both stay on device unless you
  export/sync or send them.
- Device-local settings (Potato Mode, theme override, reduce
  motion) never sync and never enter backups.
- Account deletion deletes cloud data; the local library remains
  yours until you delete the app or restore over it.
- Backups you export are files you control; importing replaces the
  local library, corrupt input never touches it, and a recovery
  point is saved first.

`PrivacyInfo.xcprivacy` encodes the same disclosures for the binary:
NSPrivacyTracking false, collected types email/user ID/other user
content (linked, app functionality, optional features only),
required-reason APIs UserDefaults CA92.1 (device-local settings) and
file timestamps C617.1 (metadata of files inside the app container).
Collected types: email, user ID, emails/text messages, photos or
videos, audio data, other user content — all linked, app
functionality only, optional account features only.
