# The app's screens in detail

The longer rules for every screen that isn't a page of the book: the reasons, the exact components and the edge cases behind [DESIGN.md](../../DESIGN.md). Where the two differ, DESIGN.md wins.

## Principles

1. **Neutral ground, colored objects.** Canvases, bubbles, and body text use the `hx*` neutrals. Color appears only on an object you could tap, link, or act on.
2. **A color means a place.** Each module owns one hue, and everything that lives in it wears that hue wherever it shows up: a book highlight, an article, a journal day and a wiki page are all Brain green, on the Brain, in the Brief and in chat. The icon and the kind line say which kind it is. Color is never assigned by sequence, position, or status. (Until 2026-11-10 each kind of card had its own hue; the Brain alone showed six and the modules read as different apps.)
3. **One material: glow.** Every colored thing is its hue on a wash of itself, deep in light mode and bright in dark mode, at two strengths: a faint `wash` for small objects (chips, request cards, drawer and log icons) and an opaque medium `card` fill for whole cards (Brief cards, the Goal hero). There are no fixed light papers anymore.
4. **Glow text is full strength.** Text in a hue is never faded; hierarchy comes from size and weight. Fading is for decorative marks only (corner icons, dividers). Faded glow fails contrast.
5. **Nous blue means interactive.** `Color.accentColor` (`#0053FD` / `#4A84FE`) is the tint for controls, the send button, links, and "Atlas is working". It is never an object color, and it belongs to the app's own plain surfaces. On a colored object, and on any screen that belongs to it (its open card, a recording made from it), controls wear the object's color instead: a chosen capsule fills with the glow (`onGlow` text) and the others sit on its wash and edge (`ChoiceButton` does this from `\.hxPaper`), and on a Daily Brief card the card's ink is the tint (`.tint(palette.ink)`), so the dictation mic wears it too. Interview prep is one object everywhere, so every Prep control wears the Prep glow, on its neutral cards too (`PrepPrimaryButton` always did). Glass bars over a page (the person page's action bar) stay Nous blue. Blue on a colored card reads as out of place.
6. **Status colors stay semantic.** `hxSuccess`, `hxWarning`, and `hxDanger` mark outcomes (done, needs care, failed), and on Money a gain or a loss. They are not object colors.
7. **Now first.** A screen opens on its one current thing, never on a menu of everything it can do.
8. **One action, at the thumb.** A surface has one main action. It is the largest control, it sits at the foot of the card or screen, and it is in the same place on every surface of that kind. Whatever the user does most on a screen is the easiest thing to reach on it.
9. **Everything answers a touch.** Anything tappable responds the moment a finger lands, before the action runs. No dead rows.
10. **Numbers are marks.** A count the user tracks is drawn as dots, pips or rings in fixed columns, never as a bar or a bare number.
11. **Motion explains.** Something moves to show where it came from, where it went, or that Atlas is at work. Nothing moves to decorate.

## Space

One scale, as `HXSpace` (`Config/HermexControls.swift`). New and touched code uses the tokens; a literal is for a measured optical fix only.

| Token | pt | Use |
|---|---|---|
| `xxs` | 2 | A title and the line under it |
| `xs` | 4 | An icon and its label, chips in a row |
| `sm` | 8 | Lines in a block, controls side by side |
| `md` | 12 | Rows in a card, a kicker and its headline |
| `lg` | 16 | The screen gutter, between blocks, a neutral card's inset |
| `xl` | 24 | A full-screen glow card's inset, between sections |
| `xxl` | 32 | Above the first block of a quiet screen |

- **Gutter:** 16 pt on every screen (`HXSpace.gutter`).
- **Card inset:** 16 pt on a neutral card (`HXSpace.cardInset`), 24 pt on a glow card that fills the screen, like the Brief's and its open cards (`HXSpace.glowInset`); a glow card among others on a module home (`HXCard`) keeps 16.
- **Row height:** 52 pt for a row with an icon tile or two lines, 44 pt for a one-line row (`HXSpace.row`, `HXSpace.rowCompact`). Touch targets are never under 44 pt.

