# Knowly iOS Phase 0 follow-up 02 — Live Supabase schema checklist for Fred

- **Why this exists:** Phase 0 doc `../phase0/04-supabase-inventory.md` found the repo
  migrations create only **3 of ~30 known tables** (`user_app_state`, `share_links`,
  `user_app_state_chunks`) and **4 of 22 client-called RPCs**. The whole social schema
  (profiles, friendships, chat, duels, rooms, leagues, …), almost all of its RLS, the other
  18 RPCs, helper functions, and realtime publication membership came from out-of-repo
  combined/AIO SQL and are **not evidenced in the repo**. Doc `../phase0/09-gaps-and-open-decisions.md`
  lists this as Phase 0 blocker 1: social parity (Phase 7) cannot be scoped honestly without
  the live schema. This checklist is the precise, safest way to get it.
- **Nothing here invents backend behaviour.** Everything requested is a read of what is
  actually deployed. Until it arrives, the unknowns in doc 04 §§3.2, 4.3, 5.2 stay unknown.
- **No native code, no live connection from Muse, no writes.** Every query below is
  `SELECT`-only. Fred runs them; Muse never connects to the project.

---

## 0. NEVER send any of these — no exceptions

Do not paste, upload, screenshot, or commit any of the following, to Muse or anywhere else:

- [ ] Service-role key / secret key (`sb_secret_…`), anon/publishable key (not needed either)
- [ ] Database password, JWT secret, or the full connection string / pooler URI
- [ ] Supabase access token, VAPID private key, webhook secret, any API key
- [ ] Data rows from any table — especially `auth.users` (no emails, IDs, hashes, metadata),
      `user_app_state` payloads, chat messages, push subscription endpoints/keys
- [ ] Storage object listings (paths embed user/thread IDs) or signed URLs
- [ ] Edge-function secret **values** (names only — see §5)
- [ ] Screenshots showing any of the above, even partially

If a query result or dump accidentally contains one of these, stop, do not send it, and
tell Muse what kind of thing it was (not the value). If a real secret ever does get sent,
say so immediately: the fix is rotation in the dashboard plus deleting our copy, and that
only works if we know.

Also not needed: the project ref. Where a URL would show `<project-ref>.supabase.co`,
redact it to `<project>.supabase.co`.

---

## 1. What we need, and why

| # | Item | Why (doc 04 reference) |
|---|---|---|
| 1 | Migration history + run-status probes for pack-pass `20261217090000` and unlimited-sync `20261217110000` | Both unconfirmed (04 §9.2); native sync must know whether chunks/format guard are live |
| 2 | All `public` tables (+ views) with RLS enabled/forced flags | Census vs the ~30 known; RLS-off table = open table |
| 3 | Columns: type, nullability, default, identity/generated | Generated `types.ts` is stale (no chunks/`format_version`/`blocked_by`) |
| 4 | Constraints incl. FK actions and `NOT VALID` flags | Several caps are `NOT VALID` by design (slug length, payload caps) |
| 5 | Indexes incl. partial predicates and validity | Pack-pass added 15; uniqueness rules live here |
| 6 | RLS policies for `public`, `storage`, `realtime` schemas | Social RLS is entirely out-of-repo (04 §3.2); also gates realtime visibility |
| 7 | Functions/RPCs: inventory **and full bodies**, security-definer flag, `search_path` config, execute grants | 18 of 22 RPCs + helpers (`are_friends`, `is_thread_member`, …) are out-of-repo (04 §4.3) |
| 8 | Triggers: definition, timing, enabled state | Guard triggers are the real write rules for friendships/duels/races/sync (04 §4.2) |
| 9 | Storage buckets config (name, public/private, size/MIME limits) + `storage.objects` policies | `knowly-images` created out-of-repo; its 5 MiB/raster cap depends on pack-pass (04 §5.1) |
| 10 | Realtime publication membership + replica identity | No `alter publication` in repo; client subscribes to 8 tables (04 §5.2) |
| 11 | Extensions, enums, domains, sequences | `pgcrypto`/`pg_cron`/`pg_net` presence changes what native can rely on; enums shape columns |
| 12 | Grants + role names/attributes/memberships (names only) | Anon vs authenticated vs service-role reachability is half the security model |
| 13 | Edge functions list: names, `verify_jwt`, version/date, secret **names** present | `chat-push`/`link-preview` deployment unconfirmed (04 §5.3); iOS push/origin planning |
| 14 | Database webhooks list: name, table, event (URL/headers redacted) | `chat-push` trigger is dashboard-configured, not in repo |
| 15 | Auth config: providers enabled, email confirmation, redirect allowlist, password/JWT settings | Email/password is parity; Google OAuth has no client flow (04 §8) — need to know if the provider is even enabled server-side |
| 16 | API (PostgREST) config: exposed schemas, max rows | What the native client can actually reach |

---

