# Navigation options A/B/C — decision required (not frozen)

Evidence base: Phase 0 follow-up doc 01 section 6 (PR #92 re-audit).
The placeholder shell in this PR implements none of these as a decision;
its tab set is configuration (`ShellConfiguration`).

## Option A — Mirror the web dock: 4 tabs + More
Dashboard / Daily Review / Deck Library / Chat; everything else in a More
list grouped like the web sidebar.
- For: shipped daily loop, thumb-reachable since #92, badges (due count,
  friend requests) already have a home.
- Against: labels truncate at phone widths (short labels = naming ruling);
  Chat top-level while Courses/Modules/Notebooks sit in More mirrors web
  grouping, not necessarily study-first native IA; More duplicates the IA.
- Screen flow: study loop 1 tap; courses/notebooks 2+ taps via More;
  course reading keeps tab bar + needs Contents elsewhere.

## Option B — Study-first tabs, social demoted
Dashboard / Review / Library (decks+modules+courses hub) / Notes; Chat and
social in More or a profile entry.
- For: matches spec phase order (learning 3, courses 4, social 7); Library
  is already a hub concept on web.
- Against: diverges from the daily loop Fred just merged on web; chat/friend
  badges lose their dock home; no usage data beyond a code comment.
- Screen flow: all study content 1 tap; social 2 taps; notebooks first-class.

## Option C — Dock destinations, native presentation
Option A destinations, but More is a native sheet/list with search
(command-palette analogue), course Contents is a nav-bar sheet, badges via
tab-bar badge values.
- For: keeps A's loop, avoids stacking two bars in course reading (~120px
  on a 5.5" screen), most native-feeling.
- Against: most design work; search-in-More is new behaviour to specify;
  still inherits A's Chat-vs-study IA question.
- Screen flow: like A, with faster More traversal and cleaner course mode.

## Requirements whichever option wins
44pt touch floor independent of text scale; system-owned safe areas;
content never hidden behind tab bar; theme follows applied appearance
(paper #FCF9F3 / night #151310); three-state motion; streak/XP on
Dashboard, not persistent chrome; wide tables scroll in-card.

**Decision needed from Fred: A, B, or C (plus short tab labels).**
Until then the shell stays placeholder.
