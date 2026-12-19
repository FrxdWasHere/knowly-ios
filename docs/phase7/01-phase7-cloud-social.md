# Phase 7 — Cloud and social

Spec §10 + §15 Phase 7; UI draft §2.2, §2.16, §2.17. Stacked on
Phase 6. Simulator/CI success is not iPhone 8 Plus / iOS 16 device
validation (still outstanding, docs/phase1/04).

## Client approach decision: direct REST + Phoenix Realtime

Evaluated supabase-swift v2 (stable, iOS 16+) against a direct
implementation:

- The SDK's v3 line is alpha and requires Xcode 26 / Swift 6.2;
  v2 is fast-moving with an aggressive toolchain floor. Pinning a
  v2 release is viable on today's CI (Xcode 26.3) but adds an SPM
  fetch and transitive dependencies to every zero-budget run, and
  binary size on the iPhone 8 Plus.
- Knowly needs exact PostgREST semantics regardless: `updated_at`
  compare-and-swap, ignore-duplicates chunk upserts, and
  missing-table/column/RPC probes (42P01 vs PGRST205 vs PGRST202).
- A direct client behind an `HTTPTransport` protocol is fully
  contract-testable with a mocked transport: no live user data in
  tests or CI, staging-safe by construction.

Decision: direct URLSession REST (Auth/PostgREST/Storage) +
URLSessionWebSocketTask Phoenix Channels (vsn 2.0.0), in
`Knowly/Data/Cloud/`. The transport protocol is the seam if the
SDK is adopted later. Cost accepted: realtime protocol upkeep is
ours (heartbeat, join/access-token, presence diff, bounded
reconnect; change payloads are invalidation signals, refetched
through RLS — replica identity is unknown, row images untrusted).

## Configuration and secrets

- `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY` build settings →
  Info.plist. Empty by default: cloud unconfigured, local-first,
  surfaces say so plainly. CI builds unsigned with no secrets.
- Publishable/anon key only. A `sb_secret_` key or a legacy JWT
  with `role: service_role` is refused at startup and never sent.
  Publishable keys are sent as `apikey` only, never as bearer.
- Session (access + refresh token) in the Keychain,
  this-device-only, after-first-unlock. PKCE verifier likewise.
- Demo/screenshot launch arguments force unconfigured: demo
  social data is labelled and never connects.

## Auth (email/password parity)

Web has no Google OAuth client flow; native does not invent one.
Sign in / create account / resend confirmation / password reset /
change password / sign out (local + everywhere) mirror web,
including the 8-character password floor, non-enumerating sign-in
and reset wording, and forced local token purge on sign-out.
Sign in with Apple and Google are drawn as **Proposed** only
(draft §2.2; if Google is ever added, guideline 4.8 likely
requires an Apple-equivalent option).

Deep links: `knowly://auth/callback` and
`knowly://auth/reset-password`, PKCE code exchange with an
implicit-fragment fallback. **Unknown:** server auth config
(providers, email confirmation on/off, redirect allowlist) was
not in the schema evidence — the redirect URLs must be added to
Supabase's allowlist and confirmation behaviour probed live
before this can be called verified. Sign-up handles both
outcomes (immediate session vs confirmation email).

Session expiry: proactive refresh inside 60 s of expiry, realtime
access-token re-join, non-blocking expired banner with the local
library untouched.

## Sync (chunked snapshot, web contract)

Whole-snapshot, not per-entity, exactly as web: AppState + notes
+ restorePoints + modulePrintPages. Plain ≤ 10 MiB = format 1;
larger = gzip, 512 KiB raw chunks, base64, fresh generation,
array-wrapped manifest `["__knowly_sync", manifest]`, format 2;
inline compressed envelope format 3 as schema-cache fallback.
Raw ceiling 256 MiB writer and reader; SHA-256 over raw JSON;
exact size/chunk-count validation; unknown envelopes refused.

Chunks land first; the manifest flip is the atomic commit,
compare-and-swap on `updated_at` (new timestamp forced past the
expected one). A manifest-write error is ambiguous, so a staged
generation is never discarded on that path — only on chunk-upload
failure or a lost CAS. Obsolete generations are reclaimed only
by the locked `prune_user_app_state_chunks` RPC (900 s grace;
forced erase bound to the committed revision, and only Postgres
42P01 proves nothing remains — PGRST205 never confirms an erase).
Mid-download generation flips re-read once and retry only when
the generation changed.

Missing-backend probes stay in (live state 18 Dec 2026:
unlimited-sync migration run, chunks/`format_version`/prune
verified; other deployments and schema caches lag): chunk table
absent → inline if it fits and the DB is migrated, else an
actionable error naming migration
`20261217110000_unlimited_sync_chunks.sql`; missing
`format_version` → plain writes retry without it; partly-migrated
payload-check rejection names the re-run.

Conflict model is snapshot CAS + guards, not per-domain merge
(spec §10.4 divergence, reconciled explicitly — web behaviour
wins). Initial-load decision is a port of
`decideInitialCloudLoad` (create-from-local / create-from-default
/ restore-local-snapshot / already-in-sync / upload-local /
download-cloud / defer-empty-local), including the
unparseable-lastSeen and empty-local guards. Manual sync compares
snapshot hash + cloud revision; both-changed is a visible
conflict with explicit keep-local (CAS) / keep-cloud (recovery
point first) choices. Shrink guard backs up the cloud copy
before a push under half its item count. Downloads apply through
the strict backup-v2 path (validation, recovery point,
transactional replace). Identity is re-checked after awaits so a
mid-sync sign-out/switch cannot retarget writes.