## 2. Route A (preferred): read-only SQL in the Supabase SQL editor

Run each query **exactly as written**, one at a time, in the dashboard SQL editor.
They are all `SELECT`s — nothing creates, alters, or deletes. Because the SQL editor runs
with high privilege, do not edit a query into something that writes; if one errors, send
Muse the error text (project ref redacted) and stop on that item rather than improvising.

**Saving results:** after each query, use the editor's download/export to save CSV (or copy
the result if export is unavailable) using the file names given, e.g. `01-migrations.csv`.
Zip the folder at the end. Function bodies (Q7b) contain newlines — CSV quoting handles
that; do not paste bodies into chat as loose text.

### Q0 — Migration history (file: `00-migration-history.csv`)

First check whether the migrations table exists at all:

```sql
select to_regclass('supabase_migrations.schema_migrations') as migrations_table;
```

- If it returns `supabase_migrations.schema_migrations`, run:

```sql
select version, name
from supabase_migrations.schema_migrations
order by version;
```

- If it returns null, that is itself the answer — note "no schema_migrations table".

**Important caveat:** migrations run by hand in the SQL editor may **not** be recorded in
`schema_migrations`. Absence of `20261217090000` / `20261217110000` there does **not**
prove they were not run. That is what Q0b is for.

### Q0b — Run-status probes for pack-pass + unlimited-sync (file: `00b-migration-probes.csv`)

One row of booleans, each tied to a marker only that migration creates (doc 04 §1):

```sql
select
  -- unlimited-sync 20261217110000 markers
  to_regclass('public.user_app_state_chunks') is not null
    as chunks_table_exists,
  exists (select 1 from information_schema.columns
          where table_schema = 'public' and table_name = 'user_app_state'
            and column_name = 'format_version')
    as format_version_column_exists,
  exists (select 1 from pg_proc p
          join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public' and p.proname = 'prune_user_app_state_chunks')
    as prune_chunks_rpc_exists,
  -- pack-pass 20261217090000 markers
  exists (select 1 from pg_trigger
          where tgname = 'profiles_guard' and not tgisinternal)
    as profiles_guard_trigger_exists,
  exists (select 1 from pg_policies
          where schemaname = 'public' and tablename = 'user_app_state'
            and cmd = 'DELETE')
    as user_app_state_delete_policy_exists,
  exists (select 1 from pg_proc p
          join pg_namespace n on n.oid = p.pronamespace
          where n.nspname = 'public'
            and pg_get_functiondef(p.oid) ilike '%knowly.account_deletion%')
    as account_deletion_guc_present,
  (select file_size_limit from storage.buckets where id = 'knowly-images')
    as knowly_images_size_limit,
  (select allowed_mime_types from storage.buckets where id = 'knowly-images')
    as knowly_images_mime_types;
```

Reading it: chunks table + `format_version` + prune RPC all true ⇒ unlimited-sync has run
at least once (whether the post-PR-#93 **re-run** happened cannot be told from schema alone
if the re-run changed function bodies — Q7b bodies settle that). `profiles_guard` +
delete policy + GUC + 5242880 (5 MiB) image cap ⇒ pack-pass has run. Mixed results mean a
partial state — send as-is; do not "fix" anything to make it consistent.

### Q1 — Tables and views, RLS flags (file: `01-tables.csv`)

```sql
select n.nspname as schema_name,
       c.relname as table_name,
       case c.relkind when 'r' then 'table' when 'p' then 'partitioned table'
                      when 'v' then 'view' when 'm' then 'materialized view'
                      when 'f' then 'foreign table' else c.relkind::text end as kind,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced,
       case c.relreplident when 'd' then 'default' when 'n' then 'nothing'
                           when 'f' then 'full' when 'i' then 'index'
                           else c.relreplident::text end as replica_identity,
       pg_get_userbyid(c.relowner) as owner_role
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r','p','v','m','f')
order by c.relname;
```

### Q2 — Columns (file: `02-columns.csv`)

Defaults can theoretically embed a literal secret — scan this file with §4 before sending.

```sql
select table_name,
       ordinal_position,
       column_name,
       data_type,
       udt_name,
       character_maximum_length,
       numeric_precision,
       numeric_scale,
       is_nullable,
       column_default,
       is_identity,
       identity_generation,
       is_generated,
       generation_expression
from information_schema.columns
where table_schema = 'public'
order by table_name, ordinal_position;
```

### Q3 — Constraints (file: `03-constraints.csv`)

`validated = false` marks `NOT VALID` constraints (expected for some caps — doc 04 §2).

```sql
select conrelid::regclass::text as table_name,
       conname as constraint_name,
       case contype when 'p' then 'primary key' when 'f' then 'foreign key'
                    when 'u' then 'unique' when 'c' then 'check'
                    when 'x' then 'exclusion' else contype::text end as kind,
       pg_get_constraintdef(oid) as definition,
       convalidated as validated
from pg_constraint
where connamespace = 'public'::regnamespace and conrelid <> 0
order by table_name, kind, constraint_name;
```