## Shape

One radius scale, as `HXRadius`:

| Token | pt | Use |
|---|---|---|
| `xs` | 6 | Inline code, thumbnails, log icon tiles |
| `sm` | 10 | Rows, attachment tiles, buttons, drawer icon tiles |
| `md` | 14 | Inset blocks, choice buttons, Home's tiles |
| `lg` | 18 | Section cards, action cards (approval overlay, Bot request card) |
| `xl` | 28 | Glow cards (Brief cards, Goal hero) |

Use `.continuous` corners everywhere. Chips are capsules. The composer keeps its own geometry (`ChatComposerMetrics`: a pill, and 26 pt when expanded), and the clarification card that docks on it uses the same 26 so the two read as one surface.

## Elevation

Shadows, as `.hxShadow(_:)`:

- **`paper`**: black at 0.08, radius 14, y 6, for glow cards. **`stacked`** (0.06, 10, y 4) for deck cards waiting behind the top one.
- **`float`**: black at 0.12 (light) or 0.28 (dark), radius 14, y 6, for the composer and floating glass controls.
- **`modal`**: black at 0.22, radius 18, y 12, for a card over a dimmed screen (the approval overlay).

Everything inline in chat is flat.

## Type

One voice, three faces, all Dynamic Type through `AppFont`:

- **Display: SF Pro Rounded** (`AppFont.display`): screen titles, card headlines, Brief questions, Goal titles, and headings in Atlas's replies (the Markdown theme's headings use `FontFamily(.system(.rounded))`). Semibold.
- **Body: SF Pro**: everything you read at length, controls, metadata.
- **Saved words: New York** (`AppFont.serif`), only for words a person saved: quotes, book highlights, past journal entries, recap answers, and his answer on a Brief card once written. Prep's story scripts (behind "Show script" on a story rep, and the sample telling after it) and a boss's sample answer count, because they are built from Andrew's own stories; a lesson question's worked answer is not, so it stays in the body font. Nothing else is serif. A letter or a memory opened in the Brain is his saved words too, so its page reads in serif; every other page is SF Pro.

No `.system(size:)` on text. The one exception: an SF Symbol inside a fixed-size control (a round button, a media control) keeps a fixed point size, since a growing glyph would break the control.

**Roles.** Use the role, not a size. Display is semibold; the one bold is a Brief card's lead sentence (an idea, a story's title). `.hxText(_:)` applies a role's font and color in one call (`HXTextRole`: `rowTitle`, `rowSubtitle`, `meta`, `sectionCaption`, `screenTitle`, `readerTitle`, `quote`).

| Role | Font |
|---|---|
| Screen title (the header) | `AppFont.display(.headline)` |
| Card headline | `AppFont.display(.title3)`; `.title2` on a hero and on a Brief card, whose question is semibold and whose idea is the one bold |
| Section header | `AppFont.display(.subheadline)` |
| Row title | `AppFont.body()`; `.subheadline(.semibold)` in a dense card |
| Row detail, metadata | `AppFont.subheadline()` or `.footnote()` in `.hxSecondary` |
| A sentence to read on a card (a learned rule, an answer played back) | `AppFont.body()`; footnote is for labels and notes, never for a sentence you read |
| Kicker | `AppFont.caption(.semibold)`; `.footnote(.semibold)` on a Brief card |
| Chip, trailing note | `AppFont.caption(.medium)` |
| Button | `AppFont.body(.semibold)` |

**A card's headline** (its title or its question, on the card and in the writing sheet) is in the card's hue while it is short, and in `hxTextPrimary` once it runs past about two lines (`DeckPalette.headline(for:)`): a long question in a hue is slower to read, and in dark a pastel headline and the pale button fight for the eye. The kicker, chips and button still carry the color. The same goes for anything of a paragraph's length: his own answer is serif in `hxTextPrimary` on the wash, never in the hue.

## Controls

All in `Config/HermexControls.swift`. A screen never builds its own button capsule.

