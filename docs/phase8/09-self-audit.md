# Phase 8 self-audit (formal hires still owed)

Implementer self-audit across perf / accessibility / security /
code-review lenses. This is NOT the formal specialist-hire round,
which remains owed stack-wide before merge (standing rule).
CodeRabbit reviewed PR #10 (up to 1a13156); disposition in
docs/phase8/10, re-review of the fix head owed. Rounds for
PRs #4/#6/#7/#8/#9 remain owed; skipped is not clean.

## Perf lens
- Fixed: eager VStack scaffolds -> LazyVStack; deck list unbounded
  -> paginated; SRS badge rebuilt per render -> memoised; image
  cache cost charged compressed bytes -> decoded bytes + downsampled
  decode + lower ceilings.
- Residual: course/module/notebook/chat lists rely on lazy stacks
  without pagination; store loads are whole-library payload reads
  (typical-library budget assumed); A10 timings unmeasured until
  device validation. Badge refresh keys off decks array changes, so
  a pure due-time rollover updates on next deck change/launch.

## Accessibility lens
- Fixed: palettes actually applied + AA-asserted in all variants;
  font scale relative to OS size; density floor at 44pt; error and
  progress semantics; MonoCount ignored its size parameter.
- Residual: no VoiceOver walk on hardware; some dense study screens
  may still crowd at accessibility sizes; focus-ring application is
  button-level, not a full keyboard-focus audit.

## Security lens
- See doc 07. Residual: staging RLS verification, placeholder
  bundle ID, distribution secrets do not exist yet by design.

## Code-review lens
- AppearancePolicy.current is a deliberate pragmatic bridge so
  existing token call sites resolve applied palettes; root view is
  the only writer. RootView now observes account settings directly,
  which also fixes theme changes not re-rendering the root.
- Session marker uses the recovery area; screenshot mode uses a
  temp root, so CI galleries never see a false crash notice.
- Migration test builds a real v1 store rather than mocking; if the
  compiled model layout changes, the test fails loudly instead of
  silently skipping.