Note: foreign keys pointing at `auth.users` will show as such — that is schema, fine to send.
No `auth.users` rows are involved.

### Q4 — Indexes (file: `04-indexes.csv`)

```sql
select schemaname, tablename, indexname, indexdef
from pg_indexes
where schemaname = 'public'
order by tablename, indexname;
```

```sql
select c.relname as index_name,
       t.relname as table_name,
       i.indisunique as is_unique,
       i.indisprimary as is_primary,
       i.indisvalid as is_valid,
       pg_get_expr(i.indpred, i.indrelid) as partial_predicate
from pg_index i
join pg_class c on c.oid = i.indexrelid
join pg_class t on t.oid = i.indrelid
join pg_namespace n on n.oid = t.relnamespace
where n.nspname = 'public'
order by t.relname, c.relname;
```

(Save both results into `04-indexes.csv` one after the other, or as `04a`/`04b`.)

### Q5 — RLS policies: public + storage + realtime (file: `05-policies.csv`)

Policy expressions can contain a hardcoded email or user ID — scan with §4 before sending,
redact the literal, keep the structure.

```sql
select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where schemaname in ('public', 'storage', 'realtime')
order by schemaname, tablename, policyname;
```

Plus the dangerous complement — RLS-enabled tables with **no** policies, and tables with
RLS off entirely (save as `05b-rls-gaps.csv`):

```sql
select c.relname as table_name,
       c.relrowsecurity as rls_enabled,
       count(p.policyname) as policy_count
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
left join pg_policies p
  on p.schemaname = 'public' and p.tablename = c.relname
where n.nspname = 'public' and c.relkind in ('r','p')
group by c.relname, c.relrowsecurity
order by c.relname;
```

### Q6 — Views definitions, if any (file: `06-views.csv`)

Skip the two definition queries if Q1 showed no views/materialized views.
`reloptions` carries the view security options (`security_invoker` /
`security_barrier`) — a view without `security_invoker` runs with its owner's
rights, so this column is part of the security model, not decoration.

```sql
select v.schemaname, v.viewname, c.reloptions, v.definition
from pg_views v
join pg_namespace n on n.nspname = v.schemaname
join pg_class c on c.relnamespace = n.oid and c.relname = v.viewname
where v.schemaname = 'public'
order by v.viewname;
```

```sql
select v.schemaname, v.matviewname, c.reloptions, v.definition
from pg_matviews v
join pg_namespace n on n.nspname = v.schemaname
join pg_class c on c.relnamespace = n.oid and c.relname = v.matviewname
where v.schemaname = 'public'
order by v.matviewname;
```

Plus RLS enabled/forced flags for the two non-`public` tables whose policies
Q5 collects (save as `06b-storage-realtime-rls.csv`; a missing row means that
table does not exist, which is itself the answer):

```sql
select n.nspname as schema_name,
       c.relname as table_name,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where (n.nspname, c.relname) in (('storage', 'objects'),
                                 ('realtime', 'messages'))
order by n.nspname, c.relname;
```

### Q7a — Function/RPC inventory, no bodies (file: `07a-functions-inventory.csv`)

Extension-owned functions are excluded. `security_definer = true` + `config` (look for a
pinned `search_path`) are the two fields that matter most.

```sql
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_function_result(p.oid) as returns,
       l.lanname as language,
       p.prosecdef as security_definer,
       p.provolatile as volatility,
       p.proconfig as config,
       pg_get_userbyid(p.proowner) as owner_role
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
join pg_language l on l.oid = p.prolang
where n.nspname = 'public'
  and not exists (select 1 from pg_depend d
                  where d.objid = p.oid and d.deptype = 'e' and classid = 'pg_proc'::regclass)
order by p.proname, arguments;
```

### Q7b — Function/RPC full bodies (file: `07b-function-bodies.csv`)

This is the single most valuable file — it contains the 18 out-of-repo RPCs, the helper
functions, and every guard trigger body. It is also the most likely place for an embedded
secret, webhook URL, or hardcoded ID. **Run the §4 redaction scan on this file before
sending, without exception.**

```sql
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_functiondef(p.oid) as definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind in ('f', 'p', 'w')
  and not exists (select 1 from pg_depend d
                  where d.objid = p.oid and d.deptype = 'e' and classid = 'pg_proc'::regclass)
order by p.proname, arguments;
```

The `prokind in ('f', 'p', 'w')` filter is load-bearing: `pg_get_functiondef`
errors on aggregates (`'a'`), but supports ordinary functions, procedures,
and window functions (`'w'`), so window-function bodies are included here. Inventory aggregates separately (names/arguments/owner
only, save as `07c-aggregates.csv`; empty is an answer):

