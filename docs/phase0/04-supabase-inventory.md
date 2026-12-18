# Knowly Native iOS — Phase 0 Audit Chunk B (2/2)
## 04 · Supabase inventory (spec §10)

- **Spec:** `~/workspace/user/files/Knowly_Native_iOS_Rewrite_Specification_v1.0.md` §§10.1–10.5.
- **Source audited:** `~/workspace/work/pr90/repo` (5.3.0; not fetched/cloned).
  `supabase/migrations/` (9 files, 1,921 lines), `supabase/functions/` (2 edge functions),
  `supabase/config.toml` (**empty file** — no local Supabase config in repo),
  client code under `src/lib/`, `src/lib/social/`, `src/store/`, `src/integrations/supabase/`.
- **Deployment uncertainty (not fact):** migrations are run by Fred manually in the Supabase
  SQL editor. Per memory, `20261217090000_pack_pass_audit_fixes.sql` may not have been run and
  `20261217110000_unlimited_sync_chunks.sql` needs a re-run; both are unconfirmed. Several
  files say "NOT RUN / Fred: run once" in their headers. Nothing below asserts live-DB state.
- **Headline structural finding:** the 9 migrations in-repo create only **3 tables**
  (`user_app_state`, `share_links`, `user_app_state_chunks`). The entire social schema
  (profiles, friendships, chat, duels, rooms, leagues, … — 29 tables in the generated types, 30 known including chunks)
  was created by out-of-repo "combined pending / AIO" SQL that the migrations repeatedly
  reference but which is **not in this tree**. RLS for those tables therefore cannot be
  inventoried from the repo; §4 marks exactly what is and is not evidenced. A live-schema dump
  (or the combined file) is a Phase 0 blocker for social parity.

---

## 1. Migration-by-migration inventory

| # | File | Lines | Creates / changes |
|---|---|---|---|
| 1 | `20261124090000_create_user_app_state.sql` | 29 | Table `user_app_state` + RLS (select/insert/update own) |
| 2 | `20261124135100_create_share_links.sql` | 85 | Table `share_links` + owner RLS (CRUD) + RPC `read_shared_resource(text)` |
| 3 | `20261127223000_add_custom_share_urls.sql` | 49 | `share_links.custom_slug` + unique partial index; `read_shared_resource` matches token **or** slug |
| 4 | `20261208120000_add_lesson_and_cheat_sheet_share_types.sql` | 47 | Widens `resource_type` check: +`lesson`, `cheat_sheet` (7 total) |
| 5 | `20261213180000_delete_my_account.sql` | 105 | RPC `delete_my_account()` (security definer) |
| 6 | `20261213190000_security_fixes.sql` | 698 | Guard triggers (friendships/duels/streak races/days), room-insert policies, `increment_remix_count`, share expiry+payload cap, rate-limit triggers, bucket ceiling, grants. Header: "STATUS: NOT RUN" at authoring; existence-guarded vs out-of-repo tables |
| 7 | `20261213200000_chat_attachments_private_bucket.sql` | 165 | Private bucket `chat-attachments` + 4 storage policies; conditional rewrite of `knowly-images` policies |
| 8 | `20261217090000_pack_pass_audit_fixes.sql` | 297 | `friendships_guard` + `delete_my_account` replacements (account-deletion GUC), `profiles_guard` (is_verified), `knowly-images` MIME/5 MB cap, `user_app_state` 10 MB cap + delete policy, slug ≥8 (NOT VALID), 15 indexes, `link_previews`/`chat_reports` grant lockdown. **Run status unconfirmed** |
| 9 | `20261217110000_unlimited_sync_chunks.sql` | 446 | Table `user_app_state_chunks` + RLS, `user_app_state.format_version`, payload-check replacement, format-guard trigger, `prune_user_app_state_chunks` RPC, delete-guard + quota triggers, `notify pgrst, 'reload schema'`. **Re-run pending per memory** |