- **Buttons** (`HXButtonStyle`, as `.buttonStyle(.hxPrimary)`, `.hxSecondary`, `.hxDestructive`; `.hxPrimary(.large)` for the one main action of a card or screen). Capsules, full width, 50 pt when large and 40 pt otherwise (the one control under 44 pt: a regular button always sits in a row or stack with at least 4 pt around it, so its touch target is 44). Primary fills with the object's `glow` and `onGlow` text on a paper, and with Nous blue on plain surfaces. Secondary sits on the wash and edge. One primary per surface. A quiet action (Undo, a link) is plain text in the tint.
- **Press** (`HXPressStyle`, as `.buttonStyle(.hxPress(.row))`). Every other tappable thing: `.row` dims, `.card` and `.capsule` also give slightly, `.icon` gives more. New code does not use `.buttonStyle(.plain)` (the drift check flags it); a button that must not respond says why. `.chatTactile` and `.chatDecision` are Chat's older names for the same two styles.
- **Choices** (`ChoiceButton`). A chosen capsule fills with the glow; the others sit on the wash and edge.
- **Chips** (`HXChip`). The one chip. A filter or tag that can be chosen is an `HXFilterChip`, which takes the control color when chosen.
- **Rows** (`HXRow`). The one list row: a leading slot (a thumbnail, an avatar or an icon tile), a title, an optional subtitle, and a trailing note or chip. Settings rows sit 52 pt apart with every icon on the same 28 pt tile. Rows in one card share one leading width, so their titles share one edge.
- **Search** (`HXSearchField`). One field: `hxSurface`, `sm` corners, a magnifier, a clear button, and the neutral card's hairline, so it shows on the light canvas. No shadow. The Brain home's "Ask or find anything" is not a search field: it asks Atlas, so it is drawn as a composer.
- **Header** (`.hxNavigationTitle(_:subtitle:)`). Every screen: a glass circle on the left (back, or the menu on a chat), a centered title in the display voice, at most two glass actions on the right.
- **Section header** (`HXSectionHeader`). Sentence case, never uppercase, with an optional count beside the title and an optional trailing note. It starts at the edge of the card it heads, never inset from it: callers add no horizontal padding, and a `List` uses `.hxListSectionHeader()`.
- **Sheets.** Cancel leads and Done or Save trails. A sheet that writes has a Done; one that only shows has a close mark. The drag indicator is visible on any sheet that can be pulled down.
- **Icons.** One symbol per job: close `xmark`, more `ellipsis`, forward `chevron.right`, done `checkmark`, warning `exclamationmark.triangle.fill`, retry `arrow.clockwise`, edit `pencil`, compose `square.and.pencil`, send `arrow.up`, mic `mic.fill`. Outline by default; fill only for a selected state or a status mark.

## Surfaces

