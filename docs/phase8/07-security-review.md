# Phase 8 security review (implementer self-audit)

Scope: source at Phase 8 head, CI workflow, bundled resources.
Formal security hire still owed (checklist bucket C).

- Secret scan in CI (secret-shaped patterns over source/docs,
  fixtures excluded) — must be green on the PR head to count.
  Publishable/anon Supabase key is a build setting, empty in CI;
  service-role/secret keys are refused at app startup (Phase 7).
  No certificates, provisioning profiles or signing secrets in repo
  or CI; unsigned builds only, standard runners only.
- Session tokens in Keychain, never UserDefaults (Phase 7).
  Device-local settings in UserDefaults contain no credentials and
  never sync or enter backups.
- Imported IDs/file names are untrusted: path-traversal rejection in
  FileStorageService, delete confined to Knowly's own root, staged
  transactional import with pre-import recovery point saved before
  any replacement, recovery retention bounded (newest 5),
  quarantine never auto-deleted. Unparseable input is rejected
  before mutation; a manifest-count mismatch warns in the preview
  and the user may still confirm — counts are recomputed from
  contents, never trusted from the manifest, and the pre-import
  recovery backup remains restorable.
- Network: HTTPS to the configured Supabase project only; no
  analytics/tracking endpoints; privacy manifest declares no
  tracking domains. Deep-link scheme `knowly://` handles auth
  callbacks only.
- Screenshot/seed launch arguments are DEBUG-only with ephemeral
  storage and volatile defaults; release builds ignore forced
  appearance/potato/dark arguments.
- Residual risks, stated plainly: RLS/social authorisation is
  server-side and staging verification is still owed (Phase 7 exit);
  bundle ID is a placeholder pending Apple verification; no APNs
  means no push-token surface yet; App Store review answers
  (age rating, export compliance) are Fred/App Store Connect calls.