```sql
select p.proname as aggregate_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_userbyid(p.proowner) as owner_role
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.prokind = 'a'
  and not exists (select 1 from pg_depend d
                  where d.objid = p.oid and d.deptype = 'e' and classid = 'pg_proc'::regclass)
order by p.proname, arguments;
```

Non-`public` helper schemas, names first (save as `07d-helper-schemas.csv`) —
if a helper schema beyond the usual Supabase system schemas appears, Muse
will ask for its function inventory next; do not improvise that here:

```sql
select nspname as schema_name
from pg_namespace
where nspname not like 'pg\_%'
  and nspname <> 'information_schema'
order by nspname;
```

Extension-owned function execute grants (save as
`07e-extension-function-grants.csv`) — Q7a/Q7b/Q14 exclude extension-owned
functions, but who can call them (e.g. `pg_net`) is still part of the audit.
A null `proacl` means the default ACL (owner full + `PUBLIC` EXECUTE), so it
is expanded with `acldefault` before `aclexplode`; an explicit empty ACL
stays empty. Grantee `0` is `PUBLIC`:

```sql
select n.nspname as schema_name,
       p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       case when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       a.privilege_type,
       a.is_grantable
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
cross join lateral aclexplode(
  coalesce(p.proacl, acldefault('f'::"char", p.proowner))) a
where exists (select 1 from pg_depend d
              where d.objid = p.oid and d.deptype = 'e' and classid = 'pg_proc'::regclass)
order by n.nspname, p.proname, arguments, grantee, a.privilege_type;
```

### Q8 — Triggers (file: `08-triggers.csv`)

`tgenabled`: `O` = enabled, `D` = disabled (a disabled guard is a finding, send as-is).
The filter selects a trigger when **either** its table's schema **or** its
function's schema is `public`: this captures triggers on public tables that
call helper functions in another schema, and triggers whose function is in
`public` regardless of table schema — including any `auth.users`
profile-creation or `storage.objects` triggers — while still selecting no
`auth` rows, only trigger metadata.

```sql
select table_ns.nspname as table_schema,
       c.relname as table_name,
       t.tgname as trigger_name,
       t.tgenabled as enabled_code,
       func_ns.nspname as function_schema,
       p.proname as function_name,
       pg_get_triggerdef(t.oid) as definition
from pg_trigger t
join pg_class c on c.oid = t.tgrelid
join pg_namespace table_ns on table_ns.oid = c.relnamespace
join pg_proc p on p.oid = t.tgfoid
join pg_namespace func_ns on func_ns.oid = p.pronamespace
where (table_ns.nspname = 'public' or func_ns.nspname = 'public')
  and not t.tgisinternal
order by table_ns.nspname, c.relname, t.tgname;
```

Plus event triggers (save as `08b-event-triggers.csv`; empty is an answer) —
name/event/function only:

```sql
select e.evtname as event_trigger_name,
       e.evtevent as event,
       e.evtenabled as enabled_code,
       func_ns.nspname as function_schema,
       p.proname as function_name
from pg_event_trigger e
join pg_proc p on p.oid = e.evtfoid
join pg_namespace func_ns on func_ns.oid = p.pronamespace
order by e.evtname;
```

### Q9 — Storage buckets config (file: `09-buckets.csv`)

Bucket config only. Do **not** query `storage.objects` rows. (Bucket policies are already
in Q5 via `schemaname = 'storage'`.)

```sql
select id, name, public, file_size_limit, allowed_mime_types, created_at, updated_at
from storage.buckets
order by id;
```

### Q10 — Realtime publication (file: `10-realtime.csv`)

```sql
select pubname, puballtables, pubinsert, pubupdate, pubdelete
from pg_publication
order by pubname;
```

```sql
select pubname, schemaname, tablename
from pg_publication_tables
where pubname = 'supabase_realtime'
order by schemaname, tablename;
```

Expected from the client (doc 04 §5.2): `chat_messages`, `chat_threads`,
`chat_message_reactions`, `friendships`, `live_rooms`, `live_room_players`, `study_rooms`,
`study_room_members`. Extra or missing tables are both findings — send as-is.

### Q11 — Extensions (file: `11-extensions.csv`)

```sql
select e.extname, e.extversion, n.nspname as schema_name
from pg_extension e
join pg_namespace n on n.oid = e.extnamespace
order by e.extname;
```

### Q12 — Enums and domains (file: `12-enums-domains.csv`)

```sql
select n.nspname as schema_name,
       t.typname as enum_name,
       string_agg(e.enumlabel, ', ' order by e.enumsortorder) as labels
from pg_type t
join pg_namespace n on n.oid = t.typnamespace
join pg_enum e on e.enumtypid = t.oid
where n.nspname = 'public'
group by n.nspname, t.typname
order by t.typname;
```

```sql
select t.typname as domain_name,
       format_type(t.typbasetype, t.typtypmod) as base_type,
       t.typdefault as domain_default,
       t.typnotnull as not_null
from pg_type t
join pg_namespace n on n.oid = t.typnamespace
where n.nspname = 'public' and t.typtype = 'd'
order by t.typname;
```

