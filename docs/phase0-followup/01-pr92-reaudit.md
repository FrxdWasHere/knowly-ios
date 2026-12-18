# 01 — PR #92 re-audit: current main vs Phase 0 baseline (mobile UI, shell, responsive, tokens, tests)

Phase 0 follow-up, task 1. Spec: `~/workspace/user/files/Knowly_Native_iOS_Rewrite_Specification_v1.0.md`
(§3 device, §12 design, §14 testing, §15 Phase 0/1). Phase 0 docs re-checked:
`../phase0/README.md`, `05-feature-route-service-map.md`, `06-golden-test-catalog.md`,
`07-visual-token-extraction.md`. **No native code; navigation is not frozen here** —
§6 presents evidence and options for Fred's ruling.

## 0. Method and provenance

- Baseline tree: `~/workspace/work/pr90/repo` = main `6383465` + pre-final-#93
  sync fixes, tree `4232b19` — **not** `7486c0e`-equivalent (`7486c0e`, the final
  #93 head, was not the audited tree; see addendum). Current main audited: `e12f1dc` (merge of PR #92, head `7711b60`;
  PR #93 merged first as `034f533`, head `7486c0e`; both merged 17 Dec 2026 ~21:07 Asia/Manila).
- Source obtained only via the GitHub API connector (`custom.github`, `bin/github_api.py`
  `call` import): `GET /repos/FrxdWasHere/knowly/compare/6383465...e12f1dc`,
  `/pulls/92`, `/pulls/92/files`, `/pulls/92/commits`, same for 93, and the contents API
  at `ref=e12f1dc…` for every #92-changed file. No clone/fetch. Line citations below are
  at `e12f1dc` unless marked baseline.
- Static audit only: no suite was run against `e12f1dc` in this task, no browser/device
  check. Test-status claims are either quoted from the PR bodies or derived by exact
  string matching against head file contents (labelled as such).

### Headline verdict

PR #92 is a **shell-and-CSS overhaul, not a feature or IA change**: 8 files, +414/−115,
no route added/removed, no `src/lib/navigation.ts` change, no dependency change. The
mobile primary destinations are exactly the pre-existing daily loop; what changed is
where they live (fixed bottom thumb dock instead of a top horizontal pill scroller),
how much clearance/safe-area/touch-floor machinery surrounds them, and three
theme/motion behaviours (applied-theme `theme-color`, explicit-vs-Potato reduced
motion, Potato spinner exception). Core Paper & Ink colour/radius/motion tokens are
byte-identical to baseline. Two pre-existing static test suites were **not** updated
and now pin removed strings (§5.2) — the merge carries that debt because CI unit tests
were skipped behind pre-existing lint failures and the final head never got a
CodeRabbit re-review (skipped, not clean; §5.3).

## 1. What changed vs baseline — #92 separated from #93

Compare `6383465...e12f1dc`: 12 commits ahead, 0 behind, **15 files**. The two PRs are
perfectly disjoint — no file is touched by both — so attribution is exact:

| PR | Head → merge | Files | +/− | Subject |
|---|---|---:|---:|---|
| #93 | `7486c0e` → `034f533` | 7 | +1201/−220 | Chunked cloud-sync CodeRabbit fixes: `src/lib/cloud-app-state.ts` (+test), `cloud-account-switch.ts` (+guard test), `src/store/cloud-sync.tsx`, `cloud-sync-erase.test.ts`, `supabase/migrations/20261217110000_unlimited_sync_chunks.sql` |
| #92 | `7711b60` → `e12f1dc` | 8 | +414/−115 | Mobile UI: `src/components/app-shell.tsx`, `src/styles.css`, `src/lib/theme-dom.ts`, `src/routes/__root.tsx`, `src/routes/index.tsx`, `src/routes/login.tsx`, `src/lib/mobile-layout.test.ts`, `src/lib/theme-dom.test.ts` |

For shell/mobile/tokens, **the entire delta between the Phase 0 audit and current
main is #92's 8 files** — that separation stands, as nothing in #93 touches
presentation. Conversely, nothing in #92 touches AppState, backup-v2, Supabase,
SRS, or any route's feature logic: Phase 0 docs 01–04 and the route inventory in 05
stand as written **except sync-adjacent material**, which is unproven until the
`4232b19 → 7486c0e` baseline delta is itemised (the audited tree was pre-final-#93;
see addendum). Only 05's mobile-presentation caveat, 06's shell/mobile test counts,
07's control-ladder/density/theme sections, and the README known-gap need the
corrections in §7.

#92 commit chain (all 17 Dec 2026): `a3dbb2f` bottom thumb nav/safe areas/44px/dvh →
`0c583c4` prose-table scroll scope, toasts above nav → `1b3700c` hire blockers
(clearance token, badge overlay, safe areas, 767px floor) → `03420c9` CodeRabbit +
specialist round → `eb5d60c` theme fixture, touch floor, spinner motion → `7711b60`
explicit Reduced motion honoured in Potato Mode. Three CodeRabbit rounds were
dispositioned in the PR body; the fourth head (`7711b60`) was merged on Fred's
instruction before its re-review (hourly allowance spent) and before his phone
eyeball. That eyeball is still the outstanding acceptance test for everything in §2–3.

## 2. App shell and mobile navigation

### 2.1 Before → after

| Aspect | Baseline (`6383465`+`4232b19`) | Current main `e12f1dc` |
|---|---|---|
| Mobile primary nav (<768px) | In-flow bar under the sticky header: horizontal `overflow-x-auto` pill scroller; "More" could sit off-screen at 360–430px and the bar scrolled away | Fixed bottom thumb dock, always visible: `print-hide fixed inset-x-0 bottom-0 z-40 … md:hidden` with left/right safe-area padding (`src/components/app-shell.tsx:1006`); inner bar `mx-3 mb-[max(0.75rem,env(safe-area-inset-bottom))] … rounded-2xl border bg-surface p-1.5 shadow-float` (:1009) |
| Item shape | Inline pill, icon+label in a row, `min-h-11`, 13px, `shrink-0 whitespace-nowrap` | Equal-width column, icon over label, `min-h-14 flex-1 flex-col … text-[11px]` (:582–583); active = coral fill (`data-[status=active]:bg-primary`), unchanged semantics |
| Destinations | `MOBILE_PRIMARY_ROUTES = ["/dashboard","/review","/decks","/chat"]` (`src/lib/navigation.ts:127`, baseline; file untouched by #92) + More | **Identical set and order.** Labels are the sidebar labels: Dashboard, Daily Review, Deck Library, Chat, More — rendered with `truncate` (:590) |
| More | Controlled popover anchored below the top bar (`top-[calc(100%+0.5rem)]`, right-aligned, `w-[min(22rem,…)]`) | Same controlled disclosure, re-anchored as a bottom sheet-like panel above the dock: fixed, safe-area left/right, `bottom-[calc(var(--mobile-nav-clearance)+0.75rem)]`, height capped by `100dvh − clearance − safe-top − 1.5rem`, `overscroll-contain` (:1043). Contents unchanged: every visible nav group + Text size stepper with keep-open exemption (:1046–1080) |
| Course mode on mobile | `CourseMobileBar` **replaced** the mobile nav (ternary) — no primary nav inside a course | Course bar and bottom dock **coexist**: `{activeCourse && <CourseMobileBar …/>}` then the dock unconditionally (:1003–1006). Course contents bar itself unchanged except its toggle gained `relative` (:1451) |
| Badges | Review due-count and Friends pending-request chips inline after the label | Absolute overlay at the item's top-right (`absolute right-2 top-1`, :593/:598); review badge now solid coral/`primary-foreground` instead of 15% wash. More rows gained `relative` so badges anchor to the row, not the panel (:585). Cap `99+` unchanged |
| Content clearance | None needed (nav in flow) | New token `--mobile-nav-clearance` (§4.2) applied to: footer bottom padding `calc(clearance + 2rem)`, `md:pb-8` reset (:1097); full-bleed main bottom padding `calc(clearance + 0.75rem)`, `md:pb-0` (:1089–1093); More panel offset/height; `scroll-padding-bottom` (§3). Normal (non-full-bleed) `main` relies on the footer carrying the clearance |
| Header | Sticky floating bar, `top-3 mt-3` | Same bar, top offset/margin now `max(0.75rem, env(safe-area-inset-top))` (:864). No left/right safe-area inset on the header or main padding (dock, More, landing, login have them — §3.2) |
| Streak/XP chips | Shown from 480px | Shown only from **720px** (`min-[720px]:inline-flex`, :914/:918) — i.e. hidden on all phones, appearing just before the sidebar breakpoint. (CodeRabbit's auto-summary in the PR body says the opposite; the code is authoritative.) |
| Shell height | `min-h-screen` | `min-h-dvh` (:622); same change on landing (`src/routes/index.tsx:260`) and login (`src/routes/login.tsx:559,:563`) |
| Phone page padding | Density base: compact 16 / cozy 20 / spacious 24px | compact 16 / **cozy 16** / spacious **20px** (:509–513); `sm:`/`lg:` steps unchanged. Compact and cozy are now indistinguishable by padding on phones |
| PageHeader | `mb-10 gap-5 pb-8` at all widths | Phone-tight `mb-6 gap-4 pb-6`, restoring at `sm:` (:1512). Title scale unchanged (36→48px) |

Unchanged shell anatomy worth restating for Phase 1: docked flush-left sidebar ≥768px
(240px `md`, 272px `lg`, 84px collapsed, 288/320px course mode; `app-shell.tsx:655–656`),
sticky header with command-palette trigger (≥44px), account/sync actions, skip link,
wallpaper layer, popup-window shell-less mode, shared-view limited nav (first item of
first two groups; :556–567), and More's dismissal contract (outside pointer-down,
Escape returns focus to trigger, navigation closes; :519–548). More is a disclosure,
not `role="dialog"`: no focus trap, no focus move into the panel, trigger carries
`aria-expanded`/`aria-controls`/`aria-label` (:1018–1020). The More button shows no
active state when the current route lives inside More, and no aggregated badge
(Friends pending count is only visible after opening More; Review's is on the dock).

Label-width arithmetic (static, not device-measured): five equal items inside
`mx-3` + `p-1.5` + four `gap-1` leave ≈62px per item at 360px viewport and ≈72px at
414px (iPhone 8 Plus CSS width). At 11px semibold, "Daily Review" and "Deck Library"
are at/over that width and the label span truncates — so on the primary device the
dock likely reads Dashboard / Daily Rev… / Deck Libr… / Chat / More unless Fred's
eyeball says otherwise. This is evidence for §6, not a defect claim.

### 2.2 Landing and login (signed-out surfaces)

- Landing header: safe-area top/left/right insets; every header target raised
  40→44px (`min-h-11`, home link and theme toggle also `min-w-11`; nav summary
  `size-10`→`size-11`); screenshot zoom toggle 36→44px (`src/routes/index.tsx:263–352,:1578`).
  No other landing change — marketing layout, marquee, contrast debt (07 §1/D5) stand.
- Login: `min-h-dvh` + full safe-area padding on the grid container
  (`src/routes/login.tsx:563`). Form logic untouched.

## 3. Responsive behaviour

### 3.1 Breakpoint map after #92

The phone band is now consistently **≤767px** in the new CSS, aligning with the
shell's `md:` switch (sidebar/dock swap at 768px). It is not fully unified:

| Boundary | Governs | Source |
|---|---|---|
| ≤639px | AdaptiveSheet bottom-sheet vs centred dialog (`ADAPTIVE_SHEET_QUERY`, unchanged by #92) | `src/components/ui/adaptive-sheet.tsx:55` |
| ≥640px (`sm:`) | Padding/type steps throughout routes; shell density `sm:` step; PageHeader restore | Tailwind default |
| ≤767px | **New/changed in #92:** control-height floor (§4.1), prose-table/media/pre containment, toast reposition, 16px field floor, `scroll-padding-bottom` | `src/styles.css:445,:1350,:1394,:3999,:4025` |
| ≥768px (`md:`) | Sidebar replaces dock; footer/full-bleed clearance resets | `app-shell.tsx:655,:1006,:1093,:1097` |
| ≥720px | Streak/XP header chips (new in #92) | `app-shell.tsx:914` |
| `hover: none` | Hover-lift transforms neutralised (new) | `styles.css:4031–4038` |

Consequence: in the 640–767px band (large phones landscape, small tablets portrait)
the app shows the bottom dock and floored controls with `sm:` spacing, but dialogs
stay centred rather than bottom sheets. Whether that band matters natively is a
§6 question (iPhone-only target makes it mostly moot; iPad is out of spec scope).

### 3.2 Safe areas and viewport

- `src/routes/__root.tsx:138–142`: viewport is now
  `width=device-width, initial-scale=1, viewport-fit=cover, interactive-widget=resizes-content`
  (was plain `width=device-width, initial-scale=1`). `viewport-fit=cover` is what
  makes every `env(safe-area-inset-*)` below non-zero on notched devices;
  `interactive-widget=resizes-content` asks supporting browsers to shrink layout
  (not just visual) viewport for the on-screen keyboard.
- Insets applied: shell header top; dock bottom/left/right; More panel
  left/right/bottom/height; landing header top/left/right; login all four sides.
- Insets **not** applied: shell header left/right, main content padding left/right,
  sidebar (desktop-only, but ≥768px landscape phones/tablets with a notch would put
  the rail under it), toasts use `5.75rem + safe-bottom` rather than the clearance
  token (§3.3). On the iPhone 8 Plus (Home button, no notch) all insets are 0 and
  the `max(0.75rem, …)` floors govern — the safe-area work is for other devices,
  consistent with Fred's "all devices equally" steer.
- `min-h-dvh` replaces `min-h-screen` in shell/landing/login, so mobile browser
  chrome show/hide no longer leaves the shell taller than the visible viewport.

### 3.3 Scroll, toast, table, and touch behaviour (styles.css tail, :3998–4050)

- Toasts ≤767px: Sonner container moved from top-right to
  `bottom: calc(5.75rem + env(safe-area-inset-bottom))` with `top: auto !important`
  (clearing top is load-bearing — both offsets would stretch the fixed container
  over the screen and block taps). Note the constant is independent of
  `--mobile-nav-clearance` (`4.375rem + max(0.75rem, safe-bottom)`): the gap above
  the dock is 0.625rem when safe-bottom is 0 and 1.375rem when it dominates.
- Field floor ≤767px: `input, textarea, select { font-size: max(16px, 1rem) }`,
  deliberately unlayered so it beats Input/Textarea utilities — prevents iOS Safari
  focus zoom regardless of fontScale/density.
- Anchored/focused content: `html { scroll-padding-top: 5.5rem }` globally;
  ≤767px `scroll-padding-bottom: calc(var(--mobile-nav-clearance) + 1rem)`.
- Wide content ≤767px, screen only: prose/markdown tables become block-level
  horizontal scrollers inside their card; `img/video/iframe` capped at 100%;
  `pre` scrolls. App/print tables keep table layout, and `@media print` restores
  prose tables explicitly. This is the first containment rule for lesson/module
  Markdown tables on phones.
- Touch/overscroll: `touch-action: manipulation` on button/a/input/select/textarea/
  label (no double-tap-zoom delay); `-webkit-tap-highlight-color: transparent`;
  `text-size-adjust: 100%`; `overscroll-behavior-y: none` on body and html;
  momentum scrolling on the new overflow regions. Reduced-motion blocks also gained
  `animation-delay/transition-delay: 0ms !important` (:4040–4044) so staggered
  entrances cannot leave content invisible under reduced motion.

Full-bleed routes: only `/chat` (`src/lib/full-bleed.ts`, unchanged). #92 gives its
`main` bottom clearance padding on phones, so the chat composer sits above the dock
at the cost of that much message-list height; `chat.tsx` itself was not changed and
no chat-specific mobile behaviour (composer/keyboard) was audited in #92.

## 4. Design tokens

### 4.1 What did not change

Every core token line extracted in Phase 0 doc 07 — colour (light/dark oklch),
brand blocks, chart/deck categoricals, `--radius`, fonts, motion durations/easings,
elevation, paper-skin pinning, contrast-high/colourblind variants — is **identical**
between baseline and `e12f1dc` (verified by diffing the token declarations).
`src/astryx-paper-ink.css` and `DESIGN.md` were not touched. Doc 07 §1–3, §5, §7–9
therefore stand verbatim, including decisions D1–D5. Two doc drifts are new:
`DESIGN.md`'s "Mobile nav: floating segmented bar under the header…" (line 130) now
describes the retired layout, and the control-ladder comment "the preference still
wins" (`styles.css:1349`) is false for phone heights after §4.2.

### 4.2 Control ladder — new phone floor (supersedes 07 §4)

Baseline phone rule was `@media (max-width: 639px)` with bare rem heights
(sm 40 / default 46 / lg 54 / icon 46px at fontScale 1), and the button-size
preference could undercut it (compact default 40px; large sm 42px). Now
(`styles.css:1350–1406`):

| Token | ≤767px, any `data-btn` | Notes |
|---|---|---|
| `--control-h-sm` | `max(44px, 2.75rem)` | 44px at fontScale ≤1; grows above |
| `--control-h` | `max(44px, 2.875rem)` | 46px at scale 1 |
| `--control-h-lg` | `max(44px, 3.375rem)`; compact `max(44px, 3rem)`; large keeps `3.625rem` | 54 / 48 / 58px at scale 1 |
| `--control-icon` | `max(44px, 2.875rem)` | 46px at scale 1 |
| `--control-px(-lg)` | 1.25 / 1.75rem (preference padding still applies via `data-btn`) | Font-size tokens still follow preference |

The `max(44px, …)` px floor is the point: rem heights shrink with the scaled root
font size, so at fontScale 0.85 a bare 2.875rem target is ~39px; the floor holds
44px while larger scales still grow the target. The override block sits **after**
the `data-btn` blocks so source order makes the floor win.

Side effect to rule on: for `data-btn="lg"` the override resets `--control-h` and
`--control-icon` to the *default* values (46px) instead of flooring the large
values (52px) — so the Large button-size preference makes default/icon controls
**smaller** on phones than it does on desktop, and only `--control-h-lg` (58px)
stays large. Compact keeps its tighter padding/font but not its heights. Whether
"preference yields to floor" should mean `max(44px, preference)` rather than
"reset to default ladder" is an open question (§8); the PR body frames it only as
fixing the 42px undercut.

Desktop (>767px) ladder is unchanged, including compact heights below 44px
(34/40/48/40) — a mouse-context decision Phase 0 already recorded. Dock items
(56px min-height, equal flex width) and More rows (44px) sit above the floor;
landing header targets are now exactly 44px (§2.2).

New token: `--mobile-nav-clearance: calc(4.375rem + max(0.75rem, env(safe-area-inset-bottom)))`
(`styles.css:4019`) — dock item height (3.5rem) + bar padding (0.75rem) + bottom
offset. It is a layout token, not a visual-identity token; natively it corresponds
to tab-bar height + safe area, which the system already accounts for (§6).

### 4.3 Theme-color follows the applied theme

One `<meta name="theme-color">`, initial `#FCF9F3` (`__root.tsx:148`), rewritten to
the **applied** mode — dark `#151310`, light `#FCF9F3` — by both the pre-paint
bootstrap (`theme-dom.ts:546`) and `applyThemeToRoot` (`theme-dom.ts:458–461`).
Deliberately not a `prefers-color-scheme` split: an in-app dark UI under a light OS
no longer gets a light browser-chrome strip, and vice versa. The two hexes are the
`--background` sRGB anchors from doc 07 §1 (paper / night paper), hard-coded in
three places (`__root.tsx`, bootstrap string, `applyThemeToRoot`) — a token-drift
risk if `--background` ever moves. Shared views, device-local override, and
system mode all flow through the same applied-mode value.

### 4.4 Reduced motion: explicit vs Potato, and the spinner exception

`resolveTheme` now reports `explicitReducedMotion` (the user's Reduced motion
setting alone, `=== true` coerced) separately from the combined `reducedMotion`
(setting OR Potato Mode) (`theme-dom.ts:372–382,:418–422`). `applyThemeToRoot`
paints it as root class `reduce-motion-explicit` (:471); the bootstrap paints it
from cache, treating a pre-field cache as explicit (conservative: still spinner
until first apply rewrites the cache) and painting before the no-cache exit (:546).

CSS consequence (`styles.css:549–567`): Potato Mode's blanket animation kill now
exempts loading spinners — `.potato-mode:not(.reduce-motion-explicit) .animate-spin`
spins at 1s linear — scoped to `@media (prefers-reduced-motion: no-preference)`.
Net rule: Potato-only users keep a spinning loader (frozen reads as hung); OS
reduced-motion **or** explicit in-app Reduced motion stops it. This closes the
accepted exception noted mid-PR and is the first place the three motion states
(OS / explicit setting / Potato-forced) are distinguished rather than conflated.
Doc 07 §5/§6 should be read with this three-state model.

## 5. Tests

### 5.1 What #92 added

| Suite | Baseline | `e12f1dc` | Change |
|---|---:|---:|---|
| `src/lib/mobile-layout.test.ts` | 14 decl, 156L | **17 decl, 204L** | +1 describe / +3 tests (:157–204): dock is fixed bottom (token assertions incl. safe-area padding, footer clearance, badge-row `relative`, old scroller string absent); `viewport-fit=cover` present; phone touch floor (`max(44px,…)` strings, spinner-exception scoping, `touch-action`, scroll-padding, toast `top: auto`, 16px floor after `@layer base`) |
| `src/lib/theme-dom.test.ts` | 65 decl, 881L | **70 decl, 972L** | Fake DOM gains `querySelector` + theme-color meta mock (:167–210) — without it `applyThemeToRoot`/bootstrap tests threw/aborted silently; dark/light/bootstrap theme-color writes asserted; +5 explicit-reduced-motion cases (resolve, apply, bootstrap potato-only / explicit / old-cache) (:708–787) |

Both suites remain what doc 06 classified them as: mobile-layout is static-source
(string containment, no rendering); theme-dom is behaviour over a fake DOM. The new
assertions pin the *mechanisms* (class strings, cascade order via index comparison)
rather than rendered geometry — appropriate guards for web, and for native they
convert to acceptance criteria (§6), not fixtures. PR-body overlay runs report
mobile-layout 17/17 and theme-dom 70/70 (87/87) on the final head's sources;
this task did not re-run them.

Catalogue delta for doc 06: total declarations 2,949 → **2,957** (+8), test files
still 231 (no new files). `mobile-layout` 14→17, `theme-dom` 65→70 in their tables.

### 5.2 Stale suites #92 did not update (new finding)

Exact-string check of unchanged suites against head contents finds **4 assertions in
2 suites that now fail**, because they pin the retired layout:

- `src/components/app-shell-mobile-nav.test.ts` (11 decl, unchanged): expects
  `top-[calc(100%+0.5rem)]` (:60, More panel below top bar) and
  `print-hide relative md:hidden` wrapper (:64, :83) — both strings absent from
  head `app-shell.tsx`. Its other assertions (daily-loop pills, controlled popover,
  dismissal, text-size keep-open, course bar present) still hold; its header comment
  ("panel anchored below the nav bar") is likewise stale. Note its
  "keeps the min-h-11 touch target on mobile pills" (:26) still passes, but only
  because More rows carry `min-h-11` — dock items are now `min-h-14`, so the guard
  no longer pins what it names.
- `src/routes/index.test.ts` (:25–27): "is a 40px target in the slim landing header"
  expects `min-h-10` within 900 chars of the Potato toggle; head has `min-h-11`
  there and no `min-h-10` in the window.

No other unchanged suite pins a removed string (checked: shell a11y/docked/full-bleed
guards, dark-mode static/sweep, navigation, production-readiness, adaptive-sheet
639px query — all still consistent with head). The fix is small (update 4 assertions
+ 2 comments to the dock/44px reality), but until it lands, a full unit run on main
is red in these suites for reasons unrelated to any new change — worth separating
from the pre-existing lint redness so the next PR's signal is readable.

### 5.3 Review and CI status (as merged)

- CodeRabbit: rounds on `1b3700c`, `03420c9`, `eb5d60c` fully dispositioned in the
  PR body (all findings verified and fixed). **Final head `7711b60` was not
  re-reviewed** — auto-check skipped for hourly allowance, not a clean round.
  Same status as #93's `7486c0e`. Per standing rule, late findings on either would
  still get follow-up fixes.
- CI `verify`: fails at Lint with the same pre-existing failures as main `6383465`
  (identical files/counts per PR body; #92's own files lint/prettier-clean);
  typecheck passed; unit tests and build skipped behind lint — which is how §5.2
  merged unnoticed. Specialist hires (frontend, accessibility, UI designer, code
  review) reviewed rounds; their blockers were fixed in-PR.
- Fred's phone eyeball: still outstanding, and is the only real-device evidence
  that would confirm dock label truncation, More panel height, toast position,
  chat composer clearance, and course-mode double-bar height.

## 6. Implications for native iOS — evidence and options (navigation not frozen)

Spec §12.2 already says: tab navigation around the most-used study destinations,
native bars/sheets/menus, no hover-only or tiny controls. #92 is the first
phone-first evidence of what "most-used" means in the shipped product, but it is
web evidence under web constraints (one shell for all routes, sidebar IA to mirror).
Options, with the evidence for each:

**Option A — Mirror the dock: 4 tabs + More.**
Dashboard / Daily Review / Deck Library / Chat, everything else behind a More list
grouped as the sidebar groups are, text-size control inside More.
Evidence for: it is the shipped daily loop, chosen by usage before #92
(`navigation.ts` comment) and now thumb-reachable; badges (due count, friend
requests) already have a home; Fred commissioned and merged this shape.
Evidence against / costs: labels truncate at phone widths (§2.1) — native tab bars
truncate too, so short labels (Home / Review / Library / Chat?) would be a naming
decision, not a copy; Chat as a top-level tab while Courses/Modules/Notebooks sit
in More reflects the web sidebar's grouping, not necessarily a study-first native
IA; More-as-list duplicates the full IA one level down (acceptable on iOS — it is
the system More pattern — but grouping/ordering then needs its own ruling).

**Option B — Study-first tabs, social demoted.**
E.g. Dashboard / Review / Library (decks+modules+courses hub) / Notes, with Chat and
the rest in More or a profile/social entry.
Evidence for: spec phases put core learning (3) and courses (4) before social (7);
Library is already a hub concept on web (`/library`, doc 05) even though the dock
points at `/decks` specifically. Evidence against: diverges from the shipped
daily loop Fred just approved on web; friend-request/chat badges lose their dock
home; no usage data in-repo beyond the navigation.ts comment supports either set.

**Option C — Dock destinations, native presentation.**
Keep A's destination set, but present More as a native sheet/list with search
(command-palette analogue), course mode as a contextual outline sheet/toolbar
rather than a second persistent bar, and badges via tab-bar badge values.
Evidence: #92's course-mode change (dock + contents bar coexisting) shows the
product wants primary nav reachable inside a course; natively that argues for
keeping the tab bar visible in course reading and putting Contents in the nav bar
or a sheet, instead of stacking two bars and spending ~120px of a 5.5" screen.

Whichever option: these #92 behaviours translate as requirements, not layout copies —

- **Touch floor independent of text scale:** 44pt minimum target height even at the
  smallest Dynamic Type / font-scale setting; growth above the floor allowed.
  Decide whether the web button-size preference (compact/large) survives natively
  at all, and if so whether Large may shrink on phone (web currently does, §4.2 —
  likely an accident to not port).
- **Safe area is system-owned:** native tab bar / nav bar handle insets; the
  clearance token, scroll-padding, and toast-offset machinery have no native
  counterpart. What does carry over: content must never hide behind the tab bar
  (footer/full-bleed clearance), and transient banners/toasts must not cover the
  tab bar or block taps (web toast rule).
- **Theme follows applied appearance:** status-bar/background colour = paper
  `#FCF9F3` / night paper `#151310` by in-app theme, not OS appearance — the
  theme-color rule (§4.3) as a native appearance rule. Keep the hexes sourced
  from the token set, not hard-coded copies.
- **Three-state motion:** OS Reduce Motion, explicit in-app Reduced motion, and
  Potato Mode are distinct; Potato alone still animates loading indicators,
  either explicit signal stops them (§4.4). Native: `accessibilityReduceMotion`
  + in-app setting + Potato flag, same precedence.
- **16px field floor** has no native analogue (no focus zoom); the underlying
  requirement is readable field text at smallest text size.
- **Wide Markdown tables scroll within their card** (§3.3) is a content-rendering
  requirement for lessons/modules on a 414pt screen, independent of navigation.
- **Header chips:** streak/XP disappearing below 720px says phone chrome is
  space-starved; natively that argues for streak/XP living on Dashboard, not in a
  persistent bar.
- **Density on phone** is now effectively two steps (16/20px gutter); doc 07 §4's
  three-step phone mapping should not be ported as-is.

## 7. Corrections to Phase 0 docs

- **README:** known-gap "PR #92 … must be re-audited before Phase 1" is discharged
  by this document for shell/mobile/tokens/tests. Remaining Phase 0 blockers
  (Supabase dump, Mac route, fixtures, notebook ruling) are untouched by #92.
- **05 §4.6 / route table:** route inventory unchanged; mobile presentation now
  bottom-dock (not top pill scroller), course mode keeps primary nav, `/chat`
  full-bleed gains dock clearance. `__root.tsx` row gains viewport-fit/theme-color
  behaviour; `index.tsx`/`login.tsx` rows gain safe-area/44px notes (§2.2).
- **06:** totals 2,949 → 2,957 declarations; `mobile-layout.test.ts` 14→17,
  `theme-dom.test.ts` 65→70; add §5.2 stale-suite finding (app-shell-mobile-nav,
  routes/index) to the static-source category notes; re-catalogue note (§5.4 of
  doc 06) is now done for #92.
- **07 §4:** control ladder phone rule replaced by §4.2 above (≤767px, px floor,
  preference yields, large-preference side effect); density phone steps 16/16/20.
  **07 §5/§6:** three-state reduced-motion model + spinner exception (§4.4);
  theme-color applied-theme rule (§4.3). **07 §10 gap** "re-audit tokens after
  #92": done — core tokens unchanged; `DESIGN.md` mobile-nav prose is stale.
  Decisions D1–D5 unchanged and still Fred's.

## 8. Open questions / verification still owed

1. Fred's phone eyeball of the merged dock (labels, More height, toasts, chat
   composer, course double-bar) — the acceptance test #92 merged without.
2. Fix the 4 stale assertions (§5.2) in a follow-up, or explicitly accept a red
   unit run on main until lint is fixed and CI reaches tests again?
3. Button-size Large on phone: reset-to-default (current) or `max(44px, large)`?
4. Dock label truncation: shorten labels on web, accept truncation, or is this
   evidence for the native naming decision only?
5. Native navigation option A/B/C (§6) and More presentation — Fred's ruling
   before Phase 1 shell work; this audit intentionally does not freeze it.
6. `DESIGN.md` mobile-nav paragraph update to the dock (web doc debt, not native).

## Appendix — #92 file inventory at `e12f1dc`

| File | +/− | Lines (baseline → head) | Role in this audit |
|---|---:|---:|---|
| `src/components/app-shell.tsx` | +94/−90 | 1528 → 1532 | Dock, More re-anchor, course coexistence, clearance, header chips/insets, density, PageHeader |
| `src/styles.css` | +132/−5 | 3923 → 4050 | Touch floor, clearance token, safe-area-adjacent rules, tables/toasts/fields, spinner exception |
| `src/lib/theme-dom.ts` | +24/−2 | 524 → 546 | theme-color writes, explicit reduced motion |
| `src/routes/__root.tsx` | +9/−2 | 290 → 297 | viewport-fit=cover, interactive-widget, theme-color meta |
| `src/routes/index.tsx` | +9/−9 | 1949 → 1949 | Landing header insets + 44px targets, dvh |
| `src/routes/login.tsx` | +2/−2 | 1019 → 1019 | Login dvh + safe-area padding |
| `src/lib/mobile-layout.test.ts` | +48/−0 | 156 → 204 | +3 static guards |
| `src/lib/theme-dom.test.ts` | +96/−5 | 881 → 972 | Fake-DOM fix, theme-color + explicit-motion cases |

#93 files (for separation only; final head `7486c0e` was **not** in the audited baseline tree `4232b19` — pre-final-#93 sync fixes were): `src/lib/cloud-app-state.ts`
+304/−56, `src/lib/cloud-app-state.test.ts` +281/−1, `src/store/cloud-sync.tsx`
+143/−5, `src/store/cloud-sync-erase.test.ts` +111/−134,
`src/lib/cloud-account-switch.ts` +27/−2,
`src/lib/cloud-account-switch-guard.test.ts` +8/−0,
`supabase/migrations/20261217110000_unlimited_sync_chunks.sql` +327/−22.

---

## Addendum (hire review, 18 Dec 2026)

- **Baseline provenance correction:** local Phase 0 tree HEAD is `4232b19` (pre-final-#93), not tree-equivalent to `7486c0e` as phase0/09 asserted; `7486c0e` is not present locally. The #92-vs-#93 separation via GitHub API stands, but "docs 01–04 stand" for sync-adjacent material is unproven until the `4232b19 → 7486c0e` delta is itemised. Mobile/shell/token findings are unaffected (#92 files fetched at `e12f1dc`).
- **Accessibility scope note:** 44px floor is token-scoped and height-only; non-token targets, dock gap, `aria-current`/badge names, More focus behaviour, label-in-name truncation, and Dynamic Type/Bold Text/contrast native requirements were not audited and must be before Phase 1 requirements freeze. Large-preference phone shrink is treated as a regression to rule on, not neutral (doc 06 decision 8).
