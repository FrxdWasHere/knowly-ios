# UI draft v0.1 implementation — deviation and assumptions

Fred: "build ts" (18 Dec 2026). Draft source:
`Knowly_Native_iOS_UI_draft_v0.1.md` (908 lines; note the file ends inside
section 4.2 — sections 5/6 referenced in the text, including the formal
assumptions list, are not present in the file as received).

## Conflict resolution (deviation, documented)
Draft tabs Today/Library/Review/Notebooks/More CONFLICT with Fred's
approved Navigation Option C. **Approved decision wins for tab structure:**
Home (Dashboard) / Review (Daily Review) / Library (Deck Library) / Chat
tabs + More as searchable grouped sheet (Study: Courses, Modules,
Notebooks; Social: Friends, Chat, Study Rooms; Account: Profile,
Settings, Achievements), course contents via toolbar/sheet, native badges.
The draft governs screen content, tokens, and components. Draft screens
without an approved More slot (Cheat sheets, Prompt Forge, Print studio,
Progress, Focus Timer, Landing) are reachable from Dashboard/Library/
Settings links in this draft build.

## Built vs stubbed (honest)
Built as draft SwiftUI screens with labelled demo data, empty/loading/
error/offline state showcases, dark mode, Potato/reduced-motion policy,
accessibility labels: 2.1 Landing, 2.2 Sign-in/account, 2.3 Dashboard,
2.4 Library, 2.5 Deck detail + question editor, 2.6 Study session
(flashcard flip + grade bar; other types share container, not each fully
interactive), 2.7 Quiz, 2.8 Daily Review, 2.9 Course reader with all ten
content blocks presented, 2.10 Module reader/editor, 2.11 Cheat sheets,
2.12 Notebooks list + finger-drawing canvas (basic stroke capture, not
tiled/PencilKit production ink), 2.13 Prompt Forge (validate is a JSON
shape check only; schema validation Phase 2), 2.14 Print studio preview,
2.15 Progress + sub-screens, 2.16 Social hub + chat thread, 2.17 Settings,
2.18 Focus Timer.
Stubbed/not wired: all backend, persistence reads, sync, auth, real
import/export/print rendering, math rendering, handwriting recognition.
No backend behavior invented; no data contracts changed; notebook
sortIndex Option A as approved.

## Assumptions [A#] implemented as draft defaults
A1 skeleton after 250ms (static blocks), A2 paging 50, A3 five tabs
(superseded by Option C structure), A4 dark token variants (adopted into
DesignTokens), A5 custom canvas, A6 first-steps card (copy only),
A7 create account row, A8 sign-out/switch copy, A9 stage names from data,
A10 editor fields by type, A11 grades kept on exit (copy), A12 grade
intervals omitted, A13 resume time (copy), A14 new-card cap from settings,
A15 weak-spot ranking by lapses, A16 cram copy flagged unconfirmed,
A17 native markdown/math approach, A18 highlights/scenario presentation,
A19 explicit mark-complete, A21 cheat-sheet controls, A22 undo cap,
A23 paper templates, A24 PDF overlay, A26 duplicate rules unspecified,
A27 web prompt templates reused, A28 cards-per-page unspecified,
A29 analytics ranges, A30 no calendar integration, A31 question-bank bulk
unspecified, A32 server-resolved handles, A33 share-link management,
A34 privacy defaults off (proposed), A35 block/report, A36 study options,
A37 import cancel, A38 restore-point creation unspecified, A39 deletion
local-library effect unconfirmed, A40 timer length, A41 notification
permission timing, A42 timer XP/history unspecified, A43 font PostScript
names (fonts not yet bundled; system fallback).
[A20/A25 not present in received text.]

## Proposed [P] not built as existing
Sign in with Apple shown dashed/labelled Proposed only. Handwriting
recognition not built. Google OAuth not drawn as existing.


## Standing design rule — homepage accents (Fred, 18 Dec 2026)
The homepage-accent revision applies to existing AND all future screens:
visible animated dot-grid texture on landing/dashboard headers (static
under Potato/reduced-motion), coral + grape flat color blocks, hard offset
ink shadows on hero/sticker cards, 3px rules, mono tabular counts,
sticker-style library cards, grape for XP/level/selected states, coral
primary/due. Dense study screens stay Bound Edition calm; dark-mode
no-box rule and light-paper rule intact; AA contrast; A10 performance.
Knowly fonts bundled: Space Grotesk (display), DM Sans (body), JetBrains
Mono (counts/labels), OFL-1.1 static files, UIAppFonts-registered,
Dynamic Type scaling with system fallbacks.