Domain check constraints (empty if there are no domains):

```sql
select conname as constraint_name,
       pg_get_constraintdef(oid) as definition,
       convalidated as validated
from pg_constraint
where connamespace = 'public'::regnamespace and contypid <> 0
order by conname;
```

### Q13 — Sequences, shape only (file: `13-sequences.csv`)

Deliberately **no current/last values** — those are data, not schema.

```sql
select sequence_name, data_type, start_value, minimum_value, maximum_value,
       increment, cycle_option
from information_schema.sequences
where sequence_schema = 'public'
order by sequence_name;
```

### Q14 — Grants and roles, names only (files: `14a`–`14g`)

Grants come from the catalog ACLs (`aclexplode`), **not** the
`information_schema` grant views: those views are privilege-filtered and can
silently omit `anon`/`authenticated` grants — exactly the reachability this
section exists to measure. A **null** ACL means the default ACL (for
functions: owner full + `PUBLIC` EXECUTE), and `aclexplode(null)` yields no
rows, so each query expands
`aclexplode(coalesce(<acl>, acldefault(<kind>, <owner>)))` first.
`coalesce` preserves an explicit empty ACL (`'{}'`) as empty — only null
gets the default. Grantee `0` renders as `PUBLIC`, otherwise the role name.

Table/view/sequence grants (file: `14a-table-grants.csv`):

```sql
select n.nspname as schema_name,
       c.relname as object_name,
       case c.relkind when 'r' then 'table'
                      when 'p' then 'partitioned table'
                      when 'v' then 'view'
                      when 'm' then 'materialized view'
                      when 'f' then 'foreign table'
                      when 'S' then 'sequence'
                      else c.relkind::text end as object_kind,
       case when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       a.privilege_type,
       a.is_grantable
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
cross join lateral aclexplode(
  coalesce(c.relacl,
           acldefault(case when c.relkind = 'S' then 's'::"char"
                           else 'r'::"char" end,
                      c.relowner))) a
where n.nspname = 'public'
  and c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
order by c.relname, grantee, a.privilege_type;
```

Column grants (file: `14b-column-grants.csv`; often empty — empty is an
answer). Only non-null `attacl` rows are expanded: a null column ACL means
no column-level grants beyond the table ACL above, not a default grant:

```sql
select n.nspname as schema_name,
       c.relname as table_name,
       att.attname as column_name,
       case when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       a.privilege_type,
       a.is_grantable
from pg_attribute att
join pg_class c on c.oid = att.attrelid
join pg_namespace n on n.oid = c.relnamespace
cross join lateral aclexplode(att.attacl) a
where n.nspname = 'public'
  and att.attacl is not null
  and att.attnum > 0
  and not att.attisdropped
order by c.relname, att.attnum, grantee, a.privilege_type;
```

Function execute grants — who can call each RPC, incl. `PUBLIC`/`anon`
(file: `14c-function-grants.csv`; extension-owned functions are excluded
here as in Q7a and covered by the `07e` query in Q7b instead):

```sql
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       case when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       a.privilege_type,
       a.is_grantable
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
cross join lateral aclexplode(
  coalesce(p.proacl, acldefault('f'::"char", p.proowner))) a
where n.nspname = 'public'
  and not exists (select 1 from pg_depend d
                  where d.objid = p.oid and d.deptype = 'e' and classid = 'pg_proc'::regclass)
order by p.proname, arguments, grantee, a.privilege_type;
```

Schema usage grants (file: `14d-schema-grants.csv`):

```sql
select n.nspname as schema_name,
       case when a.grantee = 0 then 'PUBLIC'
            else pg_get_userbyid(a.grantee) end as grantee,
       a.privilege_type,
       a.is_grantable
from pg_namespace n
cross join lateral aclexplode(
  coalesce(n.nspacl, acldefault('n'::"char", n.nspowner))) a
where n.nspname in ('public', 'storage', 'realtime')
order by n.nspname, grantee, a.privilege_type;
```

Default privileges (file: `14e-default-privileges.csv`):

```sql
select pg_get_userbyid(defaclrole) as for_role,
       defaclnamespace::regnamespace::text as in_schema,
       defaclobjtype as object_type,
       defaclacl as default_acl
from pg_default_acl;
```

Roles — names and attributes only. **Never** select `rolpassword` or anything from
`pg_authid`; the query below deliberately does not:

```sql
select rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb,
       rolcanlogin, rolreplication, rolbypassrls, rolconnlimit
from pg_roles
order by rolname;
```

Role memberships (names only):

```sql
select r.rolname as member_of, m.rolname as member
from pg_auth_members am
join pg_roles r on r.oid = am.roleid
join pg_roles m on m.oid = am.member
order by r.rolname, m.rolname;
```