All are written idempotent/guarded (re-runnable), consistent with manual SQL-editor deployment.

## 2. Tables and columns

### 2.1 Created in-repo (authoritative)

**`public.user_app_state`** (migrations 1, 8, 9) — one row per account, the sync manifest row:
`user_id uuid PK → auth.users ON DELETE CASCADE`, `payload jsonb NOT NULL`
(check: object, or array with `payload->>0 = '__knowly_sync'` after migration 9),
`updated_at timestamptz NOT NULL DEFAULT now()`,
`format_version integer NOT NULL DEFAULT 1` (migration 9; 1=plain, 2=chunk manifest,
3=inline envelope), payload size cap `pg_column_size(payload) <= 10485760` NOT VALID
(migration 8 — note: cap applies to the manifest row even in chunked mode, which is fine
because manifests are small; inline envelopes must fit under it, §6).

**`public.share_links`** (migrations 2, 3, 4, 6, 8):
`id uuid PK DEFAULT gen_random_uuid()`, `owner_id uuid NOT NULL → auth.users CASCADE`,
`resource_type text` ∈ {deck, module, course, practice_quiz, print_exam, lesson, cheat_sheet},
`resource_id text NOT NULL`, `title text` (1–200 chars),
`visibility text DEFAULT 'anyone'` ∈ {anyone, restricted},
`allowed_emails text[] DEFAULT '{}'` (≤50; restricted ⇒ non-empty),
`share_token text UNIQUE` matching `^[A-Za-z0-9_-]{43}$`,
`payload jsonb` object, cap `pg_column_size <= 10485760` NOT VALID (migration 6),
`created_at/updated_at timestamptz DEFAULT now()`,
`UNIQUE(owner_id, resource_type, resource_id)`,
`custom_slug text` nullable, format `^[a-z0-9]([a-z0-9-]{1,38}[a-z0-9])$`, unique partial index,
plus ≥8-char check NOT VALID (migration 8; legacy short slugs keep working),
`expires_at timestamptz` nullable (migration 6; null = never expires).

**`public.user_app_state_chunks`** (migration 9):
`user_id uuid NOT NULL → auth.users CASCADE`, `generation uuid NOT NULL`,
`chunk_index integer` 0–100000, `data text NOT NULL` length 1–699052
(base64 of ≤512 KiB raw; 699052 = ⌈524288/3⌉×4), `created_at timestamptz DEFAULT now()`,
`PK(user_id, generation, chunk_index)`. No UPDATE policy/grant — chunks are write-once
(upsert-ignore-duplicates client-side), deleted only via prune/discard.

### 2.2 Referenced but NOT created in-repo (out-of-repo combined/AIO SQL)

Evidenced by `src/integrations/supabase/types.ts` (generated types, 29 tables; **stale** —
no `user_app_state_chunks`, no `format_version`, no `friendships.blocked_by`; hand-edited
RPC entries) and by client queries (§5). Columns below are the generated `Row` fields —
a snapshot of the live schema at generation time, not a migration guarantee:

`activity_events` (11), `bulletin_posts` (5), `chat_messages` (14: body, sender/thread,
reply_to, edited_at, deleted_for, kind, attachment_url/meta, forwarded_from, pinned_at/by),
`chat_message_reactions` (4), `chat_reports` (7), `push_subscriptions` (5: endpoint, p256dh
stored as `dh`, auth), `link_previews` (6), `chat_thread_members` (6: role, last_read_at,
muted), `chat_threads` (6: kind, title), `decks` (11) / `questions` (13) / `question_state`
(5) / `quiz_results` (4) / `sessions` (11) / `user_progress` (2) / `user_settings` (3) —
**legacy per-entity sync tables, no client `.from()` usage in this tree** (superseded by
`user_app_state` snapshot sync; still in delete-my-account list),
`duels` (20), `friendships` (6 + `blocked_by` from migration 6), `league_entries` (6),
`live_rooms` (12) / `live_room_players` (10), `profiles` (24: username, invite_code,
is_verified, avatar/banner, xp/streak fields, …), `published_decks` (13),
`streak_races` (10) / `streak_race_days` (6), `study_rooms` (9) / `study_room_members` (6).

