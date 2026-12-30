# Design

Hermex is the app Andrew opens every morning to go through his day with Atlas, and the place he asks Atlas things the rest of the day. The design has one job: make the day feel like one calm object he can hold, with Atlas one tap away.

**The direction: a day, not an inbox. Calm ground, colorful objects, one voice.** The app opens on today. The reading surface stays quiet and neutral. Color lives on discrete things (a Brief card, a goal, a workout, a tool step), each kind always in the same color. Every screen shares one type voice, one header, one set of controls and one way of moving.

This file is the system: the rules every screen follows. Three companions hold the detail, and you only need the one for the screen you are changing:

- [docs/design/object-key.md](docs/design/object-key.md): which paper each kind of thing wears.
- [docs/design/components.md](docs/design/components.md): how each built screen and component uses the system.
- [docs/design/decisions.md](docs/design/decisions.md): deliberate exceptions and why.

## Principles

1. **Neutral ground, colored objects.** Canvases, bubbles, and body text use the `hx*` neutrals. Color appears only on an object you could tap, link, or act on.
2. **A color means a place.** Each module owns one hue, and everything that lives in it wears that hue wherever it shows up: a book highlight, an article, a journal day and a wiki page are all Brain green, on the Brain, in the Brief and in chat. The icon and the kind line say which kind it is. Color is never assigned by sequence, position, or status. (Until 2026-11-10 each kind of card had its own hue; the Brain alone showed six and the modules read as different apps.)
3. **One material: glow.** Every colored thing is its hue on a wash of itself, deep in light mode and bright in dark mode, at two strengths: a faint `wash` for small objects (chips, request cards, drawer and log icons) and an opaque medium `card` fill for whole cards (Brief cards, the Goal hero). There are no fixed light papers anymore.
4. **Glow text is full strength.** Text in a hue is never faded; hierarchy comes from size and weight. Fading is for decorative marks only (corner icons, dividers). Faded glow fails contrast.
5. **Nous blue means interactive.** `Color.accentColor` (`#0053FD` / `#4A84FE`) is the tint for controls, the send button, links, and "Atlas is working". It is never an object color, and it belongs to the app's own plain surfaces. On a colored object, and on any screen that belongs to it (its open card, a recording made from it), controls wear the object's color instead: a chosen capsule fills with the glow (`onGlow` text) and the others sit on its wash and edge (`ChoiceButton` does this from `\.hxPaper`), and on a Daily Brief card the card's ink is the tint (`.tint(palette.ink)`), so the dictation mic wears it too. Interview prep is one object everywhere, so every Prep control wears the Prep glow, on its neutral cards too (`PrepPrimaryButton` always did). Glass bars over a page (the person page's action bar) stay Nous blue. Blue on a colored card reads as out of place.
6. **Status colors stay semantic.** `hxSuccess`, `hxWarning`, and `hxDanger` mark outcomes (done, needs care, failed), and on Money a gain or a loss. They are not object colors.
7. **Today first.** Home is the day: what to do now, what is waiting, then everything else. A screen opens on its one current thing, never on a menu of everything it can do.
8. **One action, at the thumb.** A surface has one main action. It is the largest control, it sits at the foot of the card or screen, and it is in the same place on every surface of that kind. Whatever the user does most on a screen is the easiest thing to reach on it.
9. **Everything answers a touch.** Anything tappable responds the moment a finger lands, before the action runs. No dead rows.
10. **Numbers are marks.** A count the user tracks is drawn as dots, pips or rings in fixed columns, never as a bar or a bare number.
11. **Motion explains.** Something moves to show where it came from, where it went, or that Atlas is at work. Nothing moves to decorate.

## Color

### Neutrals (`Config/HermexColors.swift`)