### Q15 — Server version (one line, include in your message)

```sql
select current_setting('server_version') as server_version;
```

---

## 3. Route B (alternative): `pg_dump --schema-only`, run locally

Only if Fred already has / can get the connection string **on his own machine** from the
dashboard (Connect → Session pooler or Direct connection). The connection string itself
**never** leaves that machine: not into chat, not into a file in the repo, not into shell
history if avoidable.

```bash
# bash/zsh — password-free URI only; password at the silent prompt, on your machine only
printf 'Connection URI without password (local only): '; read -r DATABASE_URL
printf 'Database password (local only): '; stty -echo; read -r DB_PASSWORD; stty echo; echo
PGPASSWORD="$DB_PASSWORD" pg_dump "$DATABASE_URL" --schema-only --no-owner --schema=public \
  --file=knowly-schema-public.sql
unset DATABASE_URL DB_PASSWORD
```

```powershell
# PowerShell — password-free URI only; password at the silent prompt, removed after
$DatabaseUri = Read-Host "Connection URI without password (local only)"
$DbPassword = Read-Host "Database password (local only)" -AsSecureString
$Bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($DbPassword)
try {
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($Bstr)
  pg_dump $DatabaseUri --schema-only --no-owner --schema=public `
    --file=knowly-schema-public.sql
} finally {
  Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($Bstr)
  Remove-Variable DatabaseUri, DbPassword, Bstr -ErrorAction SilentlyContinue
}
```

Rules for Route B:

- `--schema-only` and `--schema=public` are both mandatory. **Never dump the `auth`
  schema** (that is user data territory) and never run a dump without `--schema-only`.
- Keep privileges in the dump (do **not** add `--no-privileges`) — grants are part of what
  we need, and they contain role names only. `--no-owner` removes owner names
  from the dump (noise for restore purposes), but function owners are still
  needed — a `security definer` function's effective role is its owner — so
  run Q1 (table/view `owner_role`) and the Q7a inventory (function
  `owner_role`) alongside the dump — a view without `security_invoker`
  runs with its owner's rights, so the view audit needs relation owners
  too; see the still-needed list below.
- `pg_dump` major version should be ≥ the server major version (Q15); an older client
  against a newer server can fail or silently miss things. If it errors, send the error
  text (URI redacted) and fall back to Route A — do not hunt for flags that widen scope.
- A schema-only dump is **not automatically safe to send**: it still contains function
  bodies, column defaults, and comments. Run the full §4 scan on the `.sql` file first.
- Route B replaces Q1–Q6, Q7b, Q12, Q13, and Q14's public-schema grant blocks
  only — a `--schema=public` dump does not contain Q8's cross-schema triggers
  (e.g. on `auth.users`/`storage.objects` with a `public` function), Q14d
  schema grants for `storage`/`realtime`, the `07d` helper-schema list, `07e`
  extension-function grants, the Q11 extension inventory, or Q14's cluster
  role attributes/memberships, and `--no-owner` strips the function owners
  Q7a captures. Still needed either way: Q0/Q0b (migration state), Q1
  `owner_role` (table and view owners), Q7a (function owners), Q8 (all of it), `07d`, `07e`, Q9 (buckets), Q10
  (realtime), Q11 (extensions), the `storage`/`realtime` rows of Q5 and the
  Q6 storage/realtime RLS-flag query, Q14d, Q14's default-privileges, roles,
  and memberships queries, and all of §5 (dashboard config). Route A alone is
  complete; Route B is a convenience, not a shortcut around redaction.
- Credential handling (addendum item 6, folded in): never put the password in
  argv or shell history — connection URI without password plus password via
  silent prompt into `PGPASSWORD` for that command only, or `.pgpass`. Keep
  the dump file outside any repo folder and delete it securely after sending.
- If the Supabase CLI is already linked on Fred's machine, `supabase db dump --schema public
  -f knowly-schema-public.sql` is equivalent; the access token likewise never gets sent.
  Do not install/link anything new just for this.

---

## 4. Redaction scan — run on every file before sending

Search each exported file (editor find, case-insensitive) for each term below. For every
hit that is a real value, replace **the value only** with `REDACTED`, keep the surrounding
structure, and note `file + object name + what kind of thing` in your message so we know a
gap is a redaction, not an absence. Never redact table/column/policy/function/bucket/role/
provider names — those are the schema.

Search terms:

```text
service_role   sb_secret   sbp_        eyJ          api_key     api-key
secret         password    passwd      bearer       token       vapid
private_key    BEGIN       webhook     postgres://  postgresql://
supabase.co    http://     https://
```

Plus pattern checks:

- **Emails** — any `something@something.tld` in a policy, default, or function body
  (e.g. a hardcoded admin/invitee check) → redact the address.
- **Hardcoded user IDs** — UUID-shaped literals
  (`xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`) inside policies/defaults/bodies → redact.
  (UUIDs as column *types* or in `gen_random_uuid()` are fine.)
- **URLs** — webhook endpoints, push endpoints, any URL with a path token/query string →
  redact to scheme + host kind only, e.g. `https://REDACTED`. Ordinary public URLs in
  comments can stay, but when in doubt redact and note it.