`delete_my_account` (migrations 5/8) enumerates 28 tables it cleans (children first,
`to_regclass`-guarded), which doubles as a census of the expected live schema.

## 3. RLS policies (per table, who can do what)

### 3.1 Fully evidenced in-repo

| Table | anon | authenticated |
|---|---|---|
| `user_app_state` | nothing (revoked) | SELECT/INSERT/UPDATE own row (`auth.uid() = user_id`); DELETE own added by migration 8 (run unconfirmed) |
| `user_app_state_chunks` | nothing (revoked) | SELECT/INSERT/DELETE own rows; no UPDATE |
| `share_links` | nothing direct (revoked; read only via RPC) | Full CRUD on own rows (`owner_id = auth.uid()`); other users' links invisible even to invitees — invitee/anyone reads go through `read_shared_resource` |
| `live_room_players` | — | INSERT only own row **and** only if caller is the room host (migration 6 replaces insert policy; joiners use `join_live_room_by_code` RPC). Other verbs: out-of-repo policies, not evidenced |
| `study_room_members` | — | Same host-only direct insert (migration 6); joiners via `join_study_room_by_code` |
| `chat_reactions`/`link_previews`/`chat_reports`/`push_subscriptions` | revoked (migration 6, if tables exist) | Migration 6 grants CRUD to authenticated; migration 8 then revokes **all** on `link_previews` (edge-function/service-role only — direct writes = cache poisoning) and UPDATE/DELETE on `chat_reports`. RLS policy bodies themselves are out-of-repo |

### 3.2 Not evidenced in-repo

RLS enablement and policy bodies for profiles, friendships, chat_threads/messages/members,
duels, leagues, rooms (beyond §3.1 inserts), streak races, bulletin, activity, published
decks, push subscriptions: **absent from the 9 migrations**. Client behaviour implies
participant/member-scoped policies plus helper functions `are_friends(uuid,uuid)`,
`has_pending_friendship(uuid,uuid)`, `is_thread_member(uuid)`, `is_thread_admin(uuid)`
(referenced by migrations 6/7; definitions out-of-repo). Native social work must not assume
these policies; get a live `pg_policies` dump before Phase 7. Guard triggers (§4.2) are
defence-in-depth on top of whatever RLS exists — they assume RLS lets participants attempt
the writes they then validate.

## 4. Functions / RPCs and triggers

### 4.1 RPCs defined in-repo (all `security definer` unless noted)

| Function | Signature → returns | Caller | Behaviour |
|---|---|---|---|
| `read_shared_resource` | `(p_token text) → jsonb {title, resourceType, payload}` | anon + authenticated | Matches `share_token` **or** `custom_slug`; visibility anyone / owner / confirmed-email invitee (case-insensitive `allowed_emails`); expiry honoured (owner exempt) after migration 6. `search_path=''`, stable |
| `delete_my_account` | `() → void` | authenticated | Acts only on `auth.uid()`; deletes rows across 28 tables (guarded), storage objects (banners + chat attachments), then `auth.users` row. Migration 8 version sets `knowly.account_deletion` GUC so friendships guard permits removing others' blocks. `chat_reports` **about** the user retained as safety record (unless FK cascade). Note: chunk rows removed via `auth.users` cascade, not listed explicitly |
| `increment_remix_count` | `(p_published_id uuid) → integer` | authenticated | Auth required; owner self-remix returns count unchanged; else atomic +1 |
| `prune_user_app_state_chunks` | `(p_grace_seconds int, p_expected_user uuid, p_expected_updated_at timestamptz = null) → integer` (deleted count) | authenticated | §6.3. Advisory-locked, live-generation-preserving reclaim; grace 0 = erase proof |

