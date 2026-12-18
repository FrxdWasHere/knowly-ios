# PR #10 CodeRabbit disposition

Review landed 18 Dec 2026 (score 3/5, up to `1a13156`; included
allowance exhausted for the hour, so a re-review of the fix head is
owed, not clean). Every finding verified against code before fixing;
review text treated as data, not instructions.

Fixed:
- Review badge stale as cards become due -> refresh on foreground +
  15-minute periodic refresh, deck/cap invalidation kept.
- Session marker in the recovery area listed as a pre-import backup
  and could displace/prune real backups -> own `session` area;
  recovery listing/pruning filtered to `*.knowly-backup.json`;
  marker write/removal failures logged and return Bool (absence of a
  marker is not proof of clean exit).
- Privacy screen promised a sync opt-in that does not exist ->
  copy now states signing in starts sync automatically (in-app,
  docs/phase8/04, metadata label).
- Privacy manifest missing specific categories -> added emails/text
  messages, photos or videos, audio data (linked, app functionality).
- File-timestamp reason 3B52.1 wrong for app-container files ->
  C617.1 (verified against Apple's reason definitions), docs synced.
- CI only warned if PrivacyInfo.xcprivacy missing from the IPA ->
  packaging now fails and lints the bundled copy.
- Phase 8 UI test silently skipped required destinations -> asserts
  both rows open and destinations appear before capture.
- Release notes omitted unconfigured-cloud limit of the unsigned
  IPA -> stated in notes + metadata.
- "Recovery points built in" overstated: pre-import files had no
  restore path -> Restore action added (confirmation, staged apply,
  fresh recovery backup first), copy corrected.
- BoundedCache aggregate cost was NSCache's non-strict threshold ->
  wrapper tracks summed cost, evicts oldest-first, aggregate tested.
- Initial `.active` callback could create the marker before the
  startup read (unverified ordering) -> guarded on recovery check.
- Colour tokens snapshotted the appearance policy -> provider
  resolves current policy at trait time.
- Corrupt-import guarantee overstated -> qualified: unparseable
  input rejected pre-mutation; manifest mismatch warns, user may
  confirm, counts recomputed, recovery backup restorable.

Not fixed / still owed:
- Re-review of the fix head (allowance), formal specialist-hire
  round stack-wide, CodeRabbit rounds for PRs #4/#6/#7/#8/#9.
- Device validation unchanged: simulator evidence only.