- **Long opaque strings** — anything that looks like a key even if no search term matched.

Expected benign hits (leave them, they are names not values): `auth.uid()`, role names
`anon`/`authenticated`/`service_role` appearing as **grantees**, column names like
`share_token`, the string `knowly.account_deletion`. If unsure whether a hit is benign,
redact and note it — we would rather ask than receive a secret.

---

## 5. Dashboard config (no SQL) — names and settings only

Type these into your message or a `15-dashboard-config.md`. Screenshots are acceptable
**only** if nothing from §0 is visible; typed is safer.

### 5.1 Edge functions (Edge Functions page)

For each deployed function (repo expects `chat-push` and `link-preview`; confirm what is
actually deployed — absence is an answer):

- [ ] Name, version, last deployed date
- [ ] `verify_jwt` on or off
- [ ] Secret **names** present (e.g. `CHAT_PUSH_WEBHOOK_SECRET`: set / not set;
      VAPID trio: set / not set) — names and set/unset only, never values

### 5.2 Database webhooks (Database → Webhooks)

For each webhook:

- [ ] Name, source table, event (INSERT/UPDATE/DELETE), enabled or not
- [ ] Destination kind only (e.g. "edge function `chat-push`") — **not** the URL,
      **not** header values; header **names** only (e.g. the webhook-secret header name)

Do not query any internal hooks table directly — it can contain header values.

### 5.3 Auth (Authentication → Providers / Settings / URL Configuration)

- [ ] Providers enabled, by name (email, Google, Apple, …) — enabled/disabled each.
      This settles whether Google exists server-side despite having no client flow.
- [ ] Email: confirm-email on/off, secure email change on/off, minimum password length
      and any password requirements, leaked-password protection on/off if shown
- [ ] Site URL: domain + path only (project ref is not in this; if it appears, redact)
- [ ] Redirect URL allowlist: each entry as scheme + domain + path
      (e.g. `knowly://auth/callback`, `https://<domain>/auth/callback`) — strip any
      query string/fragment/token if present. Paths matter: native deep links must be
      added here before iOS auth can work (doc 04 §8).
- [ ] JWT expiry (seconds), refresh-token rotation on/off, if shown
- [ ] Captcha: enabled or not, provider name only — not the secret key
- [ ] Custom SMTP: enabled or not — no host credentials, no passwords
- [ ] Rate limits: only if already visible on the settings page; do not go digging

### 5.4 API settings (Project Settings → API / Data API)

- [ ] Exposed schemas list (names), extra search path (names), max rows value
- [ ] Nothing from the keys section — do not open/copy/screenshot it for this

### 5.5 Scheduled jobs, if any

- [ ] If `pg_cron` appears in Q11: job names + schedules from the dashboard
      (Integrations/Cron), command text **redacted** — commands can embed URLs/keys.
      If no `pg_cron`, write "no pg_cron".

---

## 6. How to send it safely

- Zip the CSVs (+ dump if Route B, + `15-dashboard-config.md`) and **attach the file in
  this chat**, or place it in the workspace if Fred is at a machine that can. Phone upload
  of the zip is fine.
- **Do not commit the raw export to the public `knowly-ios` repo, the Knowly repo, a PR,
  or a public gist/pastebin.** A full schema + RLS + function-body dump is a map of the
  security posture: exactly which tables anon can touch, how each guard works, where the
  soft spots are. It stays private.
- On receipt Muse stores the raw export outside any repo (private workspace folder),
  re-runs the §4 scan before reading it into any derived doc, and only a **derived,
  redacted summary** (updated inventory, RLS matrix, reconstructed migration draft) is
  proposed for the repo — for Fred's explicit approval before anything is committed.
- If any file is too large to attach, say which one; split the zip rather than pasting
  bodies into chat or using a public file host.

---

## 7. What Muse will verify on receipt (so Fred can sanity-check the ask)

1. **Secret re-scan first.** §4 terms over every file before any analysis. If a real
   secret slipped through: stop, tell Fred to rotate it, delete our copy, re-export.
2. **Census vs doc 04.** Table count/names vs the ~30 known; RPC count vs 22 called +
   helpers + guard functions; buckets vs 2; realtime tables vs the 8 subscribed.
   Missing and extra objects both reported — no silent assumptions.
3. **Migration state settled.** Q0 + Q0b + Q7b bodies → definitive pack-pass /
   unlimited-sync (incl. re-run) status; drift between repo migrations (3 tables, 4 RPCs)
   and live definitions itemised.