| Token | Light | Dark | Use |
|---|---|---|---|
| `hxCanvas` | `#F8FAFF` | `#0D1117` | Every screen background, chat included (navy-tinted, never pure black) |
| `hxSurface` | `#FFFFFF` | `#161B22` | Rows, composer, the opaque base under floating cards |
| `hxTextPrimary` | `#17171A` | `#E6EDF3` | Body text |
| `hxTextSecondary` | `#666678` | `#7D8590` | Metadata |
| `hxSeparator` | `#D0D7DE` | `#30363D` | Hairlines |
| `hxUserBubble` | `#DAE7FD` | `#17243A` | User messages |

Prefer `hx*` over UIKit system colors (`systemBackground`, `secondarySystemBackground`, `.label`, `.separator`) in new and touched code.

### Papers (`HermexPaper`, `Config/HermexColors.swift`)

Each paper is one hue rendered as a glow that adapts to the appearance:

- `glow`: text and symbols in the hue (the "Glow" column below).
- `wash`: the hue at 16%, behind small objects.
- `card`: a whole card's opaque fill: the hue at 20% over `hxCanvas` in light, and over `hxSurface` in dark (14%; **warm hues** `opener`, `reading`, `past`, `plain` at 12%), so a dark card lifts off the canvas instead of sinking into it, and warm never mixes into navy, which reads as muddy brown.
- `edge`: a 0.5 pt hairline in the hue, so a wash or card keeps its edge on the light canvas.
- `onGlow`: text on a solid `glow` fill (a primary button).
- `secondaryInk`: supporting text on a `card` or `wash`, never `hxTextSecondary`: the ink at 80% in light, the glow at 80% in dark (the light ink is dark-on-dark there).

`glow` and `secondaryInk` clear 4.5:1 on both `wash` and `card` in both appearances (`DesignSystemTests` checks every paper). `paper` and `ink` are the original light index-card values, kept as each hue's source.

| Paper | Paper / ink | Glow light / dark | Wears it |
|---|---|---|---|
| `opener` | `#FFF1DC` / `#3A2410` | `#8A5200` / `#F6C77E` | Today (accents only; see the opener) |
| `quote` | `#D9E8FF` / `#0E3264` | `#1D4FB8` / `#8DB4FF` | A goal |
| `book` | `#FFDCE6` / `#6B1534` | `#A8335E` / `#F59AB8` | Goals' drawer row; a goal |
| `wiki` | `#D3F2E2` / `#0E4A33` | `#137049` / `#5FD3A0` | The Brain and everything from it |
| `reading` | `#FFE4D1` / `#5A2A0C` | `#9A4410` / `#F5A37A` | Meals |
| `notes` | `#E6DCFF` / `#33197A` | `#5B3FC4` / `#B39DFF` | File attachments and file rows, Feedback, Lessons |
| `video` | `#D2F0F4` / `#0B4650` | `#0E6D7A` / `#5CCFE0` | Body, Sleep |
| `past` | `#FFEFC2` / `#4E3A00` | `#7A5C00` / `#E8C55A` | Money |
| `advisor` | `#DCE8F8` / `#0F2E4D` | `#175782` / `#82C8F7` | Check-in, Letter to her, From your people |
| `plain` | `#F4F0E8` / `#2A2A28` | `#5E5646` / `#D6CDBB` | Follow-ups, Atlas's own cards, every tool step |
| `mandarin` | `#FFDDD6` / `#5E1A0E` | `#B03A22` / `#FF9C85` | Mandarin practice |
| `orchid` | `#F3DDFB` / `#45105A` | `#8A2BB0` / `#DDA2F2` | Interview prep, everywhere, and the Brief's Daily Ask, search and lesson cards |
| `ledger` | `#EEF3D6` / `#2F3A0A` | `#4F6300` / `#C2DA6E` | (unused since 2026-11-13; a goal may still name it) |
| `dusk` | `#F3E4EE` / `#4A1F3D` | `#8C3D74` / `#E7A3CF` | The weekly review's cards, Looking ahead |
| `rose` | `#FFDADD` / `#5C1420` | `#B0203A` / `#FF8A96` | Us: the Brief's Us card, Brain › Us |
| `kitchen` | `#E3EEDB` / `#22381A` | `#46682F` / `#B2D49A` | (unused since 2026-11-13; a goal may still name it) |

