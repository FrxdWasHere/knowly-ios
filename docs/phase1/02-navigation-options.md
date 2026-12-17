# Navigation Option C — APPROVED (Fred, 18 Dec 2026)

Decision: retain approved web destinations, native iOS presentation.

- Native tab navigation: Home (Dashboard) / Review (Daily Review) /
  Library (Deck Library) / Chat, plus More.
- More is a searchable, logically grouped native sheet:
  - Study: Courses, Modules, Notebooks
  - Social: Friends, Chat, Study Rooms
  - Account: Profile, Settings, Achievements
- Course contents via native toolbar button + sheet, never a second
  persistent bar.
- Native tab badges (due count, friend requests) via tab-bar badge values.
- 44pt touch floor independent of text scale; system-owned safe areas;
  content never hidden behind the tab bar; theme follows applied
  appearance (paper #FCF9F3 / night #151310); three-state motion;
  streak/XP on Dashboard, not persistent chrome.

Implemented in `Knowly/App/PlaceholderShellView.swift` (`AppShellView`,
`MoreSheetView`, `CourseContentsButton`). Feature screens behind the
destinations are later phases. Options A/B as originally presented are in
Phase 0 follow-up doc 01 section 6 and PR #2 history; C was chosen over
mirroring the dock literally (A) and study-first demotion of social (B).