4. **RLS matrix.** Every table: RLS on/off, forced or not, policies per role
   (`anon`/`authenticated`/`PUBLIC`) per verb, permissive-vs-restrictive traps,
   RLS-on-but-no-policy and RLS-off tables flagged.
5. **Function audit.** Every `security definer` function: `search_path` pinned or not,
   `auth.uid()` checks present, execute grants (who can call it, incl. `anon`/`PUBLIC`),
   guard-trigger bodies vs doc 04 §4.2 claims.
6. **Constraints/indexes/triggers.** FK delete actions, `NOT VALID` list, unique/partial
   indexes, disabled triggers — checked against what the client assumes.
7. **Storage + realtime.** Bucket public/private + limits vs doc 04 §5.1; storage policies
   per verb; publication membership vs client subscriptions; replica identity where
   UPDATE/DELETE payloads matter.
8. **Auth/API config vs client.** Providers enabled vs flows that exist (Google question),
   redirect allowlist vs web/Tauri callbacks and the future iOS scheme, exposed schemas
   vs tables the client queries.
9. **Outputs.** Updated supabase inventory (doc 04 successor), a Phase 7 scoping note
   (what social parity actually requires), regenerated-types comparison, and — only with
   Fred's approval — a reconstructed social-schema migration draft for the repo so the
   backend stops living out-of-repo. Nothing is applied to the live project by Muse.

---

## 8. Fred's tick-list (the whole ask on one screen)

- [ ] Q0 + Q0b migration history and probes
- [ ] Q1 tables/views + RLS flags · Q2 columns · Q3 constraints · Q4 indexes
- [ ] Q5 policies (public/storage/realtime) + Q5b RLS gaps
- [ ] Q6 views (if any) + storage/realtime RLS flags · Q7a function inventory ·
      Q7b function bodies + aggregates/helper schemas/extension grants ·
      Q8 triggers + event triggers
- [ ] Q9 buckets · Q10 realtime publication · Q11 extensions · Q12 enums/domains
- [ ] Q13 sequences (no values) · Q14 grants/roles (names only) · Q15 server version
- [ ] §5 dashboard config: edge functions, webhooks, auth, API, cron-if-any
- [ ] §4 redaction scan on every file; note each redaction (file + object + kind)
- [ ] Zip and attach in chat — **not** committed to any public repo/PR/gist
- [ ] Nothing from §0 included anywhere

---

## Addendum (hire review, 18 Dec 2026) — read before running

Blockers found in specialist review; these supersede the sections above where they conflict:

1. **Triggers outside `public` (fixes Q8 blind spot).** Also run a variant selecting triggers whose trigger *function* is in `public` regardless of table schema (captures `auth.users` profile-creation and `storage.objects` triggers; still no auth rows). Include event triggers (`pg_event_trigger`) name/event/function only. *(Folded into Q8 above as runnable SQL — no separate variant to run.)*
2. **Grants via catalog, not information_schema (fixes Q14).** `information_schema` grant views are privilege-filtered and can silently omit `anon`/`authenticated` grants. Use `aclexplode` over `pg_class.relacl`, `pg_proc.proacl`, `pg_namespace.nspacl` instead. *(Folded into Q14 above, with null ACLs expanded via `acldefault` before `aclexplode` — no separate query to run.)*
3. **View security options.** Add `reloptions` (`security_invoker`/`security_barrier`) to Q6; capture RLS enabled/forced for `storage.objects` and `realtime.messages`, not only `public`. *(Folded into Q6 above.)*
4. **Functions.** Filter `prokind in ('f','p','w')` for `pg_get_functiondef` (aggregates error; window functions included); inventory aggregates separately. Include non-`public` helper schemas if any exist (names first), and extension execute grants (e.g. `pg_net` callability). *(Folded into the Q7b section above, files `07c`/`07d`/`07e`.)*
5. **Auth config additions (§5.3):** auth hooks (custom access-token/MFA/send-email — presence only), anonymous sign-ins, MFA, manual identity linking.
6. **Route B credential fix (supersedes §3):** never put the password in argv or shell history. Connection URI without password + password via silent prompt (`read -s` / `Read-Host -AsSecureString` into `PGPASSWORD` for that command only) or `.pgpass`. Dump file: keep outside any repo folder, note location, delete securely after sending.
7. **Redaction additions (§4):** also search `sb_publishable`, `authorization`, `x-api-key`, `apikey`, `ghp_`, `github_pat_`, `sk-`, `AKIA`, `service-role`, push `p256dh`/`endpoint`, pooler hostnames. Object comments can hide secrets — scan them if Route B. Wrap Route A session: `BEGIN; SET TRANSACTION READ ONLY;` … `ROLLBACK;` as paste-error hardening.
8. **Custody/classification:** raw dump and any derived RLS/auth summary are private-only until Fred rules on a publishable-summary classification (doc 06 decision 17). Nothing derived is committed to the public repo without that ruling. Retention: raw copy deleted after reconciliation is verified, unless Fred says keep.
