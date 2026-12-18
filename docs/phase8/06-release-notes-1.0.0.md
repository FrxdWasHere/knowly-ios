# Knowly 1.0.0 (8) — release notes

First native iOS release. Local-first study workspace for iPhone,
iOS 16.0+, built for the iPhone 8 Plus.

- Decks with all nine question types, grading, SRS Daily Review,
  Weak Spots, Leeches, Cram Mode, Learning Paths and quizzes.
- Courses, modules and cheat sheets with structured blocks,
  Markdown/math rendering, highlights and progress.
- Notebooks with drawing canvas, all element types, PDF import,
  audio notes, search and bundle round-trip.
- Dashboard, analytics, XP/streaks/achievements, Focus Timer,
  journal, timetable, goals, gradebook, Prompt Forge, bulk import,
  Print Studio with vector PDF/DOCX export.
- Optional Supabase account: chunked snapshot sync, share links,
  friends, chat, study rooms, live review, duels and leagues.
  Everything core works signed out and offline.
- Backup-v2 import/export compatible with Knowly web; a pre-import
  recovery backup is saved before every import and can be restored
  from Settings > Backup and restore.
- Accessibility: VoiceOver labels, Dynamic Type, reduced motion,
  high-contrast and colorblind-safe palettes, density and font
  scale, Potato Mode for older devices.
- No analytics, tracking, ads, subscriptions or in-app AI service.
  MIT licensed; fonts under SIL OFL 1.1.

Known limits: push notifications and Apple/Google sign-in are not
in this release; distribution is an unsigned IPA for Sideloadly
until Fred rules otherwise; physical-device validation checklist
ships in docs/phase8/02. The unsigned IPA is built without Supabase
settings, so the optional account features are off in that build;
they need a build with SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY set.
