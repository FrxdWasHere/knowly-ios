# 07 — Visual token extraction (Paper & Ink → native iOS)

Phase 0 audit chunk D. Spec: `~/workspace/user/files/Knowly_Native_iOS_Rewrite_Specification_v1.0.md`
§12 (design), §4 (stack), §16 (risks), with §3 for the iOS 16 floor.
Source tree audited as-is: `~/workspace/work/pr90/repo` (5.3.0, main `6383465`
+ PR #93 fixes, **missing PR #92 mobile UI** — so no mobile-UI token changes
from #92 are reflected here). No native code is proposed as code; §9 is a
mapping proposal only.

## 0. Source hierarchy — read this first (three documents disagree)

| Source | Status | What it actually governs |
|---|---|---|
| `src/styles.css` (3,923 lines) + `src/astryx-paper-ink.css` (724) | **Code truth** | Workspace tokens, light/dark, motion, controls, paper pinning |
| `DESIGN.md` ("The Bound Edition", 15 Dec 2026) | Current workspace contract | Hairline borders, layered soft elevation, sheets-on-paper; palette/fonts kept, everything else redone |
| `docs/brand-guide.md` (1,063 lines) | Current **marketing/homepage** language; its own header says it does **not** apply to the authenticated workspace | Loud Paper & Ink: 3–4px black borders, hard offset shadows, tilts, flat colour blocks, min weight 700 |
| `docs/design-guide.md` | **Superseded for visual language** (banner at its top; spec §12.1 agrees) | Old Ocean/Arc navy/glass/glow. Still cited there as accurate on product structure, IA, print/export, local-first model — not on colour/elevation/radius/motion |

**Critical consequence for the native app:** spec §12.1 says "use
`docs/brand-guide.md` as the current brand reference and inspect the current
authenticated workspace implementation" and warns not to apply marketing
styling indiscriminately to dense study workflows. The workspace a native
study app must match is the **Bound Edition** (`DESIGN.md` + `styles.css`):
warm paper, white sheets, 1px hairlines, layered shadows, one coral accent.
The brand guide's hard shadows / thick borders / tilts survive mainly on the
landing page (`src/routes/index.tsx`) and as legacy remnants (15 hard-offset
`shadow-[Npx_Npx_0…]` utilities remain in 6 files, e.g.
`src/components/ui/button.tsx`, `src/components/srs/grade-buttons.tsx`,
study/review/cram routes). Fred must rule how much homepage loudness (if any)
the native app carries — see §10, decision D1. Default recommendation:
Bound Edition for study surfaces; brand blocks/tilts only for
onboarding/empty-state/celebration moments.

Also stale in the brand guide: §4.1 says fonts load from Google Fonts via
`src/routes/__root.tsx`; code now self-hosts via Fontsource imports at the
top of `src/styles.css` (comment ref #115). §13.1's paste-in token block
(`--color-paper`, `--shadow-pop-*`, …) was never adopted as written; the
shipped names are the semantic ones below. `DESIGN.md` radius prose also
drifts from code (see §5).

## 1. Colour tokens — workspace (exact, from `src/styles.css`)

Values are authored in **oklch**; hex below is the sRGB conversion (matches
the hex anchors `DESIGN.md` and `src/astryx-paper-ink.css` already use:
paper `#FCF9F3`, espresso `#1B1610`, Coral Ink `#C1282E`). Light = `:root`
("Daylight"), dark = `.dark` ("Night paper"), hand-picked, not inverted.
Tailwind aliases are `--color-<name>: var(--<name>)` in the two
`@theme inline` blocks (styles.css:54–140).

| Token | Light oklch | Light hex | Dark oklch | Dark hex | Role |
|---|---|---|---|---|---|
| `--background` | `0.982 0.008 85` | `#FCF9F3` | `0.188 0.007 75` | `#151310` | Warm paper canvas / night paper |
| `--foreground` | `0.205 0.014 70` | `#1B1610` | `0.92 0.009 85` | `#E7E4DE` | Espresso ink / cream text |
| `--ink` / `--block-ink` | `0 0 0` | `#000000` | same | `#000000` | Text on bright blocks, both modes |
| `--surface` / `--card` / `--popover` / `--sidebar` | `1 0 0` | `#FFFFFF` | `0.188 0.007 75` | `#151310` | White sheet; **dark = background exactly** (no-box rule, §7) |
| `--surface-2` / `--secondary` / `--muted` / `--sidebar-accent`(light) | `0.947 0.016 85` | `#F2EDE2` | `0.188 0.007 75` | `#151310` | Warm inset; dark collapses to background |
| `--surface-hover` | `0.885 0.02 85` | `#DFD8CB` | `0.285 0.009 75` | `#2D2A25` | Hover/pressed; the one dark surface step kept |
| `--primary` (Coral Ink) | `0.53 0.188 25` | `#C1282E` | `0.68 0.12 27` | `#D8796F` | The one accent: action, focus, progress |
| `--primary-foreground` | `1 0 0` | `#FFFFFF` | `0.19 0.008 75` | `#161310` | Label on primary (flips dark in dark mode) |
| `--primary-hover` | `0.43 0.16 25` | `#94151D` | `0.74 0.11 28` | `#E88F84` | Hover moves *away* from label colour |
| `--primary-glow` | `0.715 0.175 24` | `#FE6F6B` | `0.72 0.1 32` | `#DC8D7D` | Bright coral, fills only |
| `--muted-foreground` | `0.445 0.018 72` | `#5A5249` | `0.72 0.01 82` | `#A8A49E` | Secondary text, AA on paper/surface |
| `--accent` (deep grape) | `0.56 0.21 300` | `#8A4ADA` | `0.66 0.12 300` | `#9E80D1` | Secondary voice, sparingly |
| `--accent-foreground` | `1 0 0` | `#FFFFFF` | `0.19 0.008 75` | `#161310` | |
| `--destructive` | `0.527 0.188 24.9` | `#C0272D` | `0.66 0.15 24.9` | `#DF6862` | Dark lifted to clear 4.5:1 as text |
| `--destructive-hover` | `0.42 0.158 24.9` | `#90121B` | `0.72 0.13 26` | `#EB8279` | |
| `--success` | `0.5 0.115 163.2` | `#007750` | `0.7 0.12 163.2` | `#49B689` | |
| `--warning` | `0.55 0.12 75` | `#9A6500` | `0.8 0.1 75` | `#E4B572` | |
| `--success/-warning/-destructive-foreground` | `1 0 0` | `#FFFFFF` | `0.08 0.005 75` | `#020201` | Dark companions near-black (light-on-lightened-fill failed AA) |
| `--border` / `--sidebar-border`(light) | `0.885 0.014 85` | `#DDD9CF` | `0.37 0.01 75` | `#433F3A` | 1px hairline; dark sidebar border = background `#151310` |
| `--input` | `0.62 0.02 80` | `#8D8579` | `0.56 0.012 78` | `#78746D` | Field boundary, a step stronger (≥3:1 UI) |
| `--ring` | `var(--primary)` | — | `var(--primary)` | — | Focus outline 2px, offset 2px |
| `--sidebar-accent` (dark) | — | — | `0.285 0.009 75` | `#2D2A25` | Nav hover/active state only |
| `--shadow-ink` | `0.205 0.014 70` | `#1B1610` | `0.52 0.008 75` | `#6C6864` | Legacy hard-offset colour only |

Chart/deck categoricals (same hues both modes, dark lightened):
`--chart-1..5` = primary, accent, sky, mint, pink; `--deck-1..6` adds
warning. Light: `#C1282E #8A4ADA #60A5FA #35D399 #EC4899` (+deck-6
`#9A6500`; deck-4 uses success `#007750`, not mint). Dark: `#D8796F
#9E80D1 #6795CE #49B689 #C25486` (+deck-6 `#E4B572`). Exact oklch in
styles.css:186–205 / 324–343.

**Brand blocks** — fixed in both modes (no `.dark` values), always paired
with black `--ink`, used in the workspace as ≤10% washes or small tiles,
never loud fills behind text (`DESIGN.md` principle 4):

| Token | oklch | Hex | Brand-guide name/hex |
|---|---|---|---|
| `--block-coral` | `0.712 0.181 22.8` | `#FF6B6B` | Coral `#FF6B6B` |
| `--block-lemon` | `0.922 0.143 97.8` | `#FFE66D` | Lemon `#FFE66D` |
| `--block-grape` | `0.627 0.233 303.9` | `#A855F7` | Grape `#A855F7` |
| `--block-mint` | `0.773 0.153 163.2` | `#35D399` | Mint `#34D399` (1-step drift) |
| `--block-sky` | `0.714 0.143 254.6` | `#60A5FA` | Sky `#60A5FA` |
| `--block-pink` | `0.656 0.212 354.3` | `#EC4899` | Bubblegum `#EC4899` |

Brand-guide-only colours (homepage; not workspace tokens): Paper `#FFFBF5`
(note: **not** the workspace `#FCF9F3`), Coral Deep `#D93636`, text-safe
inks Coral `#C0272D`, Grape `#7E22CE`, Bubblegum `#C2185B`, Sky `#1D4ED8`,
Mint `#047857`, Lemon `#B8860B` (not for text). Pairing rule: ink on
colour always; white only on grape/bubblegum/black at display size; white
on coral (2.78:1) banned — the shipped homepage CTA still violates this
(brand guide §12.1 contrast debt). Gradients (marketing only): mark
`135deg #FF6B6B→#A855F7`, spectrum band/wash coral→grape→lemon, gradient
type grape→pink with 2px black stroke ≥40px.

**Accessibility variants** (styles.css:357–375, toggled by
`src/lib/theme-dom.ts`): `.contrast-high` sets `--border`/`--input`/
`--sidebar-border` to `--foreground` and muted text to 88% foreground;
`.colorblind` remaps success `oklch(0.76 0.1 210)` (`#59C2D2`) and
destructive `oklch(0.5 0.19 270)` (`#3C52CD`), dark+colorblind destructive
`oklch(0.72 0.19 270)` (`#7C9CFF`). KaTeX error red pinned `#ff8080` in dark.

**Dead/legacy palette code:** `src/lib/themes.ts` defines 29 colour presets
(ocean, dracula, nord, …) + `themeCssVars()` incl. hard shadows
`4px 4px 0`/`5px 5px 0`, but `applyThemeToRoot` now *clears* all
`THEME_VAR_NAMES` inline vars ("Palette tokens are owned by styles.css
now"); presets survive only as print cover palettes
(`src/components/print/module-print-studio.tsx`, `module-paper.tsx`).
Settings fields `colorTheme`/`customTheme`/`accent` (`src/lib/defaults.ts:93–95`)
are therefore inert for app chrome — native should not reimplement preset
app themes unless Fred re-commissions them (decision D2).

**Paper/print pinning** (`.paper-skin`, styles.css:2334+): documents render
light regardless of app mode — bg/surface `#FFFFFF`, ink `#1F2937`, muted
`#EEF1F5`/`#5B6472`, border/input `#9CA3AF`, success `#127A4A`, warning
`#A05E0A`, destructive `#B3261E`, charts `#C1282E #6D28D9 #2563EB #0F766E
#DB2777`, `color-scheme: light`; `--primary` = per-document `--exam-accent`
(default `#3B5BDB`). Neon/sunset document themes are the deliberate
exception (dark wash, light ink `#F1F5F9`). `.cheat-sheet`/`.light-sheet`
share the pinning approach. Exam themes proper live in
`src/lib/document-themes.ts` + styles.css:1502+ — a separate token family
the native print/preview work must port, not improvise.

## 2. Typography

Three families, self-hosted via Fontsource (`@fontsource/*` 5.3.1,
styles.css:24–33), stacks in `:root`:

- Display: `"Space Grotesk", ui-sans-serif, system-ui, sans-serif`
  (`--font-display-family`); weights imported 500/600/700. No 900 exists —
  `font-black` renders as 700 (brand guide §4.1).
- Body/UI: `"DM Sans", …` (`--font-sans-family`); 400/500/600/700 imported
  (brand guide says 400/500/700; code also loads 600, the workspace
  emphasis weight).
- Mono: `"JetBrains Mono", ui-monospace, SFMono-Regular, monospace`;
  400/500.

Workspace hierarchy (`DESIGN.md` + styles.css base): headings display,
tracking −0.02em, line-height 1.12; page title 36–48px bold, section
20–24px, card title 18px semibold, body 15px/1.7 muted (max ~65ch), dense
UI 14px, meta 13px; eyebrow = mono 12px, weight 500, tracking 0.01em,
sentence case (styles.css `eyebrow` utility — note `DESIGN.md` still says
11px uppercase 0.16em; code wins); KPI value display 28px/700 tabular.
Homepage scale is louder (hero clamp 40→88px/0.95, H2 36→60, min weight
700, no italics) — marketing only.

Other font stacks in code (document/print themes, **not bundled** — system
fonts named in `src/lib/document-themes.ts:77–89` and styles.css exam
themes): Georgia/Cambria/Palatino serif, Arial/Helvetica/Segoe UI sans,
Trebuchet MS/Verdana round, Courier New mono, Comic Sans MS/Chalkboard SE
hand; DOCX export maps to Calibri. Print pins body to DM Sans
(`DEFAULT_DOCUMENT_FONT`) so themes vary colour/ornament, not typeface.
Native implication: these are *names*, several absent on iOS (Segoe UI,
Trebuchet, Comic Sans, Calibri) — map to iOS system serif/sans/mono/rounded
equivalents per document theme, or pin to bundled DM Sans as print does.

User scaling: `settings.fontScale` 0.85–1.30 step 0.05 default 1
(`src/lib/theme-dom.ts` `FONT_SCALE_*`), applied as root `font-size`
multiplier so all rem text scales; print has its own scale. See §9 for
the Dynamic Type decision this forces.

## 3. Shape: radius, borders, elevation

- `--radius: 1rem` default = user Corner-radius setting
  (`settings.radius`, applied inline by theme-dom). Scale
  (styles.css:63–69): sm `radius−6px` (10), md `−4` (12), lg `radius` (16,
  fields), xl `+6` (22), 2xl `+2` (18), 3xl `+6` (22), 4xl `+10` (26).
  ⚠️ Non-monotonic (xl > 2xl) and `DESIGN.md`/styles.css:1290 comments
  claim 2xl = +10 / cards 26px — code gives panel/card radius
  `calc(var(--radius) + 2px)` = 18px. Native must pick code values or get
  Fred's ruling (decision D3); do not copy the prose.
- Buttons/badges/chips/switches/segmented = full pills; dialogs/sheets
  28px (`DESIGN.md`); icon-tile `radius−2px`; empty-state dashed 1.5px.
- Borders: workspace **1px hairline** `--border`; fields `--input`;
  contrast-high restores full-strength ink. Brand/homepage: 4px structural
  / 3px detail / 2px small controls, always black, never 1px/grey.
- Elevation (layered, warm `rgba(27,22,16,…)`): `--elevation-1`
  `0 1px 2px .05, 0 10px 28px −14px .16` (sheet), `-2` lift
  `0 2px 5px .06, 0 20px 40px −18px .22`, `-3` float
  `0 4px 10px .07, 0 32px 56px −24px .28`, `-overlay`
  `0 10px 22px .10, 0 40px 80px −28px .36`. Aliases: `shadow-sheet/lift/
  float/overlay`; legacy `--shadow-panel`=elevation-1,
  `--shadow-forge`=elevation-3. Dark: elevation-1/2 = `none` (no-box),
  float/overlay keep deep black falloff. Potato Mode flattens all.
- Hard shadows (brand): solid black offset, zero blur, ladder
  4/5/6/8/10px, hover lift N px + shadow +N (12/16 hover states), always
  down-right. Tilts: 0 body, ±1° buttons/cards, ±2° stats/badges, ±7°
  stickers, 12–30° decoration only.
- Texture: workspace dot grid `radial-gradient(foreground 5%, 1px)` at
  32px pitch on body; homepage dot grid 9% ink/28px (13%/26px strong).
  No glass/blur/gradients in app chrome; dialog overlay flat 40% black.

## 4. Spacing, density, controls

No spacing token scale in CSS — Tailwind's 4px scale is used directly;
rhythm is conventional (`DESIGN.md`: 8pt rhythm, 24px card interiors,
32–40px section gaps, content cap 1440px, reader cap 1720px).
Density setting `compact|cozy|spacious` (default cozy,
`src/lib/types.ts:695`) drives shell padding only
(`src/components/app-shell.tsx:507–513`): compact `16/20/24px`,
cozy `20/28/40px`, spacious `24/36/56px` (base/sm/lg). It is **not** a
global token — components don't read it. Native: map to page gutter +
list-row padding steps, not a pervasive density system, unless parity
demands more.
Control ladder (styles.css:246–257): heights sm 38 / default **44** / lg
52px, icon 44, padding-x 16/22/32, font 13/15/16. Small screens (<640px)
raise to 40/46/54. Button-size setting `data-btn=sm|lg` shifts the whole
ladder (40/44/48… / 52/58…). 44px minimum targets throughout (brand guide
§12.4, `hit-44` utilities). Sidebar 272px (320 course, 84 collapsed) —
desktop-only anatomy; native uses TabView per spec §12.2.

## 5. Motion

Tokens (styles.css:237–244), all divided by `--speed`
(`settings.animationSpeed`, default 1): fast 120ms (press/hover), standard
200ms (menus/toggles/colour), exit 240ms, emphasized 320ms (dialog/sheet),
entrance 450ms. Easings: `--ease-out-paper cubic-bezier(.22,1,.36,1)`
(entrance), `--ease-standard cubic-bezier(.2,0,0,1)`, `--ease-pop
cubic-bezier(.34,1.4,.64,1)` (small overshoot only). Transform/opacity
only; exits faster than entrances; stagger 60–80ms; hover lift 2px (sheet)
or brand lift rule; press scale 0.98. No loops except live states
(spinner/typing/recording) + marquee; no parallax. Reduced motion: in-app
setting (`.reduce-motion`), OS `prefers-reduced-motion`, and Potato Mode
all collapse durations centrally (0.001ms, 1 iteration). Potato Mode also
kills texture/shadows/decoration, keeps focus halo, radius/density.
Homepage ambient float/dot-drift 26–38s is marketing-only.

## 6. Theme behaviour (settings → tokens)

`src/lib/theme-dom.ts` + `src/lib/defaults.ts:99–116`: `theme`
light|dark|system (default **light** for new installs), device-local
override wins over account value (`knowly.theme-mode.v1`, survives
sign-out; account value never overwritten by device choice), shared views
default light with own toggle. Potato Mode device-local
(`knowly.potato-mode.v1`), never synced. Also: fontScale, radius,
buttonSize, animationSpeed, highContrast, colorblindPalette,
reducedMotion, focusIndicators (3px outline + 5px 30% halo), wallpaper
(opacity 0.35, blur 4 — desktop shell feature; native scope decision).
Pre-paint bootstrap prevents flash — native equivalent is simply correct
initial `preferredColorScheme`/asset-catalog appearance, no flash problem.

## 7. Dark-mode box & paper rules (in code, not just docs)

1. **No sticking-out boxes:** dark `--surface/-2/card/popover/secondary/
   muted/sidebar` all equal `--background` `#151310` exactly; `.dark
   .panel/.panel-quiet/.panel-outline/.bento-cell` also lose border +
   shadow, `.chip` loses border (styles.css:1238–1255). Separation =
   spacing + hairlines. Kept deliberately: table/grid hairlines, input
   borders, empty-state dashed edge, skeleton bars, overlay shadows,
   hover step `--surface-hover`, sidebar-accent state fill.
2. **Papers stay paper:** `.paper-skin`/`.cheat-sheet`/`.light-sheet` pin
   light tokens (§1) in both modes; only chrome follows the mode. Print
   forces white, strips shadows/filters.
Native translation: in dark mode, card fills must be `background` itself
(not `secondarySystemBackground`-style grey), borders transparent except
structural hairlines/inputs; document previews forced `.light` colour
scheme with paper tokens. This is the single easiest rule to break by
using stock SwiftUI grouped-list styling — flag for every surface review.

## 8. Astryx presence

Packages: `@astryxdesign/core` + `@astryxdesign/theme-neutral` 0.7.26
(runtime), `@astryxdesign/cli` 0.7.26 (dev), peer `@stylexjs/stylex`
0.19.2 (`package.json`). AGENTS.md carries the Astryx workflow block
(179 components claimed). Actual usage: 36 imports across 29 files in
`src/` — SegmentedControl (5), Banner (3), Button/Card/ProgressBar/Slider/
TabList (2 each), and one each of AlertDialog, Avatar, Badge,
ClickableCard, CodeBlock, Collapsible, EmptyState, IconButton, List,
Selector, Skeleton, StatusDot, Stepper, Switch, TextArea, Token; plus
theme wiring in `src/astryx-themes.ts` (neutral theme; Figtree font
deliberately not imported) and CSS layers in styles.css:6–14.
`src/astryx-paper-ink.css` redeclares the full Astryx token set as hex
(light + `.dark`) because upstream `@scope`/`light-dark()` break on
Chromium 109; values are Paper & Ink conversions, dark follows the no-box
rule, motion aliases `--motion-*`. Some `src/components/ui/*` primitives
(badge, card, empty-state, progress, skeleton, slider, switch) wrap Astryx;
the rest are Radix/shadcn-style. **Native relevance: none as a dependency**
— Astryx is a web/React system; its value here is (a) a second hex-exact
record of the tokens, (b) component-behaviour reference for the surfaces
that use it. Do not port Astryx tokens that have no Paper & Ink source
(e.g. its data-viz ramps in the shim are upstream defaults).

## 9. Native SwiftUI token mapping proposal (no code)

**Colours:** one asset-catalog colour set per semantic token in §1 with
light/dark appearances (sRGB hex above; keep oklch in a comment/source
file for future re-derivation). Expose as a `KnowlyColor` namespace
(background, foreground, surface, surface2, surfaceHover, primary,
primaryForeground, primaryHover, accent, mutedForeground, border, input,
ring, success/warning/destructive + foregrounds, blockCoral…blockPink,
ink, chart1–5/deck1–6, paper* set). Rules: never hard-code hex in views;
opacity tints via `color.opacity()` mirroring web `bg-primary/10`;
contrast-high and colourblind variants as environment-driven token swaps
(§1 values), honouring iOS Increase Contrast / Differentiate Without
Color where they overlap. Dark surface = background (no-box) must be
encoded in the token values themselves, as on web, so views can't drift.

**Type:** bundle the three OFL families (licence: see 08 §4) and define
text styles mapped to Dynamic Type text styles (display→largeTitle/title,
card title→headline, body→body, dense→subheadline, meta→footnote,
eyebrow→caption mono) using `Font.custom(_:size:relativeTo:)` so system
scaling applies; tabular figures via `.monospacedDigit()` where web uses
`tabular-nums`. **Decision needed:** web `fontScale` (0.85–1.30) vs iOS
Dynamic Type — recommend Dynamic Type as primary (spec §3.3/§12.2 require
respecting it), keep in-app scale only if backup/settings parity demands
it, and never multiply both blindly. Fallback if a family can't ship:
SF Pro Rounded-ish display is *not* Space Grotesk — prefer bundling;
system fallback only for document-theme stacks (§2).

**Shape/elevation:** radius tokens from §3 code values (sm 10, md 12,
field 16, card 18, sheet/dialog 28, pill full), optionally driven by the
user radius setting as a multiplier/offset — decide if the setting
survives natively (D3). Elevation as two-layer shadows per §3 (SwiftUI
needs stacked `.shadow` modifiers; dark elevation-1/2 = none). Hairline
= 1px at @1x → use `1 / displayScale` or fixed 1pt and accept the
difference consciously. Brand hard-shadow/tilt tokens (offset ladder,
±1/2/7°) defined but restricted to brand moments per D1.

**Spacing/controls:** 4pt base scale; page gutter by density
(16/20/24 compact… on phone only the base step matters: 16/20/24);
card padding 24 (16 compact), section gap 32; control heights 38/44/52
with 44 default and Dynamic Type growth via `minHeight`, never fixed
height clipping text.

**Motion:** duration tokens 0.12/0.20/0.24/0.32/0.45 ÷ animationSpeed;
easings approximated with `Animation.timingCurve` using the same control
points; pop overshoot sparingly. Gate everything on
`accessibilityReduceMotion` + in-app reduced-motion + Potato Mode
(device-local, spec §7.4 territory): still = no animation, no texture,
no shadow. Haptics sparing, never sole feedback (spec §12.2). SF Symbols
replace Lucide (spec §12.2); keep logo/brand assets (§11 of brand guide:
gradient tile mark, `src/assets/knowly-logo.png`, `public/knowly-icon*.png`).

**iOS 16 constraints (spec §3):** floor iOS 16.0, iPhone 8 Plus
(5.5", Home button, Touch ID, 3GB). Available: NavigationStack, TabView,
Sheets with detents, Swift Charts (verify each API), `preferredColorScheme`,
Dynamic Type, Reduce Motion/Transparency, Increase Contrast environments.
Avoid/guard iOS 17+: SwiftData (spec §4.2), `@Observable`,
ContentUnavailableView, symbol effects, scroll-transition APIs,
`scrollContentBackground` is iOS 16 OK but verify per-API. No Face ID /
Dynamic Island assumptions; primary actions reachable above the Home
button safe area; hover states don't exist — web hover-lift becomes
press/selected states. Performance: dot-grid texture as a tiled image or
single Canvas, not per-dot views; shadows are GPU-expensive on A10 —
prefer hairline+fill separation, Potato Mode drops them entirely.

## 10. Decisions / gaps for Fred

- **D1.** Native visual register: Bound Edition workspace (recommended)
  vs brand-guide loudness; where blocks/tilts/hard shadows may appear.
- **D2.** Colour-preset themes (`themes.ts`, 29 presets): dead for chrome,
  alive for print covers. Port presets only for documents, or revive?
- **D3.** Radius: code scale (card 18, non-monotonic xl/2xl) vs
  `DESIGN.md` prose (card 26); does the user corner-radius setting ship?
- **D4.** Font scale setting vs Dynamic Type only (§9); wallpaper feature
  in/out; density setting scope on phone.
- **D5.** Homepage contrast debt (white-on-coral) must not be copied into
  native onboarding; ink-on-coral or Coral Ink fill instead.
- **Gap:** PR #92 mobile UI absent from this tree — re-audit tokens after
  it lands; mobile nav/sheet treatments in `DESIGN.md` may already be
  stale relative to #92.
- **Gap:** no spacing/type token file exists to port mechanically; values
  above are extracted from CSS utilities + prose, so Phase 1 should
  freeze them into a token source of truth and screenshot-compare.