Account-switch guard (draft §2.2): signing in as a different
account than the library owner blocks all upload/download until
the user keeps separate (stash for the owner, load theirs),
exports a backup, replaces (type the target email), or stays
signed out.

Device-local boundary: Potato Mode is stripped from settings and
every restore point; the device theme override lives only in
`DeviceLocalSettings` and never enters AppState, backups, or
sync. Account theme syncs (web parity).

## Social

Friends/profiles (username + invite-code lookup RPCs, requests,
block/unblock), chat (DM/group RPCs, edit, delete-for-me, unsend,
pin, mute, reactions, reports), private chat attachments
(`chat-attachments` bucket, `chat-attachment://` markers, 50 MiB
cap, 1-hour signed URLs kept in memory only), public raster
images (`knowly-images`, 5 MiB, JPEG/PNG/WebP/GIF only),
presence/typing/read receipts gated by device-local privacy
preferences (web defaults: all on; first-use privacy sheet;
receipts reciprocal), activity feed + bulletin, study rooms
(codes, focus blocks, studying text, heartbeat/away), live
multiplayer (lobby, seeded questions from the shared deck
snapshot, host advance, 10 + speed-bonus scoring, **no XP**),
async duels (seeded shared snapshot, own-side result posting,
server-recomputed winner; +25 XP win bonus stays local-only and
is not claimed), weekly leagues (Monday week start, ties share
rank), streak races (7/14/30, day marking; winner recomputed
server-side), share links (43-char tokens, custom slugs,
restricted emails ≤ 50, expiry, revoke, anon RPC read), published
decks (list/search/publish/unpublish/remix + count RPC), privacy
controls, and account deletion (`delete_my_account` RPC;
missing RPC reported as not-enabled with the privacy-contact
fallback, never fake success; local library stays on device).

Realtime subscriptions mirror web channels (social tables,
friendships incoming, chat notifications, global + per-thread
presence/typing) with REST refetch on invalidation and a poll
fallback in live rooms.

## APNs: designed, not built (no backend evidence)

There is no APNs path today: `chat-push` is Web Push only, its
deployment/webhook/VAPID state is unconfirmed, and free-account
sideload signing cannot carry push entitlements. Native therefore
shows in-app unread counts only and requests no notification
permission (draft §2.16). To build it later, in order:

1. Paid Apple Developer account + APNs key (.p8) + push
   entitlement in the app; register for remote notifications
   only after a user-facing opt-in.
2. Server table for device tokens (user_id, token, platform,
   updated_at) with RLS (own rows only), cleaned on 410.
3. A new edge function (or extension of `chat-push`) triggered
   by the same `chat_messages` insert webhook, sending APNs
   HTTP/2 with the .p8 JWT, honouring mute/@mention and privacy
   preferences, payload = title/preview/thread id only, never
   trusting the webhook body (re-fetch with service role).
4. Deep link from notification to the thread; badge counts from
   unread threads.
5. Fred rulings needed: push opt-in default, preview content in
   notifications, and whether study-room/duel events push too.

## Unknowns carried forward

- Auth config: providers, email confirmation, redirect
  allowlist, password policy beyond the client floor.
- Edge functions: `chat-push` / `link-preview` deployment,
  verify_jwt, secrets, webhooks. Link previews degrade to plain
  links; the iOS origin would need allowlisting.
- Function execute grants per role (RPC callability inferred
  from web call sites + live existence, not proven).
- Replica identity for realtime payloads (treated as
  invalidation only).
- PostgREST exposed schemas / max rows (reads are bounded:
  chat 100, feed/bulletin/published 50, chunks paged at 200).
- Social staging environment: none exists; contract tests are
  mocked, and first live verification needs a throwaway account
  against production or a staging project (Fred's ruling).
- Weekly league XP: native publishes the progress XP figure for
  the current week entry; a true per-week XP ledger does not
  exist locally yet (web derives it from session history).
- Duel/live question sets come from the shared deck snapshot;
  decks shared before Phase 7 without a snapshot link cannot be
  played until re-shared.

## Self-audit (formal hires still owed)

Security/privacy/realtime/code-review self-audit done by the
implementer; the formal specialist-hire round and CodeRabbit
review are still owed before merge (skipped ≠ clean).

- No service-role/secret key path; config refusal tested.
- No tokens, passwords, signed URLs, or library content in logs,
  errors, or UserDefaults. Session + PKCE verifier in Keychain.
- Identity from session; client user ids only as server-guarded
  row fields. RLS + guard triggers trusted, never bypassed.
- Attachment paths scoped `<thread>/<uploader>/<uuid>`; signed
  URLs short-lived, memory-only. Public images raster-only.
- Sync: integrity checks before apply; recovery point before
  replace; ambiguous-write and erase-proof rules preserved.
- Privacy prefs device-local; presence/typing/receipts/activity/
  leagues each gated; block/report reachable from profile + chat.
- Realtime: token-scoped joins, bounded reconnect, no row-image
  trust, typing/presence stop on opt-out and on thread exit.
- Known limits: no certificate pinning (system TLS), no jailbreak
  detection, weekly-XP approximation above, link-preview edge
  function not called from native yet.