### 4.2 Trigger functions defined in-repo (all security definer, `auth.uid() IS NULL` = service/dashboard bypass)

| Trigger(s) | Table / timing | Rules enforced |
|---|---|---|
| `friendships_guard_insert/update/delete` | friendships, BEFORE | Insert: requester=caller, status pending/blocked, sets `blocked_by`. Update: participants only, parties immutable (except declined→pending revive with direction swap), only addressee accepts/declines, only blocker moves/deletes a blocked row (legacy null `blocked_by` exempt), migration-8 GUC exception for account deletion |
| `duels_guard_insert/update` | duels, BEFORE | Challenger=caller, starts pending scoreless; identity fields frozen; each side writes only own score/time/hints/completed; transitions pending→active/declined/expired/completed; **winner recomputed server-side** (score → lower time → fewer hints → draw null) |
| `streak_races_guard_insert/update` | streak_races, BEFORE | Creator=player A, starts pending clockless; only player B accepts (sets clock ≤ duration); cancel from pending/active; completion recomputes winner from `streak_race_days` in UTC (first missed day loses; undecidable-yet completion rejected) |
| `streak_race_days_guard_insert/update` | streak_race_days, BEFORE | Own rows only, active-race participant, day within window ±1 day tz grace, not future beyond grace; identity frozen; completed only false→true |
| `friendships_rate_limit` | friendships, BEFORE INSERT | ≤30 requests/hour/requester |
| `chat_messages_rate_limit` | chat_messages, BEFORE INSERT | ≤60 messages/minute/sender |
| `profiles_guard` | profiles, BEFORE INSERT/UPDATE (migration 8, guarded) | `is_verified` forced false on insert, frozen on update for authenticated callers |
| `user_app_state_format_guard` | user_app_state, BEFORE INSERT/UPDATE (migration 9) | §6.2 manifest verification; advisory lock serialises flips vs prune |
| `user_app_state_chunks_delete_guard` | chunks, BEFORE DELETE (migration 9) | Live generation undeletable directly; try-lock fail-fast (deadlock avoidance) |
| `user_app_state_chunks_quota` | chunks, BEFORE INSERT (migration 9) | Per-account: ≤8192 rows and Σ(length(data)+256) ≤ 268435456 (256 MiB base64) |

Execute grants: `are_friends`/`has_pending_friendship` PUBLIC revoked → authenticated
(migration 6; definitions out-of-repo). Guard/trigger functions have no explicit execute
revokes in-repo (trigger invocation unaffected; direct RPC callability depends on live grants).

### 4.3 RPCs called by client but defined out-of-repo (18)

From §5 grep: `create_dm_thread`, `create_group_thread`, `add_group_member`,
`remove_group_member`, `leave_group_thread`, `rename_group_thread`, `delete_group_thread`,
`set_group_icon`, `latest_chat_messages_for_threads`, `edit_message`,
`delete_message_for_me`, `set_message_pin`, `set_thread_muted`, `mark_thread_read`,
`lookup_profile_by_username`, `lookup_profile_by_invite_code`, `join_live_room_by_code`,
`join_study_room_by_code`. Signatures are recoverable from call sites + `types.ts`
(e.g. `set_group_icon(p_thread_id, p_icon_image)`); security-definer status and bodies are
**not in repo** — comments assert the join-by-code pair are security definer. This is the
single biggest backend unknown for native social parity.

## 5. Storage buckets, realtime, edge functions

### 5.1 Buckets

