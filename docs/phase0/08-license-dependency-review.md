# 08 — Licence & dependency review (native iOS rewrite)

Phase 0 audit chunk D. Spec §4/§4.1 (stack, Supabase decision), §12.3
(font/asset licensing), §16 (third-party licence risk). Source tree:
`~/workspace/work/pr90/repo` (5.3.0). Method: `package.json` (47 runtime +
22 dev direct deps), licence fields read from locally installed
`node_modules/*/package.json` where present (58 of 69 direct deps) and
from `package-lock.json` licence fields for the rest (lockfile: 793
packages). **`node_modules` in this tree is partial/stale** — 11 direct
deps are not installed (`@astryxdesign/*` ×3, `@fontsource/*` ×3,
`@stylexjs/stylex`, `@tauri-apps/api`, `qrcode`, `tsx`, `@types/qrcode`
counted across both sections) and several installed versions differ from
the lockfile — so lockfile values are cited as the record, matching
`THIRD-PARTY-NOTICES.md`'s own caveat. This document flags issues; it is
**not legal advice**.

## 1. Knowly's own licence — CC BY-NC-SA 4.0 (flag, needs a ruling)

- `LICENSE`: Creative Commons Attribution-NonCommercial-ShareAlike 4.0
  International; copyright © 2026 Frederic Liam De Guzman; "Knowly's
  original materials are licensed under CC BY-NC-SA 4.0. Third-party
  materials are subject to their own licenses." Same licence declared in
  `package.json` (`"license": "CC-BY-NC-SA-4.0"`, `"private": true`) and
  `src-tauri/Cargo.toml`. `README.md:115–117` states derivative works must
  use the same licence and honestly notes CC BY-NC-SA is **not**
  OSI-approved FOSS (the NonCommercial clause).
- Implications to flag for a native rewrite + App Store/TestFlight
  distribution (questions for Fred / a lawyer, not conclusions):
  1. **ShareAlike:** a native rewrite that is an adaptation of the
     CC-licensed material would, under the licence as written for
     licensees, need distribution under CC BY-NC-SA 4.0. Fred is the
     named copyright holder of the original materials, which usually
     means he can also license *his own* material differently — but that
     depends on whether all contributions are his / rights-cleared
     (contributors, generated code, pasted third-party snippets,
     `DESIGN.md` inspiration table). Provenance is not recorded in-tree;
     do not assume sole ownership of every file.
  2. **NonCommercial vs App Store:** a free app with no IAP/ads is the
     intent, but App Store distribution involves Apple's terms, possible
     paid developer-programme fees, and platform restrictions. Whether
     that sits comfortably with "NonCommercial" and with CC's
     "no additional restrictions / no technological measures" clause
     (App Store DRM/terms are the classic tension with copyleft-style
     licences) needs explicit review before submission, not after.
  3. **Attribution/notices in-app:** native app needs a licences screen
     carrying CC attribution + third-party notices (see §6); the web
     `THIRD-PARTY-NOTICES.md` + in-app Privacy Policy pattern is the model.
  4. **Name/logo:** CC licence covers copyright material, not trademark;
     "Knowly" name/logo use in the App Store is a separate question
     (spec §16 decision 1–2: bundle ID/display name still open).