- **Neutral card** (`.hxCard()`): `hxSurface`, an `hxSeparator` hairline, `lg` corners. Grouped rows on any screen.
- **Rows in a long list** (`.hxListCardRow(_:)`). A list that needs `List` (paging, swipes) draws the same neutral card one row at a time: 16 pt from the screen's edges, rounded at the first and last row, a hairline between, from the row's content edge. Rows never run full-bleed across the screen. A grouped settings-style list or a form uses `HXList` or `HXForm` instead of `List` or `Form`: they put the canvas behind and `hxSurface` on every row, where the system's own fill is black or gray in dark. A section header in one is `HXSectionHeader` with `.hxListSectionHeader(gutter: 0)`.
- **Glow card** (`HXCard`, `.hxCardSurface(_:)`): the object's `card` fill, `edge` hairline, `xl` corners, the `paper` shadow. A card sets its paper as the tint and as `\.hxPaper`, so the controls inside take its color.
- **Request card** (`HXNeedsYouCard`, `.glowSurface(.request, …)`): anything waiting on the user.
- **Card foot.** A card's main action is pinned to the foot of the card, under a hairline on the card's own paper, so it is at the same height on every card and the words scroll above it. The deck does this for every card with one main action (`DeckCardView`'s `foot`): writing, a lesson, an idea's Next, and what a card's own view pins with `DeckFootActionKey` (Record, Keep this one, Use this). File It and the Mandarin card's steps stay inline ([decisions](decisions.md)). An open card's link to its module sits in the same place, as the secondary button when the card already has a main action.
- **Supporting text** on any card is `.foregroundStyle(.hxSecondary)`.
- **A chip on a card of another paper is opaque** (`HXChip(isOnAnotherPaper: true)`): its wash is laid over `hxSurface`, because a 16% tint over another hue mixes to mud (a green idea chip on the advisor's blue card). On a neutral surface, or on a card of its own paper, a chip stays a plain wash.

## Screens

- **The menu** (the drawer, `ChatDrawerView`; "home" in older notes and code). Top to bottom: search; the book, across the full width; the modules as a grid of tiles, two to a row, each on a neutral card, carrying the one fact that matters now ("Filed 8:19 AM", "Push next"); one quiet line of housekeeping when chats wait to be archived, with no card of its own; Pinned and Recents; then, pinned at the foot, Status and Settings. Over a chat it has no new-chat control: closing it lands on the composer, the place to ask. Over the book, New Chat sits beside search, and a conversation's header carries New Chat. Back out of a screen the drawer opened returns here; a screen opened from a chat or a link returns to where it was opened. The chat under the drawer never takes the keyboard.
- **Module home.** Same order on every module, 16 pt gutter, 16 pt between blocks: **Now** (one glow card for the one thing to act on), **Needs you** (request cards, only when something waits), **This week** (neutral cards of dots), then the rest.
- **The deck** (the Daily Brief and reviews). One card at a time. A row of pips under the header (`DeckProgressPips`) shows where you are and what is answered. Each card: kicker, headline, the words, and the card foot with its one action. Writing happens in one sheet (`DeckWritingSheet`): the question, the words, and a foot bar with the mic in the middle as its largest control, what the mic is doing, and the sheet's one Done.
- **Chat.** The transcript is flat and neutral. Objects in it (tool steps, files, citations, requests) are the only color. A new chat greets for the time of day (`ChatGreeting`). The composer is a pill that grows while typing; sending shrinks it back and drops the keyboard, so the reply has the screen (Settings can keep the keyboard up). Send wears the control color.

## States

- **Loading.** Cache first, then the network in place. Only a cold open shows a placeholder (`HXModuleHomePlaceholder`, `HXPlaceholderLines`), shaped like what will arrive. The swap is `.hxLoadSwap(phase)`. A bare spinner is for a control that is busy, never for a screen.
- **Empty** (`HXEmptyState`). A symbol in the place's glow, one line saying what would be here, and the one action that fills it. An empty list never repeats "nothing" per row, in words or in marks: an empty day shows its date and a plus. A count of zero invites instead of reporting ("Show up today to start a streak", not "0-day streak").
- **Failed** (`HXFailedView`). What couldn't load, why, and **Try again**.
- **Working** (`HXWorkingMark`, `ChatWorkingRowView`). While the newest thing in a turn is not reply text (it rests while words arrive, and returns when a tool runs after them): Atlas's mark, three stars in the control color with light hopping from one to the next, beside the elapsed time ("Working for 12s"). Tool steps say what it is doing, as chips, once there are any.

## Accessibility

- Every text style is Dynamic Type through `AppFont`. A row that cannot fit at accessibility sizes stacks; it never truncates the thing the user came for.
- `glow` and `secondaryInk` clear 4.5:1 on `wash` and `card` in both appearances (`DesignSystemTests`).
- On a paper, a placeholder and a control that is waiting (Mandarin's later steps, its empty send button) wear `secondaryInk`, never a faded glow or the system placeholder gray. An empty day ring is the ink at 55%, about 3:1 in dark.
- Every curve takes `reduceMotion`. Movement becomes a fade or a snap, never a shorter ease.
- Marks drawn as dots and pips carry a VoiceOver value in words ("3 of 5 this week").
- Touch targets are 44 pt or more, including icon buttons in a row.