| Bucket | Public | Limits | Policies (storage.objects) |
|---|---|---|---|
| `chat-attachments` (created migration 7) | **No** | 50 MiB (52428800); MIME allowlist: jpeg/png/webp/gif, mp4/webm/quicktime/x-m4v, webm/ogg/mp4/mpeg/wav audio, `application/octet-stream` | Path `<thread-id>/<uploader-id>/<uuid>.<ext>`. SELECT: thread members (enables signed URLs). INSERT: member into own uploader folder. UPDATE: uploader (with member re-check). DELETE: uploader only. Messages store `chat-attachment://…` markers, never URLs |
| `knowly-images` (created out-of-repo) | **Yes** (banners/group icons) | Migration 6: 50 MiB ceiling if bucket exists; migration 8: raster-only MIME (jpeg/png/webp/gif) + 5 MiB (5242880) — run unconfirmed, and header warns to confirm no legacy non-image chat files first | Conditional rewrite (migration 7, only if `is_thread_admin` exists): INSERT/UPDATE/DELETE own `banners/<uid>/…` or group-admin `group-icons/<thread-id>/…`; DELETE additionally legacy `chat-attachments/<thread-id>/…` for thread members (pre-split unsend). Public SELECT is inherent to a public bucket |

Client: `CHAT_ATTACHMENT_BUCKET="chat-attachments"` (`src/lib/social/chat-attachments.ts`,
signed URLs), `IMAGE_UPLOAD_BUCKET="knowly-images"` (`src/lib/social/image-uploads.ts`,
`getPublicUrl`). Native must use signed URLs for chat attachments and never persist them.

### 5.2 Realtime

**No `alter publication supabase_realtime` anywhere in the repo** — publication membership is
dashboard/out-of-repo state. Client subscribes to `postgres_changes` on: `chat_messages`
(thread-filtered + global INSERT for notifications), `chat_threads`, `chat_message_reactions`,
`friendships`, `live_rooms`, `live_room_players`, `study_rooms`, `study_room_members`
(9 `client.channel(...)` sites: `chat-thread:<id>`, `chat-notifications`,
`chat-reactions:<id>`, `friendships:incoming`, `room:<id>` ×2, `study-room:<id>`, plus
presence). Presence/typing is table-free: `chat-presence:<threadId>` (presence + typing
broadcast) and `chat-presence:global` (presence only), `src/lib/social/chat-presence.ts`.
Native implication: verify live publication includes those 8 tables; RLS governs change
visibility, so §3.2's unknown policies also gate realtime.

### 5.3 Edge functions (`supabase/functions/`, Deno)

| Function | Trigger / caller | Behaviour |
|---|---|---|
| `chat-push` (339 lines + README) | Database Webhook on `chat_messages` INSERT (dashboard-configured, not in repo) | Web Push to thread members minus sender; mute respected except @mention; 410/404 prunes `push_subscriptions`; payload = title/preview/thread id only. Requires secrets: service-role key, VAPID trio, `CHAT_PUSH_WEBHOOK_SECRET` header (constant-time compare); re-fetches message with service role, never trusts payload. Client half: `push_subscriptions` upsert + VAPID public key; per memory VAPID/webhook setup still pending on Fred — deployment unconfirmed. **iOS note:** Web Push ≠ APNs; native push needs a new server path, this function does not cover it |
| `link-preview` (453 lines) | Client `fetch` POST `{url}` to `/functions/v1/link-preview` with user JWT (`src/lib/social/chat-express.ts:1041`; not `functions.invoke`) | OG/Twitter meta fetch, 7-day cache in `link_previews` (service role), SSRF defences (private-IP refusal incl. redirects/DNS), 30/min/user, 5 s, 2 MB, origin allowlist (prod + localhost + Tauri — **native iOS origin will need adding**). Degrades to plain link if undeployed |

## 6. Chunked sync protocol — exact constants and guards

Client: `src/lib/cloud-app-state.ts` (841 lines), `src/lib/cloud-local-content.ts`,
`src/lib/cloud-account-switch.ts`, `src/store/cloud-sync.tsx`. Snapshot content =
AppState (Potato stripped) + `notes` + `restorePoints` (Potato stripped) + `modulePrintPages`
— same payload family as backup-v2 minus envelope/avatar/wallpaper top-level fields
(avatar/wallpaper ride inside `settings`). Sync is whole-snapshot, not per-entity;
conflict policy is compare-and-swap on `updated_at`, not merge (spec §10.4 divergence to
reconcile: current product is snapshot LWW-with-CAS + account-switch guards + recovery
backups, not per-domain merge).

