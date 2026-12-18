# 05 — Feature / Route / Service Map (Phase 0, chunk C)

Source: `~/workspace/work/pr90/repo` (Knowly 5.3.0, main 6383465 + PR #93 fixes; PR #92 mobile UI absent — mobile-layout evidence below is therefore pre-#92). Spec: `Knowly_Native_iOS_Rewrite_Specification_v1.0.md` §11 (parity), §14 (testing, see doc 06), §15 (phases 1–8). Static audit only; nothing fetched, cloned, or run.

## 1. Route inventory (84 route files)

`src/routes` holds 95 files: 84 route `.tsx` (incl. `__root.tsx`, 4 Outlet layouts, 2 redirects, 3 import redirects), 2 non-route helpers (one `.tsx`, one `.ts`) (`_authenticated/library-study-logic.ts`, `_authenticated/library-study-ui.tsx`), 8 test files (doc 06), 1 `README.md` (TanStack file-routing conventions). Public: 10 route files. `_authenticated/`: 74 route files. URL shown is the user-facing path (`_authenticated` prefix stripped).

| Route file | URL | Feature (§11) | Key lib services / components | Native phase (§15) | Parity notes / web-only risks |
|---|---|---|---|---|---|
| `src/routes/__root.tsx` | `(root layout)` | Shell (all) | store/auth, store/cloud-sync, lib/theme-dom, lib/service-worker-update, lib/desktop-zoom, components/app-install, ios-install-sheet, app-status-banners | 1 | Web-only: SW update, PWA install, desktop zoom, SSR head/meta. Native: app entry + banners only. |
| `src/routes/_authenticated/achievements.tsx` | `/achievements` | 11.4 Achievements, XP/levels | lib/gamification, components/achievement-icon | 6 (XP engine 3) | 99L; logic in gamification. |
| `src/routes/_authenticated/activity.tsx` | `/activity` | 11.6 Activity feed | lib/social/activity, social-client, components/social/activity-feed | 7 |  |
| `src/routes/_authenticated/arena.$deckId.tsx` | `/arena/$deckId` | Arena (not named in 11; cf. 11.6 live multiplayer) | components/arena/deck-arena | 3 or 7 — undecided | 34L wrapper. Spec gap: arena absent from §11/§15; needs Fred ruling on scope/phase. |
| `src/routes/_authenticated/bookmarks.tsx` | `/bookmarks` | 11.1/11.4 Bookmarks + per-question notes | lib/answers, interactive, components/questions/question-rationales | 3 |  |
| `src/routes/_authenticated/cards.tsx` | `/cards` | 11.1 Suspended cards / card browser | lib/srs, answers, interactive, schema, components/srs/pause-card-button, popout-button | 3 | Search/filter all cards; popout is web-only. |
| `src/routes/_authenticated/chat.tsx` | `/chat` | 11.6 Chat+attachments, receipts/typing/presence, study rooms (merged hub) | lib/social/chat*, rooms, study-rooms, components/social/chat-*, study-room-pane, study-rooms-hub | 7 | 2,182L — second-largest route. Rooms live here since 5.2.3. |
| `src/routes/_authenticated/cheat-sheets.$cheatSheetId.tsx` | `/cheat-sheets/$cheatSheetId` | 11.2 Cheat sheet detail/edit; 11.5 print | lib/cheat-sheets, share-content, components/print/cheat-sheet-studio | 4/6 |  |
| `src/routes/_authenticated/cheat-sheets.forge.tsx` | `/cheat-sheets/forge` | 11.5 Cheat-sheet prompt generation | lib/cheat-sheet-prompt, cheat-sheet-prefill, import-panel, download-or-share | 6 | 508L. |
| `src/routes/_authenticated/cheat-sheets.index.tsx` | `/cheat-sheets/index` | 11.2 Cheat sheets list | lib/cheat-sheets, math, print-options, share-content, components/cheat-sheet/cheat-sheet-sheet | 4 (print 6, share 7) |  |
| `src/routes/_authenticated/courses.$courseId.edit.tsx` | `/courses/$courseId/edit` | 11.2 Course editor | components/blocks/content-block-editor, binder/label-picker, lib/content-blocks, schema, defaults | 4 | 860L. |
| `src/routes/_authenticated/courses.$courseId.index.tsx` | `/courses/$courseId/index` | 11.2 Course detail, assessments/progress entry, cheat-sheet prefill | lib/courses, cheat-sheet-prefill, share-content, components/right-rail, share/* | 4 (share 7) | 875L. Right-rail = web layout; native sheet/tab. |
| `src/routes/_authenticated/courses.$courseId.lessons.$lessonId.tsx` | `/courses/$courseId/lessons/$lessonId` | 11.2 Lessons, Markdown/LaTeX, blocks, checkpoints, highlights | components/blocks/content-block-view, module-markdown-lazy, questions/interactive-question, reading/*, lib/content-blocks, reading-highlights, math/latex | 4 | 1,231L reader. Lazy markdown chunk is web bundling. |
| `src/routes/_authenticated/courses.$courseId.print.tsx` | `/courses/$courseId/print` | 11.5 Course print layouts | components/print/course-print-studio | 6 | 37L wrapper. |
| `src/routes/_authenticated/courses.$courseId.quiz.tsx` | `/courses/$courseId/quiz` | 11.2 Course assessments | lib/courses, answers, interactive, question-display, gamification, srs, components/questions/interactive-question | 4 | Checkpoint/assessment SRS interplay. |
| `src/routes/_authenticated/courses.$courseId.tsx` | `/courses/$courseId` | 11.2 Course layout | (Outlet only, 9L) | 4 |  |
| `src/routes/_authenticated/courses.forge.tsx` | `/courses/forge` | 11.5 Course prompt generation (Prompt Forge) | lib/course-prompt, smart-mode/smart-prompt-builder, length-detail, components/source-file-upload, prompt-studio-nav | 6 | 852L. Source-file upload = document-extraction. |
| `src/routes/_authenticated/courses.import.tsx` | `/courses/import` | 11.5 Course import | components/import-redirect | 2/6 | 21L redirect into unified import. |
| `src/routes/_authenticated/courses.index.tsx` | `/courses/index` | 11.2 Courses list | lib/courses, import-panel, library-sort, ./library-study-* | 4 |  |
| `src/routes/_authenticated/cram.tsx` | `/cram` | 11.1 Cram Mode | lib/srs, answers, interactive, gamification, deck-tool-navigation, keyboard-ownership | 3 |  |
| `src/routes/_authenticated/dashboard.tsx` | `/dashboard` | 11.1 Dashboard; 11.4 XP/streaks/analytics entry | lib/dashboard-content/launcher/layout, answers, gamification, srs, components/dashboard/*, social/dashboard-social, srs widgets | 6 (widgets pull 3/7 data) | 1,403L, biggest aggregation surface; phase 6 per spec but shell needs a placeholder in 1. |
| `src/routes/_authenticated/deck-tools.tsx` | `/deck-tools` | 11.1 Deck tools (merge/split, learning paths) — beyond 11.1 wording | lib/merge-decks, split-decks, learning-paths, defaults | 3 | Merge/split not named in spec 11; add to parity scope. |
| `src/routes/_authenticated/decks.$deckId.flashcards.tsx` | `/decks/$deckId/flashcards` | 11.5 Flashcard print layouts | components/print/deck-flashcards-studio | 6 | 37L wrapper; logic in print components + lib/flashcard-sheet-layout, flashcard-vector-pdf. |
| `src/routes/_authenticated/decks.$deckId.tsx` | `/decks/$deckId` | 11.1 Deck detail/edit, bookmarks/notes, suspended | lib/answers, interactive, srs, share-content, components/questions/question-rationales, srs/pause-card-button, share/* | 3 (share 7) | 841L deck editor/detail. |
| `src/routes/_authenticated/decks.index.tsx` | `/decks/index` | 11.1 Deck library, tags/labels | lib/srs, learning-paths, import-panel, library-sort, components/binder/label-picker, srs-status-badge | 3 | Import entry embedded (import-panel). |
| `src/routes/_authenticated/duels.$duelId.play.tsx` | `/duels/$duelId/play` | 11.6 Async duels (play) | lib/social/duels, duel-scoring, duel-snapshot, components/quiz/quiz-engine | 7 | Snapshot format is a contract. |
| `src/routes/_authenticated/duels.$duelId.tsx` | `/duels/$duelId` | 11.6 Async duels (detail) | lib/social/duels, duel-scoring, components/social/duel-views | 7 |  |
| `src/routes/_authenticated/duels.tsx` | `/duels` | 11.6 Async duels (list) | lib/social/duels, duel-scoring, rivalry-seasons, social-helpers | 7 | Rivalry seasons beyond §11 wording. |
| `src/routes/_authenticated/exam.tsx` | `/exam` | 11.1/11.2 Exam sitting | components/quiz/quiz-engine, lib/exam-bulk (via engine) | 3/4 | 34L wrapper. |
| `src/routes/_authenticated/focus.tsx` | `/focus` | 11.4 Focus Timer | store/knowly, components/popout-button | 6 | Popout/PiP web-only; native = Live Activity/notification candidate. |
| `src/routes/_authenticated/forge.tsx` | `/forge` | 11.5 Prompt Forge (deck) / deck editor-forge | lib/schema, answers, interactive, types | 6 (schema 2) | 853L. |
| `src/routes/_authenticated/format.tsx` | `/format` | 11.5 Format/convert JSON (strict validation aid) | lib/schema, download-or-share | 6 | 427L; not named in 11.5 explicitly. |
| `src/routes/_authenticated/friends.tsx` | `/friends` | 11.6 Friends and profiles, invite codes | lib/social, social/invite-codes, friends-ui, components/social/* (invite-code-qr) | 7 | 970L. QR invite: native camera/QR generation. |
| `src/routes/_authenticated/generate.tsx` | `/generate` | 11.5 Deck prompt generation | lib/prompt, smart-prompt-builder, smart-mode, length-detail, answers, components/source-file-upload, prompt-studio-nav | 6 | 847L; overlaps forge.tsx — canonical-flow check needed. |
| `src/routes/_authenticated/goals.tsx` | `/goals` | 11.4 Goals | lib/answers, srs, store/knowly | 6 | No lib/goals module; inline logic. |
| `src/routes/_authenticated/gradebook.tsx` | `/gradebook` | 11.4 Gradebook | lib/gradebook | 6 |  |
| `src/routes/_authenticated/import.tsx` | `/import` | 11.5 Bulk import / unified import | components/import-redirect, lib/bulk-import, import-detect, import-panel (via redirect target) | 2 (apply) / 6 (UI) | 34L wrapper; real panel is components/import-panel.tsx. |
| `src/routes/_authenticated/journal.tsx` | `/journal` | 11.4 Journal and mood | lib/types, id, store/knowly | 6 | 455L, no dedicated lib module — logic inline/store. |
| `src/routes/_authenticated/labels.tsx` | `/labels` | 11.1 Labels | lib/labels, components/binder/label-picker | 3 | Binder labels (distinct from tags). |
| `src/routes/_authenticated/leagues.tsx` | `/leagues` | 11.6 Weekly leagues | lib/social/leagues, league-logic | 7 |  |
| `src/routes/_authenticated/leeches.tsx` | `/leeches` | 11.1 Leech management | lib/srs, answers, interactive | 3 | Threshold config + reset/suspend actions. |
| `src/routes/_authenticated/library.tsx` | `/library` | 11.1 Deck library (hub) + 11.6 public library | lib/social, social/library-logic, components/social/public-library, ./library-study-ui | 3 (public library 7) | Library = decks/modules/courses hub; public-library part is social/backend. |
| `src/routes/_authenticated/live.$code.tsx` | `/live/$code` | 11.6 Live multiplayer review (room) | components/live/live-room, live-room-logic, lib/social | 7 |  |
| `src/routes/_authenticated/live.tsx` | `/live` | 11.6 Live multiplayer review (lobby) | lib/social, components/live/live-room-logic, live-snapshot | 7 | Realtime channel dependent. |
| `src/routes/_authenticated/modules.$moduleId.index.tsx` | `/modules/$moduleId/index` | 11.2 Module reader/editor, Markdown/LaTeX, blocks, practice | components/blocks/*, module-markdown-lazy, questions/question-practice, reading/*, lib/module-actions/headings/schema, share/* | 4 (share 7) | 1,150L combined read+edit. |
| `src/routes/_authenticated/modules.$moduleId.print.tsx` | `/modules/$moduleId/print` | 11.5 Module print layouts | components/print/module-print-studio | 6 | 37L wrapper. |
| `src/routes/_authenticated/modules.$moduleId.tsx` | `/modules/$moduleId` | 11.2 Module layout | (Outlet only, 9L) | 4 |  |
| `src/routes/_authenticated/modules.forge.tsx` | `/modules/forge` | 11.5 Module prompt generation (legacy?) | lib/defaults, types, store/knowly | 6 | 149L; overlaps modules.prompter — check which is canonical. |
| `src/routes/_authenticated/modules.import.tsx` | `/modules/import` | 11.5 Module import | components/import-redirect | 2/6 | 21L redirect. |
| `src/routes/_authenticated/modules.index.tsx` | `/modules/index` | 11.2 Standalone modules list | lib/import-panel, library-sort, ./library-study-* | 4 |  |
| `src/routes/_authenticated/modules.prompter.tsx` | `/modules/prompter` | 11.5 Module prompt generation | lib/module-prompt, smart-mode, length-detail, components/source-file-upload, prompt-studio-nav | 6 | 494L; see forge overlap. |
| `src/routes/_authenticated/notes.$notebookId.tsx` | `/notes/$notebookId` | 11.3 Notebook canvas: pen/eraser/shapes/text/sticky/tape/image/audio, PDF annotation, search | lib/notes/db, notes/audio, notes/audio-recording, notes/pdf, notes/render, notes/study, import-panel | 5 | 4,054L — largest route by far. Canvas/pointer/pressure model is the native risk (spec §8). |
| `src/routes/_authenticated/notes.index.tsx` | `/notes/index` | 11.3 Notebook list/sections, PDF import entry | lib/notes/db, notes/pdf, notes/types, components/feature-tour | 5 | 896L. |
| `src/routes/_authenticated/onboarding.tsx` | `/onboarding` | 11.1 Onboarding | lib/auth-profile, avatar-store, defaults, onboarding-demos/resume, social-onboarding, components/onboarding/*, theme-picker | 1/3 (social steps 7) | 2,506L — largest route after notes/chat/settings. Includes Prompt Forge demo + profile setup. |
| `src/routes/_authenticated/papers.tsx` | `/papers` | Papers (not named in 11; cf. 11.5 exam print) | lib/papers, share-content, components/binder/label-picker, share/* | 6 | 443L. Spec gap: 'papers' sitting/library unnamed in §11. |
| `src/routes/_authenticated/print.tsx` | `/print` | 11.5 Print hub: flashcard/exam/cheat-sheet/course/module, duplex, cut guides | components/print/* (exam-paper, print-marketplace, multi-paper-config…), lib/print-options, print-themes, exam-print, flashcard-sheet-layout | 6 | 1,690L. Browser print CSS/window.print — full native layout-engine rewrite (spec §16). |
| `src/routes/_authenticated/question-bank.index.tsx` | `/question-bank/index` | 11.4 Question bank | lib/question-bank, answers, schema | 6 |  |
| `src/routes/_authenticated/question-bank.mock.tsx` | `/question-bank/mock` | 11.4 Question bank mock exam | lib/question-bank, schema, components/quiz/quiz-engine | 6 |  |
| `src/routes/_authenticated/question-bank.tsx` | `/question-bank` | 11.4 Question bank layout | (Outlet only, 9L) | 6 |  |
| `src/routes/_authenticated/quiz.tsx` | `/quiz` | 11.1 Quiz (mixed types) | components/quiz/quiz-engine | 3 | 33L wrapper; engine shared with exam/duels/mock. |
| `src/routes/_authenticated/report.tsx` | `/report` | Study report (not named in 11; cf. 11.4 analytics) | lib/answers, store/knowly | 6 | 265L. Spec gap. |
| `src/routes/_authenticated/review.tsx` | `/review` | 11.1 Daily Review queue, SRS | lib/srs, answers, interactive, gamification, components/questions/interactive-question, srs/grade-buttons | 3 | Cross-deck due queue. |
| `src/routes/_authenticated/route.tsx` | `/route` | Shell layout (all 11.x) | lib/site-metadata (NOINDEX) | 1 | ssr:false layout, Outlet only. Note: name implies auth but local/demo use flows through it — verify guard is in store/shell, not here. |
| `src/routes/_authenticated/settings.tsx` | `/settings` | 11.4 Settings/appearance/accessibility; backup; sync prefs | lib/themes, theme-dom, reduced-motion, backup-v2 (via store), components/theme-picker, app-install, social/chat-push-setup, hooks/use-wallpaper-url | 1 (appearance/a11y) + 2 (backup) + 6/7 | 2,014L. Chat-push setup = web push (VAPID) — native APNs replacement. Wallpaper/avatar stores are file-backed. |
| `src/routes/_authenticated/shortcuts.tsx` | `/shortcuts` | Keyboard shortcuts (web-only, outside 11) | components/app-shell | — drop / 8 | 151L static list; native equivalent is hardware-keyboard commands, optional. |
| `src/routes/_authenticated/snapshots.tsx` | `/snapshots` | 11.4 Restore points/snapshots | lib/cloud-local-content, avatar-store, wallpaper-store, download-or-share | 2 | 378L. |
| `src/routes/_authenticated/social-profile.tsx` | `/social-profile` | 11.6 Profiles / profile customization | lib/social, avatar-store, friends-ui, components/social/profile-card | 7 | 1,130L. |
| `src/routes/_authenticated/stats.tsx` | `/stats` | 11.4 Analytics/statistics, study history | lib/gamification, srs, answers | 6 |  |
| `src/routes/_authenticated/streak-races.tsx` | `/streak-races` | 11.6 Streak races | lib/social/streak-races, streak-race-logic, components/social/streak-races | 7 |  |
| `src/routes/_authenticated/study-rooms.$code.tsx` | `/study-rooms/$code` | 11.6 Study room deep link (redirect) | — | 7 | 14L redirect to /chat?room=$code. |
| `src/routes/_authenticated/study-rooms.tsx` | `/study-rooms` | 11.6 Study rooms (redirect) | — | 7 | 15L redirect to /chat?rooms=true. Native: deep-link alias only. |
| `src/routes/_authenticated/study.$deckId.tsx` | `/study/$deckId` | 11.1 Flashcard study + all 9 types, explanations, shuffling, bookmarks/notes | components/questions/interactive-question, question-rationales, question-tutor-panel, lib/answers, interactive, question-display, gamification, srs, keyboard-ownership | 3 | 1,637L core session. Keyboard shortcuts web-specific; tutor panel parity check needed. |
| `src/routes/_authenticated/tags.tsx` | `/tags` | 11.1 Tags | lib/answers, interactive | 3 | Tag management across decks. |
| `src/routes/_authenticated/timetable.tsx` | `/timetable` | 11.4 Timetable | lib/timetable | 6 |  |
| `src/routes/_authenticated/weak-spots.tsx` | `/weak-spots` | 11.1 Weak Spots | lib/srs, answers | 3 | Derived view over SRS/answer history. |
| `src/routes/account.tsx` | `/account` | 11.6 Account, sync, account deletion, devices | lib/account-deletion, account-devices, profile-sync-queue, download-or-share, social, storage-usage, store/cloud-sync | 7 | Public (non-_authenticated) route. Deletion/devices are backend-contract bound. |
| `src/routes/auth.callback.tsx` | `/auth/callback` | 11.6 Sign-in callback | lib/post-signin-redirect, store/auth-context, cloud-sync-context, store/knowly | 7 | Web redirect flow; native = ASWebAuthenticationSession + URL scheme/universal link. |
| `src/routes/auth.reset-password.tsx` | `/auth/reset-password` | 11.6 Account (password reset) | store/auth-context | 7 | Deep-link dependent. |
| `src/routes/index.tsx` | `/` | 11.6 sign-in entry / landing (not in 11.x as such) | components/brand/logo, paper-texture, theme-toggle, landing-developer-hatch, lib/developer-mode, post-signin-redirect, store/auth-context | 1 (shell) / 7 (auth) | Marketing landing 1,949L; native needs only signed-out entry, not landing parity. Developer hatch is web/dev-only. |
| `src/routes/login.tsx` | `/login` | 11.6 Account creation/sign-in; Demo profile | lib/demo-session, sample-notes, developer-mode, post-signin-redirect, components/login-feature-showcase | 7 (demo: 2/3) | 1,019L. No Google OAuth found in this tree (see coverage). Demo must stay offline. |
| `src/routes/privacy.tsx` | `/privacy` | Legal (outside 11) | components/legal-page, lib/site-metadata | 8 | Static text; bundle or link. |
| `src/routes/share-preview.$previewId.tsx` | `/share-preview/$previewId` | 11.6 Share previews (dev) | lib/dev-share-preview, components/share/shared-resource-view | 7 | Dev preview route; likely drop or gate in native release. |
| `src/routes/share.$token.tsx` | `/share/$token` | 11.6 Share links and public previews | lib/share-content, share-links, components/share/shared-resource-view, store/auth-context | 7 | Public token view; native needs universal links + unauthenticated fetch. |
| `src/routes/terms.tsx` | `/terms` | Legal (outside 11) | components/legal-page, lib/site-metadata | 8 | Static text. |

Non-route route-folder helpers: `src/routes/_authenticated/library-study-logic.ts` (152L, shared library/study selection logic, phase 3) and `library-study-ui.tsx` (446L, shared list/study UI used by decks/courses/modules/cram/review/study, phase 3/4). Both are real feature code hiding in the routes folder — port with core learning, not with routing.

Cross-cutting dependencies nearly every authenticated route shares (omitted per-row for brevity): `src/store/knowly.tsx` (AppState store/persistence orchestration), `src/components/app-shell.tsx` + `app-page.tsx` (chrome), `src/lib/types.ts`, `src/lib/utils.ts`. Auth/cloud routes additionally use `src/store/auth.tsx`, `auth-context.ts`, `cloud-sync.tsx`, `cloud-sync-context.ts`. `src/integrations/supabase/` holds the client. These four store files + types are the phase 1/2 backbone; no route ports before them.


## 2. Non-route services in `src/lib` (124 top-level modules)

- **Core learning / SRS / grading (phase 3):** `types.ts`, `answers.ts`, `interactive.ts`, `question-display.ts`, `srs.ts`, `rounds.ts`, `gamification.ts`, `learning-paths.ts`, `learning-path-prompt-builder.ts`, `merge-decks.ts`, `split-decks.ts`, `deck-tool-navigation.ts`, `review-navigation.ts`, `labels.ts`, `library-sort.ts`, `defaults.ts`, `id.ts`
- **Courses / modules / content blocks (phase 4):** `courses.ts`, `content-blocks.ts`, `course-schema.ts`, `module-schema.ts`, `module-actions.ts`, `module-headings.ts`, `reading-highlights.ts`, `cheat-sheets.ts`, `cheat-sheet-prefill.ts`, `papers.ts`, `math.ts`, `latex.ts`, `document-themes.ts`
- **Prompt Forge / generation (phase 6; schemas phase 2):** `schema.ts`, `prompt.ts`, `course-prompt.ts`, `module-prompt.ts`, `cheat-sheet-prompt.ts`, `smart-mode.ts`, `smart-prompt-builder.ts`, `length-detail.ts`, `document-extraction.ts`
- **Import / export / backup / print (phases 2 + 6):** `backup-v2.ts`, `bulk-import.ts`, `import-detect.ts`, `import-panel.ts`, `exam-bulk.ts`, `deck-export.ts`, `download-or-share.ts`, `docx-export.ts`, `docx-math.ts`, `docx-paper-design.ts`, `docx-utils.ts`, `flashcard-sheet-layout.ts`, `flashcard-vector-pdf.ts`, `exam-print.ts`, `print-colors.ts`, `print-measure-cache.ts`, `print-options.ts`, `print-parity.ts`, `print-rasterize.ts`, `print-themes.ts`, `question-bank.ts`, `gradebook.ts`, `timetable.ts`
- **Persistence / sync / account (phases 2 + 7):** `storage.ts`, `storage-usage.ts`, `cloud-app-state.ts`, `cloud-local-content.ts`, `cloud-account-switch.ts`, `sync-conflict.ts`, `state-tab-sync.ts`, `profile-sync-queue.ts`, `account-deletion.ts`, `account-devices.ts`, `auth-profile.ts`, `demo-session.ts`, `sample-profile.ts`, `sample-notes.ts`, `sample-notebooks.ts`, `sample-social.ts`, `avatar-store.ts`, `wallpaper.ts`, `wallpaper-store.ts`
- **Share (phase 7):** `share-content.ts`, `share-links.ts`, `share-url.ts`, `shared-view-tools.ts`, `send-to-chat.ts`, `dev-share-preview.ts`
- **Social glue outside social/ (phase 7):** `social-helpers.ts`, `social-onboarding.ts`, `social-sync.ts`, `friends-ui.ts`, `duel-snapshot.ts`
- **Dashboard / onboarding / navigation (phases 1 + 6):** `dashboard-content.ts`, `dashboard-launcher.ts`, `dashboard-layout.ts`, `onboarding-demos.ts`, `onboarding-resume.ts`, `navigation.ts`, `back-navigation.ts`, `post-signin-redirect.ts`
- **Platform / web-only shell (phase 1 or drop):** `app-install-context.ts`, `ios-install.ts`, `service-worker-update.ts`, `desktop-zoom.ts`, `chromium109-color-mix.ts`, `reduced-motion.ts`, `keyboard-ownership.ts`, `popout.ts`, `full-bleed.ts`, `sidebar-preferences.ts`, `theme-dom.ts`, `themes.ts`, `site-metadata.ts`, `app-status.ts`, `error-capture.ts`, `error-home.ts`, `error-page.ts`, `safe-url.ts`, `developer-mode.ts`, `zoom-reset-claim.ts`, `pdfjs-polyfills.ts`, `test-helpers.ts`, `utils.ts`
- **Hooks in lib:** `use-avatar-url.ts` (avatar object-URL hook; phase 7/profile). Unclassified remainder: none.

### `src/lib/social/` (35 modules, all phase 7)

- **Client/types/barrel:** `social-client.ts`, `types.ts`, `index.ts`
- **Friends/profiles:** `friendships.ts`, `profiles.ts`, `profile-customization.ts`, `usernames.ts`, `invite-codes.ts`, `privacy-preferences.ts`, `image-uploads.ts`
- **Chat:** `chat.ts`, `chat-actions.ts`, `chat-attachments.ts`, `chat-express.ts`, `chat-logic.ts`, `chat-notifications.ts`, `chat-organize.ts`, `chat-presence.ts`, `chat-receipts.ts`, `chat-safety.ts`
- **Rooms/live:** `rooms.ts`, `room-logic.ts`, `study-rooms.ts`, `study-room-logic.ts` (live-room logic itself lives in `src/components/live/`)
- **Competition:** `duels.ts`, `duel-scoring.ts`, `leagues.ts`, `league-logic.ts`, `streak-races.ts`, `streak-race-logic.ts`, `rivalry-seasons.ts`, `activity.ts`
- **Public library / demo:** `library.ts`, `library-logic.ts`, `demo-social.ts`

### `src/lib/notes/` (8 modules, all phase 5)

- `types.ts` (7 element types: stroke/text/sticky/tape/shape/image/audio; 8 page templates), `db.ts` (IndexedDB notebooks/pages, search, `exportAllNotes`/`replaceAllNotes`, per-notebook bundle), `render.ts` (canvas rendering/geometry), `pdf.ts` (PDF import/backgrounds), `audio.ts` + `audio-recording.ts` (playback, MediaRecorder capture, waveform, manual transcript), `study.ts` (study-text extraction/prompt flow), `tab-sync.ts` (web-only cross-tab sync — drop native).

Also outside `src/lib` but load-bearing: `src/store/` (knowly/auth/cloud-sync + contexts), `src/components/questions/` (interactive-question, question-practice, question-rationales, question-tutor-panel), `src/components/quiz/` (quiz-engine, quiz-report), `src/components/blocks/`, `src/components/print/` (13 non-test files), `src/components/social/`, `src/components/live/`, `src/components/arena/`, `src/components/srs/`, `src/components/share/`, `src/hooks/useSmartMode.ts`, `src/integrations/supabase/`, `src/pwa/`, `src/desktop/` (Tauri).


## 3. Coverage check against spec §11.1–11.6

Verdicts are against this tree only. "Found" = route and/or service evidence in-tree; it is not a behavior audit.

### 11.1 Core learning — all found
| Item | Verdict | Evidence |
|---|---|---|
| Dashboard and onboarding | Found | `_authenticated/dashboard.tsx`, `onboarding.tsx`, `lib/dashboard-*`, `lib/onboarding-*` |
| Deck library, create/edit/delete, tags and labels | Found | `decks.index.tsx`, `decks.$deckId.tsx`, `tags.tsx`, `labels.tsx`, `lib/labels.ts` |
| Nine question types | Found | `lib/types.ts` QuestionType: flashcard, multiple-choice, multiple-select, true-false, fill-blank, short-answer, ordering, matching, word-bank |
| Flashcard study / MC+MS / T-F / fill-blank / short-answer / ordering / matching / word-bank | Found | `study.$deckId.tsx`, `components/questions/interactive-question.tsx`, `lib/interactive.ts`, `lib/answers.ts` |
| Answer explanations and tutor notes | Found | `components/questions/question-rationales.tsx`, `question-tutor-panel.tsx` |
| Answer shuffling | Found | `lib/question-display.ts`, `lib/answers.ts`; `lib/shuffle-audit.test.ts` (doc 06) |
| Bookmarks and per-question notes | Found | `bookmarks.tsx`, `decks.$deckId.tsx` |
| Daily Review queue | Found | `review.tsx`, `lib/srs.ts` |
| Spaced repetition scheduler | Found | `lib/srs.ts`, `components/srs/` |
| Suspended cards | Found | `cards.tsx`, `components/srs/pause-card-button.tsx` |
| Weak Spots | Found | `weak-spots.tsx` |
| Leech management | Found | `leeches.tsx` |
| Cram Mode | Found | `cram.tsx` |
| Learning Paths and stage progress | Found | `lib/learning-paths.ts`, `components/learning-path-display.tsx`, `deck-tools.tsx`, `decks.index.tsx` |

### 11.2 Structured learning content — all found
| Item | Verdict | Evidence |
|---|---|---|
| Courses and course modules / lessons / assessments and progress | Found | `courses.*.tsx` (8 files), `lib/courses.ts` |
| Standalone modules | Found | `modules.*.tsx` (6 files), `lib/module-*.ts` |
| Markdown rendering | Found | `components/module-markdown.tsx` (+lazy wrapper) |
| LaTeX/math rendering | Found | `lib/math.ts`, `lib/latex.ts`, `components/math/math-text.tsx` (KaTeX) |
| Checkpoint questions | Found | `lib/types.ts` checkpoint block + course checkpoint SRS fields; lesson route |
| Timeline / worked problems / comparison tables / flowcharts / charts / vocabulary / formula / mind maps / scenarios | Found | `lib/content-blocks.ts` CONTENT_BLOCK_TYPES (10 types incl. reading-passage), `components/blocks/content-block-view.tsx` |
| Comparison hide/reveal | Found | `content-block-view.tsx` reveal-step state (print variant opens all) |
| Reading passages and highlights | Found | reading-passage block; `lib/reading-highlights.ts`, `components/reading/` |
| Cheat sheets | Found | `cheat-sheets.*.tsx`, `lib/cheat-sheets.ts` |

### 11.3 Notebook and documents — all found, one partial
| Item | Verdict | Evidence |
|---|---|---|
| Notebook list and sections | Found | `notes.index.tsx`, `lib/notes/types.ts` sectionId, `lib/notes/db.ts` |
| Pages and templates | Found | 8 PageTemplate values in `lib/notes/types.ts` |
| Pen/pencil/highlighter; pressure and color | Found | StrokeElement flat [x,y,pressure] triples, NoteTool union |
| Eraser and selection | Found | NoteTool eraser/select/move/pan; `notes.$notebookId.tsx` |
| Shapes / text / sticky / study tape / image | Found | Shape/Text/Sticky/Tape/Image elements in `lib/notes/types.ts` |
| Audio elements and playback | Found | AudioElement, `lib/notes/audio.ts` |
| Recording and transcript workflow | Partial | Recording found (`audio-recording.ts`, MediaRecorder, 10-min cap, waveform); transcript is manual typed/pasted text only — no speech-to-text in web (comment in `types.ts`). Native could add SFSpeechRecognizer, but that is new behavior, not parity. |
| PDF import and annotation | Found | `lib/notes/pdf.ts`, page `background` data URL |
| Search and study-text extraction | Found | `searchNotes`/`searchNotesInMemory` in `db.ts`, `lib/notes/study.ts` |
| Notebook export/backup | Found | `exportAllNotes`, `exportNotebookBundle` in `db.ts`; backup-v2 integration to confirm in chunk A/B |

### 11.4 Productivity and progression — all found
| Item | Verdict | Evidence |
|---|---|---|
| Focus Timer | Found | `focus.tsx` |
| XP and levels / streaks / achievements | Found | `lib/gamification.ts`, `achievements.tsx`, dashboard/stats |
| Analytics and statistics / study history | Found | `stats.tsx`, `report.tsx`, `lib/answers.ts` |
| Journal and mood | Found | `journal.tsx` (no lib module) |
| Timetable | Found | `timetable.tsx`, `lib/timetable.ts` |
| Goals | Found | `goals.tsx` (no lib module) |
| Gradebook | Found | `gradebook.tsx`, `lib/gradebook.ts` |
| Question bank | Found | `question-bank.*.tsx`, `lib/question-bank.ts` |
| Bookmarks | Found | `bookmarks.tsx` (also 11.1) |
| Settings and appearance | Found | `settings.tsx`, `lib/themes.ts`, `theme-dom.ts` |
| Accessibility settings | Found | `settings.tsx`, `lib/reduced-motion.ts` (Potato Mode in store; verify full a11y surface in settings audit) |
| Restore points/snapshots | Found | `snapshots.tsx`, `lib/cloud-local-content.ts` |

### 11.5 Import, generation and export — all found, one native-only
| Item | Verdict | Evidence |
|---|---|---|
| Prompt Forge | Found | `forge.tsx`, `generate.tsx`, `courses.forge.tsx`, `modules.prompter.tsx`/`modules.forge.tsx`, `cheat-sheets.forge.tsx`, `lib/prompt.ts` + per-type prompt builders. Overlap forge/generate and modules.forge/prompter needs canonical-flow ruling. |
| Deck/course/module prompt generation | Found | `lib/prompt.ts`, `course-prompt.ts`, `module-prompt.ts` (+ cheat-sheet-prompt, smart-prompt-builder) |
| Strict JSON validation | Found | `lib/schema.ts`, `course-schema.ts`, `module-schema.ts`, `content-blocks.ts` (Zod) |
| Bulk import | Found | `lib/bulk-import.ts`, `import-detect.ts`, `components/import-panel.tsx`, `import.tsx` |
| Question pack import | Found | via bulk-import/import-panel + schema (deckTitle pack form); no dedicated route |
| Course/module import | Found | `courses.import.tsx`, `modules.import.tsx` redirects into unified import |
| Full backup v2 import/export | Found | `lib/backup-v2.ts`, settings/snapshots |
| Flashcard print / duplex backs and cut guides | Found | `decks.$deckId.flashcards.tsx`, `lib/flashcard-sheet-layout.ts`, `flashcard-vector-pdf.ts`, `components/print/deck-flashcards*.tsx` |
| Exam print | Found | `lib/exam-print.ts`, `exam-bulk.ts`, `components/print/exam-paper.tsx`, `print.tsx` |
| Cheat-sheet/course/module print | Found | print studios under `components/print/`, `courses.$courseId.print.tsx`, `modules.$moduleId.print.tsx` |
| DOCX export | Found | `lib/docx-export.ts` + docx-math/paper-design/utils |
| PDF export | Found | `lib/flashcard-vector-pdf.ts` (jsPDF); other print paths rely on browser print-to-PDF — native must generate all PDFs itself |
| Share sheet / file provider | Partial (web analogue) | `lib/download-or-share.ts` (Web Share/download fallback); native share sheet + Files integration is new platform work, phase 6 |

### 11.6 Optional account and social — one not found
| Item | Verdict | Evidence |
|---|---|---|
| Account creation/sign-in | Found | `login.tsx`, `account.tsx`, `store/auth.tsx` |
| Google OAuth | **Not found in this tree** | No `signInWithOAuth`/provider usage anywhere under `src/` (grep, non-test). Spec §11.6/§15 phase 7 assume it; either it lives only in Supabase config/another branch, or spec overstates. Needs Fred/backend confirmation before phase 7 planning. |
| Demo profile | Found | `lib/demo-session.ts`, `sample-profile.ts`, `sample-social.ts`, login route |
| Optional account sync | Found | `store/cloud-sync.tsx`, `lib/cloud-app-state.ts` (chunked snapshot, PR #90/#93) |
| Account switching safeguards | Found | `lib/cloud-account-switch.ts` (+ guard tests, doc 06) |
| Friends and profiles | Found | `friends.tsx`, `social-profile.tsx`, `lib/social/friendships.ts`, `profiles.ts` |
| Chat and attachments | Found | `chat.tsx`, `lib/social/chat*.ts` |
| Read receipts, typing, presence preferences | Found | `chat-receipts.ts`, `chat-presence.ts`, `privacy-preferences.ts` |
| Activity feed | Found | `activity.tsx`, `lib/social/activity.ts` |
| Study rooms and room codes | Found | merged into `chat.tsx`; `study-rooms*.tsx` redirects; `lib/social/study-rooms.ts`, `rooms.ts` |
| Live multiplayer review | Found | `live.tsx`, `live.$code.tsx`, `components/live/` |
| Async duels | Found | `duels*.tsx`, `lib/social/duels.ts`, `duel-scoring.ts` |
| Weekly leagues | Found | `leagues.tsx`, `lib/social/leagues.ts` |
| Streak races | Found | `streak-races.tsx`, `lib/social/streak-races.ts` |
| Share links and public previews | Found | `share.$token.tsx`, `share-preview.$previewId.tsx`, `lib/share-links.ts` |
| Course/lesson/cheat-sheet sharing | Found | `lib/share-content.ts`, `send-to-chat.ts`, share buttons in course/lesson/cheat-sheet routes |
| Account deletion | Found | `lib/account-deletion.ts`, `account.tsx` |

## 4. Gaps, extras, and risks for the spec

1. **In tree, not in §11:** Arena (`arena.$deckId.tsx`, `components/arena/`), Papers (`papers.tsx`, `lib/papers.ts`), study Report (`report.tsx`), deck merge/split (`deck-tools.tsx`), Format tool (`format.tsx`), public Library (`library.tsx` + `lib/social/library.ts`), rivalry seasons (`lib/social/rivalry-seasons.ts`), keyboard Shortcuts page, landing/legal/developer-hatch surfaces. Each needs a scope/phase ruling; arena and papers are the largest unknowns.
2. **In §11, not in tree:** Google OAuth (above). Everything else in 11.1–11.6 has in-tree evidence.
3. **Duplicate/legacy flows to resolve before porting:** `forge.tsx` vs `generate.tsx`; `modules.forge.tsx` vs `modules.prompter.tsx`; three import redirect routes vs the unified import panel; study-rooms redirects (keep as deep-link aliases only).
4. **Web-only mechanics needing native equivalents, not ports:** service worker/PWA install (`__root.tsx`, `lib/service-worker-update.ts`, `ios-install.ts`), browser print CSS + `window.print` (all print studios), popout windows (`lib/popout.ts`, used across study/stats/gradebook), keyboard-ownership/shortcuts, cross-tab sync (`lib/state-tab-sync.ts`, `lib/notes/tab-sync.ts`), Chromium-109 color-mix shim, desktop zoom/Tauri, web push (`components/social/chat-push-setup.tsx` in settings), MediaRecorder/pdf.js/KaTeX rendering stacks.
5. **Size concentration = porting risk:** `notes.$notebookId.tsx` 4,054L, `onboarding.tsx` 2,506L, `chat.tsx` 2,182L, `settings.tsx` 2,014L, `index.tsx` 1,949L (droppable), `print.tsx` 1,690L, `study.$deckId.tsx` 1,637L, `dashboard.tsx` 1,403L. These eight files are where behavior hides inline rather than in `src/lib`; golden tests (doc 06) cover lib logic far better than these routes.
6. **PR #92 absence:** this tree predates the mobile UI overhaul, so route structure is current but mobile presentation evidence is not. Re-check route-level mobile behavior against post-#92 main before phase 1 navigation design.