### The object key

Which paper each kind of thing wears is in [docs/design/object-key.md](docs/design/object-key.md), with the shared papers and the spending category colors. The short form, by place:

| Place | Name | Paper |
|---|---|---|
| Waiting on you (approvals, questions, Needs you) | `.request` | `opener` |
| The Brain and everything from it | `.knowledge` | `wiki` |
| People, letters, Memory, Skills | `BrainModuleID.people.paper`, `.recall` | `advisor` |
| Interview prep, the job search | `.prep` | `orchid` |
| Goals (the module; each goal keeps its own) | `.goals` | `book` |
| Body, Sleep | `.training` | `video` |
| Meals | `.meal` | `reading` |
| Money | `.money` | `past` |
| Reviews, Looking back, Looking ahead | `DeckPalette.week` | `dusk` |
| Us: the Brief's Us card, Brain › Us (the Us page, the retros) | `.us` | `rose` |
| Files, Feedback, Lessons, Tell a story | `.file`, `.feedback`, `.story` | `notes` |
| Atlas's own machinery: every tool step, system cards | `.tool` | `plain` |

Add a new kind of object to the object key, `Config/HermexStyle.swift` and `ObjectKeyTests` in the same change. A failed tool step keeps its color and adds an `hxDanger` mark.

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
- **Card foot.** A card's main action is pinned to the foot of the card, under a hairline on the card's own paper, so it is at the same height on every card and the words scroll above it. The deck does this for every card with one main action (`DeckCardView`'s `foot`): writing, a lesson, an idea's Next, and what a card's own view pins with `DeckFootActionKey` (Record, Keep this one, Use this). File It and the Mandarin card's steps stay inline ([decisions](docs/design/decisions.md)). An open card's link to its module sits in the same place, as the secondary button when the card already has a main action.
- **Supporting text** on any card is `.foregroundStyle(.hxSecondary)`.
- **A chip on a card of another paper is opaque** (`HXChip(isOnAnotherPaper: true)`): its wash is laid over `hxSurface`, because a 16% tint over another hue mixes to mud (a green idea chip on the advisor's blue card). On a neutral surface, or on a card of its own paper, a chip stays a plain wash.

## Screens

- **Home** (the drawer, `ChatDrawerView`). The app opens here, unless something asked for a chat or a screen (an intent, a widget, a notification, a share). Top to bottom: search; the modules as a grid of tiles, two to a row, each on a neutral card, carrying the one fact that matters now ("Filed 8:19 AM", "Push next"); one quiet line of housekeeping when chats wait to be archived, with no card of its own; Pinned and Recents; then, pinned at the foot, Status and Settings. Home has no new-chat control: closing it lands on the chat, whose composer is the place to ask, and a conversation's header carries New Chat. Back out of a screen the drawer opened returns here; a screen opened from a chat or a link returns to where it was opened. The chat under the drawer never takes the keyboard.
- **Module home.** Same order on every module, 16 pt gutter, 16 pt between blocks: **Now** (one glow card for the one thing to act on), **Needs you** (request cards, only when something waits), **This week** (neutral cards of dots), then the rest.
- **The deck** (the Daily Brief and reviews). One card at a time. A row of pips under the header (`DeckProgressPips`) shows where you are and what is answered. Each card: kicker, headline, the words, and the card foot with its one action. Writing happens in one sheet (`DeckWritingSheet`): the question, the words, and a foot bar with the mic in the middle as its largest control, what the mic is doing, and the sheet's one Done.
- **Chat.** The transcript is flat and neutral. Objects in it (tool steps, files, citations, requests) are the only color. A new chat greets for the time of day (`ChatGreeting`). The composer is a pill that grows while typing; sending shrinks it back and drops the keyboard, so the reply has the screen (Settings can keep the keyboard up). Send wears the control color.

## States

- **Loading.** Cache first, then the network in place. Only a cold open shows a placeholder (`HXModuleHomePlaceholder`, `HXPlaceholderLines`), shaped like what will arrive. The swap is `.hxLoadSwap(phase)`. A bare spinner is for a control that is busy, never for a screen.
- **Empty** (`HXEmptyState`). A symbol in the place's glow, one line saying what would be here, and the one action that fills it. An empty list never repeats "nothing" per row, in words or in marks: an empty day shows its date and a plus. A count of zero invites instead of reporting ("Show up today to start a streak", not "0-day streak").
- **Failed** (`HXFailedView`). What couldn't load, why, and **Try again**.
- **Working** (`HXWorkingMark`, `ChatWorkingRowView`). While the newest thing in a turn is not reply text (it rests while words arrive, and returns when a tool runs after them): Atlas's mark, three stars in the control color with light hopping from one to the next, beside the elapsed time ("Working for 12s"). Tool steps say what it is doing, as chips, once there are any.

## Motion

All motion comes from `HXMotion` (`Config/HermexMotion.swift`). Choose a curve by what is moving, never by screen. No view builds its own `.spring`, `.easeOut`, or bare `withAnimation {}`.

**What motion is for.** Four jobs, in order of how often they apply:

1. **Answer.** A press responds within a frame (`press`).
2. **Connect.** A thing that opens grows from where it was tapped and returns there (`.zoomSource`); a surface arrives from the edge it lives on and leaves the same way (`panel`). Only one surface moves at a time: the drawer finishes closing before a screen pushes.
3. **Keep the place.** Content that changes in place swaps without moving the things around it (`swap`, `disclosure`).
4. **Show life.** Reserved for four moments: a deck card in the hand (`card`), a mark landing (`pop`), Atlas at work (`HXWorkingMark`), and light answering something that happened to a card (§ Light). Nothing else is expressive.

| Curve | Timing | Use |
|---|---|---|
| `press` | smooth, caller's duration | A control pressed down and released |
| `quickState` | easeInOut 0.16 s | A small state flip: a pick, a rating, a toggle, a hint or control chrome showing or hiding |
| `disclosure` | smooth 0.18 s | Expanding or collapsing in place: show more, a peek, a section or a worked answer opening |
| `chrome` | smooth 0.22 s | The composer's and session search's chrome growing and shrinking |
| `scroll` | easeOut 0.2 s | Scrolling to a row in code: the latest message, last night, the current exercise |
| `swap` | smooth 0.25 s | Content replaced in place: the next page, a new question, a refreshed chart, list rows added or removed |
| `panel` | smooth 0.3 s | A surface arriving or leaving: the drawer, a toast, an opened card, a picker over the composer |
| `card` | spring 0.4 s, bounce 0.15 | A deck card moving: swiped, flown off, pulled back, settled, fanned, dropped. The page turns as the finger lifts, while the old card is still flying, so the pips, the haptic and the new card's wake answer the release |
| `reveal` | easeOut 0.35 s | A row or tile arriving as its card comes on top; lists stagger by `rowStagger` (0.08 s) |
| `pop` | spring 0.4 s, bounce 0.3 | A mark landing: a dot filling (staggered by `dotStagger`, 0.025 s), a star, a seal, a bot's reaction |
| `draw` | easeInOut 1.2 s | A number counting up or a ring drawing itself, once |
| `breathe` | easeOut 1.6 s, repeating | Atlas at work (`HXWorkingMark`), the only repeating curve; each of the mark's three stars starts a third of the clock after the last |
| `wake` | easeOut 1.1 s | One shell of light crossing a card's stars (`.hxWake`): a card coming on top, a card opening |
| `spark` | smooth 0.4 s | A point of light crossing from one thing to another (`HXSparkFlight`), or hopping between the fan's marks |

`clarificationToggle` (easeOut 0.22 s, the keyboard's clock) and the transcript's row transitions stay chat-only.

**Reduce Motion.** Every curve takes `reduceMotion` and returns `nil`, so the change snaps, never a shorter ease. The one exception is `panel`, which returns `HXMotion.crossfade` (easeInOut 0.2 s), because a surface appearing must still read as a change. The deck uses the same crossfade to turn a page instead of flying a card, and its fan opens and closes without moving. No light plays (§ Light): a wake, a spark and the swipe's gathering light are skipped, and what they would have lit is simply there. Movement transitions (`bottomOverlayTransition`, `disclosureTransition`) become a plain fade, and `replaceTransition` (one piece of content replacing another in place: a card's front and back, a question and its answer) is a blur crossfade that becomes a plain fade.

**Loading.** Cache first, then the network in place: a screen with something saved shows it and refreshes under it, and only a cold open shows a placeholder (§ Components, Loading placeholder). The swap from placeholder to content, or to a failure, is `.hxLoadSwap(phase)` on the screen's state switch: one crossfade on `swap`, keyed on which branch shows (loading, loaded, failed), never on the payload, so a refresh that brings new data doesn't fade the screen. A section that arrives late uses it too, keyed on whether the section is there. A change that lands after a server write goes inside an animated transaction keyed on the one value that changed (Meals' Tonight on `tonightLogged`, a day's dot on its state), so a `DeckDot` landing or a `numericText` roll actually plays; a `contentTransition` with no transaction does nothing.

**A finished lift lands before it folds.** When the last set of a workout's open card is done and answered, its result (a pip a set, popping in, and how it compares with last time) takes the place of the card's buttons for `HXMotion.landing` (1.1 s); then the card folds, the next one opens on `swap`, and the list scrolls to it in the same movement. Any tap on the card in that time keeps it open. A folded row and an open card's header never share an id, or the list holds the old one until it scrolls. A weight or count carried down to the sets below rolls (`numericText`) one row after another by `rowStagger`, and an answer folds into the line it belongs to (`foldInTransition`), so he sees where each number went. A lift's strength chart draws its line once when the page opens.

**Haptics** go through `.hxSensoryFeedback`, which honors Settings' Haptic Feedback switch; never call `.sensoryFeedback` directly. The live workout has three, one per tap however many things it checks off: a selection for a warm-up move, a medium impact for a set, a success for a finished lift. A success plays as the server takes the write, from a counter the view model bumps on each one that lands (`landedCheckIns`, `landedLogs`), not on the tap.

A live chip fades in as its call arrives (off for replays and under Reduce Motion), and opening the log uses `disclosure`. A card or chip that opens a screen is its zoom source (`.zoomSource(for:cornerRadius:)`): the screen grows out of it and shrinks back into it on the way back, with the system's crossfade under Reduce Motion. Goal cards, every Brain row, card and chip that opens a page (home, list and search rows, link cards, the reader's rows, the shelf's source chip), module grid cards, and chat citation chips zoom; screens the drawer opens slide in as usual.

**Nothing loops or repaints continuously**, with seven exceptions, each still under Reduce Motion:

- **Prep's sparkle.** While Atlas grades a Prep answer, the submit button's sparkle breathes (a symbol effect) beside a once-a-second counter, because that wait runs long enough to look stuck. The Prep tutor's "Thinking" bubble uses the same sparkle until its first words stream in, and so does Hulcher's card after a workout ("Hulcher is reading your sets", over the note's shape in the wash) until his note arrives or the reads run out, about 90 seconds.
- **Prep's story clock.** While a story is told, its clock label (only the label) ticks once a second, because the telling is timed against 4:00 like the interview. It stops when the story is sent.
- **Chat's working counters.** The working row's elapsed time (`ChatWorkingRowView`), the active run's status line (`ChatActiveRunStatusView`) and a clarification's expiry badge (`ClarificationRequestCard`) each tick once a second inside their own `TimelineView`, so nothing around them redraws, and only while the run or the question is on screen, because a wait with no moving number reads as stuck.
- **The call's constellation** (`VoiceCallStarfield`, `VoiceCallMind.swift`) is a mind of stars and redraws at 60 fps while Atlas thinks and speaks and 30 fps while idle or listening, because it follows the live audio levels. About 2,000 stars make a 3D cloud with no drawn outline (knots around each call memory, threads along the links between them, a soft halo), each joined to its nearest neighbors by faint bowed fibers (`MindNetwork`), inside a geodesic membrane of 220 points (`MindLattice`) that is brighter toward the limb; a slow noise field drifts the stars and the cloud turns in 3D with perspective. The ball never breaks. Listening cools it; the membrane trembles with the mic and each word heard closes in from the surface as a shell of light. Thinking sends six seekers (`MindSeekers`) walking the network a fiber at a time toward places they haven't been, lighting what they visit, with sparks running faster along the fibers. Each memory Atlas finds pulls signals in through the network until it ignites in its paper with its name beside it, the membrane near it takes its color, and a route along the fibers grows from the previous memory to it. When the reply starts, a pulse runs that chain in 0.8 s and the network rings out from it once, with a soft bloom. Speaking warms it: the memory Atlas speaks from breathes with its voice (loudness smoothed over about 0.4 s), and each phrase (at most one every 1.1 s, `VoicePulses`) spreads brightly hop by hop from that memory across most of the mind, moving to the next memory after a pause or every third phrase; the swell is per phrase, never per word. Muted while it's the user's turn, or reconnecting, the whole mind dims to about half. Cutting Atlas off snaps toward listening on the next frame with a light haptic. Each call lays out a fresh mind, and a memory used again later in the call lights in the same place (`ConstellationLayout.slot`); each new shape is wired off the main thread. Star and fiber colors are raw per-frame components inside the Canvas (`StarSprites`, marked `design-drift: allow`), not tokens; memory nodes wear their papers' dark glows. Reduce Motion pauses the timeline and draws each phase still, crossfading between phases. Measured on the iPhone 17 simulator in a Debug build: about 3.5 ms to step and record a frame, under 5 ms at worst.
- **The bot face** (`BotFaceMotion`) plays short scripted bits (a glance, a blink, a hop; 0.5–1.6 s each) at 60 fps, idle ones every 4–9 s while the face is on screen, so a bot reads as present. Between bits nothing redraws. Reduce Motion skips the bits and holds the face still.
- **A cue diagram** (`CueDiagramView`) redraws at up to 60 fps for the three reps it plays when it appears or is tapped, 12 s in all, then rests on the start pose and nothing redraws; the holds inside a rep don't redraw either. The rep's timing (hold, ease to the end of the effort, hold, ease back; 4 s) is part of the drawing, so it is not an `HXMotion` curve. Reduce Motion shows the end of the effort, still.

- **Atlas at work** (`HXWorkingMark`): three stars in the control color, each flaring and fading once every 1.6 s a third of the clock apart, so light hops round them while a turn has not produced words. Three repeating Core Animations on opacity and scale; no view redraws. It stops the moment words arrive. Reduce Motion holds the three stars still.

### Light

Cards and saved words are the one place Atlas shows that it is thinking with you, and it shows it with light (`Config/HermexLight.swift`). The call's constellation is the source: stars, and light that travels between them.

1. **Light is an event.** It plays once, because something happened to the card, and then it is gone. When nothing happens, nothing moves and nothing redraws: there is no ambient field, shimmer or drift.
2. **Light is points, never lines.** A card's light draws no line: none between two things, none inside the card. A connection is shown by light arriving: a spark crosses, and what it reaches lights up. (The call's constellation keeps its fibers, and Prep its dotted connector; this rule is for the light on cards and saved words.)
3. **Light wears the paper** of the thing it belongs to (its glow; on a neutral card, its ink), never Nous blue, so it never reads as a control. `HXWorkingMark` is the exception: it is Atlas itself, in the control color.
4. **A card's mark is its star.** Light gathers on it and leaves from it: a card's top trailing corner, where a deck card's corner mark sits.

| Moment | What plays | Reduce Motion |
|---|---|---|
| A card comes on top of its stack, in the deck or the Brain review (a swipe, a pick from the fan) | `.hxWake`: one shell of light crosses the card's stars out from its mark, on `wake`. Each card has its own stars, fixed by its id (`HXStarField`, 56 points), invisible at rest. The review's neutral summary gives off no light | Nothing |
| A card in the hand | Light gathers on the mark of the card coming to the top as it nears (`CardDeal.gathering`), and is gone at release, when that card's wake leaves from the same point | Nothing |
| The deck fanned | Each card's mark is a small dot above it in its paper, and a brighter one (`HXSpark`) hops to the pick on `spark` | The dots show; the hop snaps |
| A card opens to fill the screen (`.opensAsFullCard`) | One wake from the point that was touched, across the card's own stars | Nothing |
| The writing sheet's mic hears a phrase | A ring of stars closes in on the mic (`HXStarRing`, on `wake`), at most one every 1.1 s, the call's pace. Typing moves nothing | Nothing |
| A written answer lands (its sheet closes with new words) | The words swap onto the card (`replaceTransition` on `swap`), the page's pip fills, one success haptic, and a seal lands on the answer (`.hxIgnites`, on `pop`) | The words and the seal are there |
| The server finds what the answer touches | "Connects to": the pages by name, each an opaque chip in its own paper that opens the page, lighting up in order (`.hxIgnites`). Names, never a count. Drawn again later they are simply there | The chips are there |
| A Brain page's "Links to" row comes on screen for the first time | One spark crosses the row from its heading in the page's paper and the cards arrive in order behind it (`reveal`, `rowStagger`); coming back to the page replays nothing | The cards are there |

**Cost.** A wake is one `Canvas` behind the card's content, redrawn only for its 1.1 s (`HXWakeLight` is `Animatable` on a counter of wakes and draws nothing at a whole number); the mic's ring is the same at 16 points. A spark in flight is one small view repositioned for its 0.4 s, and the gathering light follows the drag that is already moving the cards. None runs at rest, so none is an exception to the rule above.

## Accessibility

- Every text style is Dynamic Type through `AppFont`. A row that cannot fit at accessibility sizes stacks; it never truncates the thing the user came for.
- `glow` and `secondaryInk` clear 4.5:1 on `wash` and `card` in both appearances (`DesignSystemTests`).
- On a paper, a placeholder and a control that is waiting (Mandarin's later steps, its empty send button) wear `secondaryInk`, never a faded glow or the system placeholder gray. An empty day ring is the ink at 55%, about 3:1 in dark.
- Every curve takes `reduceMotion`. Movement becomes a fade or a snap, never a shorter ease.
- Marks drawn as dots and pips carry a VoiceOver value in words ("3 of 5 this week").
- Touch targets are 44 pt or more, including icon buttons in a row.

## Keeping to it

`scripts/check-design-drift` blocks new drift in the commit hook, `ObjectKeyTests` asserts the object key, and [docs/agents/design-review.md](docs/agents/design-review.md) is the review to run before committing UI work. Deliberate exceptions are in [docs/design/decisions.md](docs/design/decisions.md).

## Components

The entry for every built screen and component is in [docs/design/components.md](docs/design/components.md).

## Decisions and exceptions

In [docs/design/decisions.md](docs/design/decisions.md).