### 6.1 Constants

| Constant | Value | Where |
|---|---|---|
| `MAX_CLOUD_SNAPSHOT_BYTES` (plain/inline row ceiling) | 10 MiB = 10485760 | client + DB cap (migration 8) |
| `SYNC_CHUNK_RAW_BYTES` | 512 KiB = 524288 raw compressed bytes/chunk | client; DB base64 cap 699052 chars |
| `MAX_CLOUD_RAW_BYTES` (raw JSON ceiling, writer+reader) | 256 MiB = 268435456 | client; DB format guard same cap |
| Chunk write batch | 4 rows/request (~2.7 MB base64) | `writeChunks` |
| Chunk read page | 200 rows, ordered by `chunk_index` | `readChunks` |
| `CHUNK_RECLAIM_GRACE_MS` | 15 min (900 s) | client → prune RPC |
| DB chunk quota | 8192 rows; Σ(len+256) ≤ 256 MiB per account | migration 9 trigger |
| Manifest marker | `__knowly_sync: 2`, array-wrapped `["__knowly_sync", manifest]` | client + DB |

Manifest fields: `{__knowly_sync:2, storage:"chunks"|"inline", generation?:uuid,
chunkCount, data?:string[] (inline only), compressedBytes, rawBytes, sha256}` where sha256 is
over the **raw** JSON bytes; compression is gzip; chunks are base64 slices of the compressed
stream. Bare-object manifest form is read (first build) but never written; unknown sync
envelopes are refused, never applied as a library.

### 6.2 Write path decision (`preparePayload`)

1. Plain JSON ≤10 MiB → format 1 plain object payload (legacy clients can read).
2. Else gzip+chunk: reclaim obsolete generations (best-effort) → write chunk rows under a
   fresh UUID generation (upsert, ignore-duplicates; partial-upload failure discards the
   staged generation) → format 2 wrapped manifest flip.
3. Chunk table missing (42P01/PGRST205/schema-cache): if compressed inline envelope ≤10 MiB
   **and** `format_version` column exists (migrated DB, stale cache) → format 3 inline;
   if migration genuinely absent → stop before writing, error naming migration
   `20261217110000`; if inline >10 MiB → same actionable error. Never writes bare-object
   manifest (legacy client would read it as an empty library).
4. Manifest row write: `create` = INSERT, `replace` = UPDATE … `WHERE user_id AND
   updated_at = expected` (CAS; zero rows = lost race → discard staged generation, return
   null), `overwrite` = upsert on `user_id`. New `updated_at` is client-generated ISO,
   forced > expected (+1 ms floor). Missing `format_version` column retries without it
   (format 1/3 only); payload-check rejection (23514 naming `user_app_state_payload_check`)
   → "partly migrated, re-run migration" error. Manifest-write errors are ambiguous
   (may have committed) → staged generation is **never** discarded on that path.
5. After flip: background reclaim (grace 900 s); erase path awaits forced reclaim (grace 0,
   bound to exact `expectedUpdatedAt`).

DB format guard (migration 9) independently verifies every flip: format 1 ⇒ no marker;
formats 2/3 ⇒ marker `2`, sane `rawBytes` (1–256 MiB), `compressedBytes` consistent with
`chunkCount` at 512 KiB/chunk, sha256 hex-64; format 3 ⇒ `storage:"inline"` + `data` array
length = chunkCount; format 2 ⇒ `storage:"chunks"` + generation present with **exact**
chunk count, indices 0..n−1, and exact total base64 length implied by `compressedBytes`.
Advisory xact lock on `hashtext(user_id)` serialises guard vs prune vs delete-guard.