- **This iOS repo's existing licence (unreconciled):** the
  `FrxdWasHere/knowly-ios` repo already declares MIT (`LICENSE`: "MIT
  License, Copyright (c) 2026 Frederic Liam De Guzman"), while the audited
  web tree is CC BY-NC-SA 4.0 (above). Their intended scopes are
  unreconciled. **Pending Fred's ruling:** is MIT intended for the iOS repo
  (code and/or docs), or is it a repo-creation default to be
  replaced/dual-licensed alongside the pending web licence decision? This
  records the question only; it does not answer it, and no `LICENSE` change
  is made here.
- Recommendation: decide the native app's licence *before* Phase 1
  (same CC BY-NC-SA, dual-licence own code, or relicense), and record
  contributor/provenance status. Nothing in the dependency tree (§2)
  forces this decision — third-party deps are permissive — it is purely
  Knowly's own licence vs distribution channel.

## 2. Direct dependencies by group (lockfile version / licence)

All 69 direct deps resolve to permissive licences; **no direct copyleft**
(JSZip dual-licence taken under MIT, per `THIRD-PARTY-NOTICES.md`).
"Native" column: **Eq** = native equivalent needed, **Drop** = web-only,
no native counterpart, **Keep** = same service/concept carries over.

### Runtime UI / framework (19)
| Package | Ver | Licence | Native |
|---|---|---|---|
| react, react-dom | 19.3.0 | MIT | Drop (SwiftUI) |
| @tanstack/react-router / react-start / router-plugin | 1.170.41 / 1.168.60 / 1.168.42 | MIT | Drop (NavigationStack) |
| @tanstack/react-query | 5.102.8 | MIT | Eq: async state/caching layer (own code) |
| @radix-ui/react-{alert-dialog,dialog,label,select,slider,slot,switch} | 1.1.23–2.3.7 | MIT | Drop (native controls/sheets/menus) |
| cmdk | 1.1.1 | MIT | Eq: command palette → native search UI |
| sonner | 2.0.8 | MIT | Eq: toast/banner pattern, own code |
| class-variance-authority | 0.7.1 | Apache-2.0 | Drop |
| clsx, tailwind-merge | 2.1.1, 3.6.0 | MIT | Drop |
| lucide-react | 0.575.0 | ISC | Eq: SF Symbols (spec §12.2); see §5 |

### Styling / Astryx / StyleX (7)
| Package | Ver | Licence | Native |
|---|---|---|---|
| @astryxdesign/core, @astryxdesign/theme-neutral | 0.7.26 | MIT | Drop (web design system; tokens extracted in 07 §8) |
| @stylexjs/stylex | 0.19.2 | MIT | Drop |
| tailwindcss, @tailwindcss/vite | 4.3.3 | MIT | Drop |
| tw-animate-css | 1.4.0 | MIT | Drop (motion tokens in 07 §5) |
| vite-tsconfig-paths | 6.1.1 | MIT | Drop (build) |

### Editor / canvas / content (10)
| Package | Ver | Licence | Native |
|---|---|---|---|
| perfect-freehand | 1.2.3 | MIT | Eq: PencilKit / own stroke rendering (spec §8; stroke-model fidelity is a §16 risk) |
| react-markdown, remark-gfm, remark-parse, unified | 10.1.0, 4.0.1, 11.0.0, 11.0.5 | MIT | Eq: Markdown rendering (AttributedString is limited; likely a Swift Markdown package — new licence to audit) |
| katex, rehype-katex, remark-math | 0.19.1, 7.0.1, 6.0.0 | MIT | Eq: math typesetting — no first-party iOS KaTeX; options (bundled KaTeX in WKWebView, Swift math lib, image rendering) each carry licence/perf tradeoffs; KaTeX code is MIT, but KaTeX fonts are SIL Open Font License 1.1 (e.g. `KaTeX_Main-Regular.ttf` name table, Reserved Font Name `KaTeX_Main`; 60 font files in `node_modules/katex/dist/fonts`) — bundling must include the OFL notice, and modified fonts may not use the reserved name |
| zod | 4.6.7 | MIT | Eq: Codable + validation of import JSON (own code) |
| idb | 8.0.4 | ISC | Eq: Core Data (spec §7) |

### PDF / DOCX / documents (5)
| Package | Ver | Licence | Native |
|---|---|---|---|
| pdfjs-dist | 6.4.299 | Apache-2.0 | Eq: PDFKit (spec §4) |
| jspdf | 4.2.1 | MIT | Eq: PDFKit/UIGraphics PDF generation |
| docx | 9.13.0 | MIT | Eq: DOCX export — no first-party iOS writer; own OOXML generation or a Swift package (audit licence) |
| mammoth | 1.13.0 | BSD-2-Clause | Eq: DOCX import — own OOXML parsing or package |
| jszip | 3.10.2 | MIT OR GPL-3.0-or-later (MIT taken) | Eq: ZIP for backup/export (Compression framework / own) |

### Backend / platform (3)
| Package | Ver | Licence | Native |
|---|---|---|---|
| @supabase/supabase-js | 2.119.0 | MIT | Keep service; Swift SDK decision open (§3) |
| @tauri-apps/api | 2.11.1 | Apache-2.0 OR MIT | Drop (native app replaces Tauri shell; `src-tauri/` Rust deps — tauri 2.11.3, plugins, reqwest, tokio, serde — likewise not carried over) |
| qrcode | 1.5.4 | MIT | Eq: CoreImage QR generation |

### Fonts (3) — see §4
`@fontsource/dm-sans`, `@fontsource/jetbrains-mono`,
`@fontsource/space-grotesk` 5.3.1, **OFL-1.1** (lockfile + notices;
packages not installed locally, so no local licence file was read).

### DevDependencies (22) — none ship in the app; all droppable natively
`@astryxdesign/cli` 0.7.26 MIT; `@tauri-apps/cli` 2.11.4 Apache-2.0 OR
MIT; eslint stack (`@eslint/js`, `eslint`, `eslint-config-prettier`,
`eslint-plugin-{prettier,react-hooks,react-refresh}`,
`typescript-eslint`, `globals`) MIT; `@lovable.dev/vite-tanstack-config`
2.27.1 MIT; `@types/{node,qrcode,react,react-dom}` MIT;
`@vitejs/plugin-react` MIT; `nitro` 3.0.260603-beta MIT; `prettier` MIT;
`tsx` MIT; `typescript` 5.9.3 Apache-2.0; `vite` 8.3.0 MIT; `vitest`
5.0.5 MIT. Native equivalents are Xcode/XCTest/SwiftLint-class tooling —
new tools, own licences, not ports. (Note `@lovable.dev/*` provenance:
build config only; confirm no Lovable-generated *shipped* code carries
separate terms — not determinable from the tree.)

### Transitive census (lockfile, 793 packages)
MIT 654, ISC 33, MPL-2.0 24, BSD-2 24, Apache-2.0 21, Apache-2.0 OR MIT
13, BSD-3 8, OFL-1.1 3, rest singletons (MIT-0, BlueOak-1.0.0, CC-BY-4.0
`caniuse-lite`, Python-2.0 `argparse`, Unlicense, CC0-1.0, 0BSD, …).
The MPL-2.0 block is `lightningcss` (+ platform binaries) under Tailwind
— build-time CSS tooling, not shipped app code; `dompurify`
(MPL-2.0 OR Apache-2.0) arrives transitively via jspdf. None of this
transitive tree carries into a Swift rewrite except as a warning: any
*new* Swift packages (Markdown, math, DOCX, ZIP) need the same census
before adoption, per spec §16 "audit before bundling".

### Notices file drift (fix regardless of native)
`THIRD-PARTY-NOTICES.md` versions lag the lockfile (e.g. radix-dialog
1.3.4 vs 1.1.23 locked, supabase-js 2.120.0 vs 2.119.0, pdfjs 6.5.438 vs
6.4.299, react 19.3.1 vs 19.3.0) and it omits `@tauri-apps/api`,
`remark-parse`, `unified`. Licences stated there match the lockfile where
both exist. Regenerate from the lockfile; the native notices screen
should be generated, not hand-maintained.

## 3. Supabase Swift SDK — open decision (spec §4.1, not resolved here)

Per spec §4.1, deliberately **not** pinned in this audit and not browsed:
current SDK docs list iOS 16 support, but the v3 line requires Xcode 26 +
Swift 6.2 and was prerelease/alpha at spec time; evaluate a stable v2
release first, confirm its Xcode/Swift/iOS matrix against the chosen
build host, then lock an exact version. Constraints that bind the choice:
iOS 16.0 floor (spec §3.1), Windows-first development with Mac/CI still
undecided (spec §13/§16 — compiler availability gates SDK choice),
Supabase optional at runtime (app must launch/study with no config),
Google OAuth via ASWebAuthenticationSession with native callback/bundle
ID (spec §10.5/§16). The JS SDK's MIT licence does **not** transfer
assumptions to the Swift SDK — verify its licence + transitive Swift
packages when the version is chosen, and add to native notices. Also
open (spec §16): sync after local parity vs parallel; bundle ID new vs
shared.

## 4. Fonts

- Bundled: Space Grotesk (500/600/700), DM Sans (400/500/600/700),
  JetBrains Mono (400/500) via Fontsource, OFL-1.1 per lockfile/notices;
  no `public/fonts/` directory and no Google Fonts request (styles.css
  header). OFL generally permits bundling/embedding in apps with the
  licence text included and the font not sold standalone; reserved-name
  and modification clauses need checking against the actual OFL text in
  the packages before shipping (packages absent locally — re-verify from
  a clean install). Ship only the weights used; include OFL notices
  in-app.
- Not bundled (named system stacks in document themes, 07 §2): Georgia,
  Cambria, Palatino Linotype, Arial, Helvetica, Segoe UI, Trebuchet MS,
  Verdana, Courier New, Comic Sans MS, Chalkboard SE, Bradley Hand,
  Calibri (DOCX). Several don't exist on iOS; none may be extracted/
  redistributed. Map to iOS system faces or bundled OFL families.
- Astryx's Figtree is intentionally not imported
  (`src/astryx-themes.ts`) — no Figtree licence question unless revived.
- KaTeX math fonts: SIL Open Font License 1.1 (Reserved Font Name
  `KaTeX_Main`), distinct from the MIT-licensed KaTeX code; if KaTeX is
  embedded natively (e.g. WKWebView), include the OFL notice and do not use
  the reserved name for modified fonts. (Separate from the bundled Knowly
  fonts above.)

## 5. Assets & icons

- Icons: Lucide (`lucide-react`, ISC; 164 files import it). Spec §12.2
  directs SF Symbols natively — SF Symbols are Apple-licensed for use in
  Apple-platform apps (verify current terms at submission; do not export
  them into non-Apple assets). Any Lucide glyphs kept for brand parity
  carry ISC notice obligations.
- Brand assets in-tree: `src/assets/knowly-logo.png`,
  `public/knowly-icon*.png`, favicons, `public/og-image.png`, landing
  screenshots `src/assets/landing/*.webp` (8), Tauri icons
  `src-tauri/icons/`. Presumed Fred's own CC-licensed material — same
  provenance caveat as §1; App Store icon/screenshots need originals at
  store resolutions, not the web PNGs.
- Sample data: `public/sample-{notebooks,profile,social}.json` and
  generated sample content — confirm content provenance/licence before
  bundling in a store build (demo profile rules also apply).
- Services (not bundled code, per notices): Supabase, Vercel hosting,
  Tenor GIF search when used. Native: Tenor needs its own API terms/key
  review if the GIF feature ports; App Store privacy labels must cover
  Supabase/Tenor data flows.

## 6. Distribution tension: no-app-stores rule vs iOS reality

Fred's standing distribution decision (1 Dec 2026, memory): **no app
stores — GitHub Releases only** (F-Droid if ever); Android = signed APK
sideloaded from GitHub; macOS signing optional. A native iOS app cannot
follow that model: installing on a non-jailbroken iPhone outside the App
Store is limited to TestFlight / developer provisioning / enterprise or
EU-alternative routes, all Apple-mediated. Open tensions to rule on:
1. **Apple Developer Program** membership (paid, identity/age eligibility
   for a student developer — verify; account holder may need to be an
   adult/organisation) vs the free-forever/no-store posture.
2. **TestFlight-only** as a soft-launch compromise still requires the
   programme, App Review for external testers, and 90-day build expiry —
   it is not GitHub-Releases-style permanence.
3. **App Review + guidelines:** account-deletion requirement if accounts
   exist, privacy labels/policy URL, Sign in with Apple expectations
   when third-party login (Google) is offered, minimum-functionality and
   metadata rules — all new obligations the web/Tauri builds don't carry.
4. **Licence interaction** (§1): CC BY-NC-SA + store terms/DRM; also
   whether store distribution counts as the "commercial" line Fred wants
   to hold even at price $0 with no IAP.
5. **Update channel:** store/TestFlight updates replace the current
   self-hosted release flow; sideload parity with Android ends.
Recommendation: explicit Fred ruling recorded before Phase 1 — App Store,
TestFlight-only, or no native distribution (build for own device only) —
since it changes bundle ID, entitlements, privacy work, and possibly the
licence decision in §1.

## 7. Summary counts & gaps

- 47 runtime + 22 dev direct deps, all permissive (MIT/ISC/Apache-2.0/
  BSD-2/OFL-1.1; JSZip MIT option). Native: ~10 need equivalents
  (Markdown, math, DOCX in/out, ZIP, QR, toasts, command palette, async
  cache, stroke rendering), 1 service kept (Supabase, SDK unpinned),
  rest dropped with the web stack.
- Biggest licence risks are not dependencies: (a) CC BY-NC-SA vs App
  Store terms/ShareAlike on the rewrite, (b) contribution/asset
  provenance, (c) new Swift packages for Markdown/math/DOCX not yet
  chosen or audited, (d) OFL text verification from a clean install,
  (e) notices-file drift.
- Unknowns marked, not guessed: licences for the 11 not-installed direct
  deps come from `package-lock.json` only; `@lovable.dev` shipped-code
  provenance undeterminable in-tree; Supabase Swift SDK version/licence
  open per spec §4.1 (not browsed, per instructions).