### 6.3 Read path and reclaim

Load: select `payload, updated_at` → plain object = snapshot; wrapped/bare manifest →
fetch chunks (paged) or inline data → validate manifest integers/sha format/chunk-count
consistency → gunzip with streaming caps (declared rawBytes and 256 MiB; abort past either)
→ exact raw length + sha256 match → JSON parse → object check. Any failure leaves local
library untouched. Mid-download generation flip: re-read once, retry only if generation
changed. `prune_user_app_state_chunks`: auth required, `p_expected_user` must equal
`auth.uid()`, optional exact-`updated_at` binding (erase superseded detection), deletes
non-live generations older than grace (server clock; grace ≤0 deletes all non-live regardless
of age and raises if any remain — erase proof). No client-side delete fallback by design.
Routine reclaim failure is deferred; forced (erase) failure throws unless the chunk table
provably does not exist (42P01 only — PGRST205 never confirms erasure).

### 6.4 Account-switch / empty-library guards (`cloud-account-switch.ts`, `cloud-sync.tsx`)

Initial-load plan kinds: `create-from-local`, `create-from-default` (device library belongs
to another account → fresh start, never adopt), `restore-local-snapshot` (per-account stashed
snapshot on device), `already-in-sync`, `upload-local`, `download-cloud`,
`defer-empty-local` (empty library + no cloud copy → create nothing). Rules: empty local
never uploads over a cloud copy; unparseable `lastSeen` ⇒ treat cloud as changed (download);
identity re-checked after every await during push (sign-out/switch mid-push cannot retarget);
shrink guard backs up the old cloud copy before a push that would shrink it under half.
Native must preserve all of this (spec §10.3) — it is behaviour, not implementation detail.

## 7. Client usage map (grep of `src/`, tests excluded)

158 call sites matched `.from/.rpc/.channel/storage.from`; aggregated:

**Tables via `.from("…")` — 21 tables, 110 sites:** friendships 12, chat_messages 11,
duels 10, study_rooms 9, profiles 8, published_decks 7, user_app_state 6, live_rooms 6,
live_room_players 6, streak_races 6, study_room_members 6, chat_thread_members 5,
chat_message_reactions 4, share_links 3, activity_events 3, chat_reports 3, bulletin_posts 3,
league_entries 3, push_subscriptions 2, chat_threads 2, streak_race_days 2.
Plus `user_app_state_chunks` via a cast interface (`cloud-app-state.ts:364`, generated types
predate it). Feature mapping is by module: `src/lib/social/{chat,chat-actions,chat-express,
chat-organize,chat-presence,chat-receipts,chat-safety,chat-attachments,friendships,profiles,
duels,leagues,library,rooms,study-rooms,streak-races,activity,image-uploads}.ts`,
`src/lib/share-links.ts`, `src/lib/cloud-app-state.ts`, `src/lib/account-deletion.ts`.
Legacy tables (decks/questions/sessions/user_progress/user_settings/quiz_results/
question_state) have **zero** client usage — do not port.

**RPCs — 22 distinct, 1 site each:** the 4 in-repo (§4.1) + 18 out-of-repo (§4.3).
**Channels — 9 sites** (§5.2). **Storage — 2 buckets** (§5.1).
**Edge functions — 1 client call** (`link-preview` fetch; `chat-push` is webhook-only).
Client construction: `src/integrations/supabase/client.ts` — publishable key only
(`VITE_SUPABASE_URL`/`VITE_SUPABASE_PUBLISHABLE_KEY`), PKCE flow, persisted session,
auto-refresh, custom fetch stripping bearer for `sb_publishable_` keys. No service-role key
in client (spec §10.3 ✓). Unconfigured build (env missing) ⇒ `configured=false`, local-only
operation (spec §10.1 ✓); demo profile must not connect (memory rule).

## 8. Auth flows as implemented

- **Email/password only in this tree.** `src/store/auth.tsx`: `signInWithPassword`,
  `signUp` (min password 8 client-side, confirmation email redirect), `resend` confirmation,
  `resetPasswordForEmail` (enumeration-safe), `updateUser` password, `signOut({scope:"local"})`
  with forced local token purge on failure, `signOutEverywhere` (global scope,
  `src/lib/account-devices.ts`). Session restore races an 8 s timeout; auth-state listener is
  authoritative. Errors mapped to non-enumerating messages.
- **Google OAuth: no `signInWithOAuth` call exists in the repo.** Spec §10.5 assumes it;
  the only traces are avatar-URL trust for `*.googleusercontent.com`
  (`src/lib/auth-profile.ts`, `src/lib/use-avatar-url.ts`) and metadata prefill
  (`given_name/full_name/picture`) — suggesting OAuth was planned or exists server-side, but
  **no client flow ships**. Native Google sign-in is therefore new work (provider config,
  bundle-id/URL-scheme registration, account linking with existing email accounts), not parity.
  Flag for Fred's ruling.
- Redirects: web origin `/auth/callback` + `/auth/reset-password`; desktop Tauri
  `knowly://auth/callback|reset-password` deep link; PKCE `?code=` exchange via
  `detectSessionInUrl`. Every receiving origin must be in Supabase's redirect allowlist —
  iOS universal link / custom scheme must be added there before native auth can work.
- **Demo session:** local-only dataset (`knowly.demo-social.v1`, Alex Rivera), no Supabase
  session, no network; real SIGNED_IN/SIGNED_OUT clears it; demo sign-out clears dataset,
  library untouched (`src/lib/demo-session.ts`). Native demo must preserve the no-network rule.
- **Account deletion:** Settings → `deleteMyAccount()` → RPC (§4.1); missing-RPC reported as
  `not-enabled` with privacy-contact fallback, never fake success. Local library handling on
  deletion is a client concern separate from the RPC.
- Signed-out use is first-class: library, backup, export all local; sync/social/share-save
  require auth (share **read** works anon via RPC).

## 9. Key findings / gaps for native planning

1. **Repo ≠ backend.** 3 of 30 known tables, 4 of 22 RPCs, and almost no social RLS are in-repo.
   Phase 0 needs the combined/AIO SQL or a live schema+policies+publication dump; without it
   Phase 7 (cloud/social) cannot be scoped honestly. Generated `types.ts` is stale
   (pre-chunks) and hand-edited — regenerate after confirming migration state.
2. **Deployment uncertainty:** pack-pass (migration 8) possibly unrun; unlimited-sync
   (migration 9) re-run pending; security fixes (6) and bucket split (7) headers also say
   run-manually. Client code already degrades by detecting missing column/table/RPC —
   native must keep those probes until Fred confirms the live state.
3. Chunked sync is a hard contract (§6): formats 1/2/3, array-wrapped manifest, CAS on
   `updated_at`, DB-side flip verification, locked prune, 256 MiB raw ceiling, 512 KiB
   chunks. A native client writing plain-only payloads would be **rejected by the format
   guard only if it sets format_version wrong** — but overwriting a chunk manifest with a
   plain payload at format 1 is exactly the data-loss path the guard + wrapped manifest
   exist to prevent; native must implement the full protocol before first sync.
4. Conflict model is whole-snapshot CAS, not spec §10.4 per-domain merge — reconcile
   explicitly; do not silently invent merge semantics.
5. Google OAuth does not exist client-side (§8) despite spec §10.5; email/password + PKCE
   deep links are the parity target, Google is a new-feature decision.
6. Push: `chat-push` is Web Push only; native needs APNs + new server path. `link-preview`
   origin allowlist needs the iOS origin added.
7. Realtime publication membership is unverifiable from repo (8 tables subscribed).
8. Legacy per-entity tables are dead weight — exclude from native, keep in deletion census.
