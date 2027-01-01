# Design

Hermex holds an illustrated book of its reader's life, and opens on it once he turns that on. Each morning he turns through a few pages: the day outside, one question that goes deep, a line about someone close, a letter. The rest of the app, chat first, is behind it.

**The direction: one growing world, his words in it.** The book is a place: the same house, tree and rooms every day, in the real weather and light, changed by what he writes. Behind the book, the app stays calm and neutral, with color only on objects. The two share one type voice, one set of controls and one way of answering a touch.

Read § The book for a page of the book and § The rest of the app for any other screen. The other sections hold for both. Detail lives in [object-key.md](docs/design/object-key.md), [components.md](docs/design/components.md), [app-detail.md](docs/design/app-detail.md), [motion.md](docs/design/motion.md) and [decisions.md](docs/design/decisions.md).

## Principles

1. **His words are the story.** What he wrote is set in serif and shown as he wrote it. Atlas speaks in sans, briefly. Atlas never writes his story or a letter.
2. **One thing at a time.** A page asks one question. A surface has one main action: the largest control, at the thumb, in the same place on every surface of its kind.
3. **Then it rests.** A finished page says so and stops. Nothing counts streaks, scores a day, mentions a skipped page, or asks him to come back.
4. **Ask before telling.** Atlas raises something as a question first. When it does say a plain thing, his own dated lines sit beside it.
5. **Everything answers a touch** the moment a finger lands, before the action runs. No dead rows.
6. **Motion explains.** Something moves because he touched it, or to show where it came from or went. Nothing moves to decorate.
7. **Numbers are marks.** A count he tracks is lanterns, dots, pips or rings, never a bar or a bare number. Measurements (a temperature, a weight) stay numbers.
8. **Never guess.** Old weather shows its time, missing weather shows none, and success shows only once the server has it.

## The book

### Pages

Every page is a picture above and words below, on one 390 by 800 pt layout that scales to the phone. The picture takes the top 70% and fades into the page's ground; words never sit on the picture without a ground of their own.

| Page | Picture | Words |
|---|---|---|
| Opening | The whole house and tree | The one line that matters today, six hours to slide through, Open today |
| Question | Close on the tree | Where they left off, one question, one follow-up, then rest |
| The two of them | The door and the path | One question, one line |
| Letter | Her room | One question, the letter, when it can be opened |
| Close | The whole house and tree | Today's lantern, and a place for a quick line |
| One line a day | The whole house and tree | One large microphone |

- **One foot.** Every page ends in the same full-width 50 pt capsule in the same place, with one row under it for quiet choices, kept when there are none. Never two capsules, and never a loose link to turn the page.
- While a page waits for his words, the capsule is **Turn the page** in the quiet style: the field's color, its words in the main action's color. Once there are words, the same place holds **Done** in the main style.
- Words start a short, steady distance under the picture and the foot stays put. Room that short words leave is between them and the foot, never between them and the picture.
- The microphone says nothing while it waits. What it is doing stands centered under it, in room that is always kept.
- A question over three lines is set at 20 pt instead of 22.
- The clock and battery are dark or light by the sky, or the wallpaper, behind them (`BookClockInk`), on every page and while the hours are dragged.
- Once he has answered, the field becomes his words in serif. The question leaves; the words stay.
- A page that needs scrolling scrolls its words, never the picture.
- Where the words would cover the close tree's crown or trunk, the question page stands further back, so crown, trunk, ground and house are above them, and the meadow or snow runs on down to the words. It chooses once, by the longest question it may ask, and the picture stays that size through the page. At the largest text sizes the date and the words still cover part of it.

### Who is speaking

| Voice | Face |
|---|---|
| His words, and a line of his that comes back | New York, 18 pt, regular |
| Atlas's sentence | SF Pro Rounded, 17 pt, medium |
| Atlas's question | SF Pro Rounded, 22 pt, bold, in the ask color |
| A page's greeting | SF Pro Rounded, 32 pt, bold |
| Dates, hours, notes | SF Pro Rounded, 13 to 15 pt, semibold |

Sizes are the default setting's; every one is Dynamic Type through `AppFont`.

### The world

- **Crisp, and whole.** Clean edges, layered depth, real detail: bark that follows the limb, leaves shaped like leaves, snow that settles unevenly. Nothing may look like shapes stuck together. A new picture is held up beside the approved ones before it ships.
- **One light**, from the upper left by day and from the windows by night. Every object in a scene shares it.
- **It is the same place.** The house, tree, path, pines and village never move. A scene is a closer look at the same world, or one from further back, and a window shows what is really outside it. The house is not visible from inside itself.
- **Traces, never people.** Footprints in snow, shoes by the door, a lit window, a second mug. No drawn person, face or silhouette. A photo he adds may show anyone.
- **It keeps what he did.** A day he wrote lights one lantern. Today's is the largest, in a darker frame with a bright rim, and by day the leaves behind it lie in shade, so it is found at once on any crown. Once sixty hang there, the oldest thirty gather into one larger, warmer lantern, and so on, so the tree is still a tree after a year or five and every day is still in it. A letter leaves one object in her room, by its subject. Nothing dims, wilts or disappears because he didn't.
- **Her room is made ready.** It never says she is born or how old she is. The eight newest letters stand on the sill and the bookcase; each keeps its place until a newer one needs it, and older ones go in the box by the crib. The object follows the letter's subject: a star (advice, being her father), a book (a story, or a subject the app does not know), a flower (her mother), a globe (the world), a heart (love), a moon (thinking). Two alike are kept apart when there is room, and a later one that must stand beside its twin comes in a second color (`BookRoom.isSecond`). One that comes with no other of its kind in the room is in its natural color. The color stays with its letter, in the room and in every list. Under the room its letters are listed too, newest first. Nothing counts them, and nothing in the bed may look like someone lying there.
- **One hand draws her room.** Furniture and objects are solids from the same painter (`scripts/book-art/solids.js`): volume, texture, one light, soft shadows where things touch. At night the lamp's light falls off with distance over both.
- **He can pause her.** One plain switch takes the letter, her room and questions about her out of the app, and her part out of the Daily Brief. Until the Mac has heard, any question it wrote may be about her, so none is asked. Nothing says so afterwards. Words he had begun there, or on any question that may be about her, are put away, not lost: they are back when he resumes, and until then no page or card shows, counts or sends them. The Goals screens, card, widget, reminders and Siri leave out what the Mac marks as about her, and say nothing of it.
- **A hard day asks less.** The question comes plain, with no theme to keep or leave, and her letter asks nothing: it offers **Not today** first with **Write to her** under it, and the question comes only when he taps that. Nothing says why, and nothing marks it afterwards. When he tells of something hard during the day, a question he hasn't begun gives way to a gentler one with a crossfade; one he is answering, or has answered, stays.
- **Never gloomy on purpose.** The picture follows the sky, never the mood of what he wrote.

### Weather and light

- The season sets the land and the tree, the forecast sets the air, and the hour sets the light.
- The sun is low when it rises and sets and highest in the middle of the day; the moon takes its place after dark. Neither goes behind the clock or the pills, and nothing drifts across them, where two leaves would make a face.
- Snow that falls on a green season lies as a light dusting on roofs, step and hill tops (`BookDusting`). Fog is thick far off and thin up close, and lanterns shine through it.
- The hours run evenly between the text margins, with the weather and temperature of each. Only the light tile behind them follows the sun. Sliding them, tapping one or dragging the sun all move the same clock. Let go and it drifts back to now.
- The line of words says what to do about the weather, not only what it is: "Snow from 3 PM. Wear your boots."

### Its colors

A page is **night** or **day** by the light in its picture, not by the phone's appearance setting. Ground and text change in the same frame, never as a fade, because a fade passes through a moment when they match.

| Token | Night | Day |
|---|---|---|
| Ground | `#1C1F45` | The season's paper: winter `#F6F2EE`, spring `#F1F5E4`, summer `#EDF4DC`, autumn `#FBF0DD` |
| Ground under her room | `#1C1F45` | `#FBEFE2`, in every season |
| Text | `#FBEFE2` | `#26304A` |
| Quiet text | `#CDC4DE` | `#4F5870` |
| Question | `#FFD9A0` | `#7A3520` |
| Main action, and its text | `#FFD9A0`, `#2A1C10` | `#7A3520`, `#FFFFFF` |
| Field | `#2C3060` | `#FFFFFF` |
| Weather marks: cloud, sun, drop | `#B9B4DA`, `#FFD27A`, `#A9D0FF` | `#7682A0`, `#B86A0A`, `#2F74B8` |

All text clears 4.5:1 on its ground in every season, weather and hour, and the weather marks 3:1 (`BookPaletteTests`). Labels over a picture are white on a dark pill (`#161838` at 78%, `.bookPill()`). The tokens are `BookPalette`; a page sets `\.bookPalette`, which gives `HXButtonStyle`'s primary the main action's color and its secondary the field's. The book uses no papers and no Nous blue; the main action's color is its only tint.

### How it moves

- **Turning.** A page bends like paper and follows the finger both ways: at 30% of the turn its edge has crossed 30% of the page, and the turn is over as the paper leaves the screen. It is still when the finger is. Letting go past 30%, or with a flick, finishes the turn; otherwise it falls back. One drag turns one page, and a button turns it the same way. The back of a page is plain paper (`BookPalette.leaf`), muted at night, and the leaf's shadow falls beside its edge.
- **Each page arrives in its own way**, once a day, from something in its picture: lanterns light, footprints come up the path, the mobile stirs. It waits until the page lies flat, takes under 1.5 s and never holds up a tap. No two pages share an entrance, and none is a block of text rising. A page that turns away mid-entrance is held as it is, and goes on if it falls back. On a hard morning nothing plays, and only the opening page's light comes up. [motion.md](docs/design/motion.md) lists them all.
- **A scene shows whole or not at all.** The ground and the words are there at once. The picture fades in over them when its paintings and the weather are ready, and doesn't wait more than two seconds for the weather. Weather that comes later fades over the scene before it.
- **Nothing that matters stands behind the clock.** The crown, the roof, the sun and the moon are clear of the phone's island at 393 pt, and his words never push the picture down to a strip of sky: it stands back first, then the words scroll.
- **Today's lantern is lit once**, on the last page. The pages before it don't show it until then, and show it lit afterwards.
- **The air moves when he does**: while he touches the page, and once as a page lands, then it settles within two seconds. On the opening page it keeps its pace until the light is up, so about a second longer. Fireflies drift round once and a storm flashes once with it. The wind's lines go when it does. On a hard morning a landing leaves it all still. At rest nothing redraws.
- **The sky follows his finger.** Between two hours the weather changes all along the way, and a cloud, a drop or a bolt comes in where it stands.
- **Reduce Motion.** Pages crossfade, the air is still, and entrances are simply finished.

## The rest of the app

The longer version of these rules, with the reasons and edge cases, is in [app-detail.md](docs/design/app-detail.md).

1. **Neutral ground, colored objects.** Canvases, bubbles and body text use the `hx*` neutrals. Color appears only on an object you could tap, link or act on.
2. **A color means a place.** Each module owns one hue, and everything in it wears that hue wherever it shows up. Color is never assigned by sequence, position or status.
3. **One material: glow.** A colored thing is its hue on a wash of itself. Text in a hue is full strength, never faded.
4. **Nous blue means interactive** (`Color.accentColor`), on the app's own plain surfaces. On a colored object, and any screen that belongs to it, controls wear the object's color instead. Interview prep wears its own everywhere.
5. **Status colors stay semantic.** `hxSuccess`, `hxWarning` and `hxDanger` mark outcomes, and on Money a gain or a loss.

### Neutrals (`Config/HermexColors.swift`)

| Token | Light | Dark | Use |
|---|---|---|---|
| `hxCanvas` | `#F8FAFF` | `#0D1117` | Every screen background, chat included (navy-tinted, never pure black) |
| `hxSurface` | `#FFFFFF` | `#161B22` | Rows, composer, the opaque base under floating cards |
| `hxTextPrimary` | `#17171A` | `#E6EDF3` | Body text |
| `hxTextSecondary` | `#666678` | `#7D8590` | Metadata |
| `hxSeparator` | `#D0D7DE` | `#30363D` | Hairlines |
| `hxUserBubble` | `#DAE7FD` | `#17243A` | User messages |

Prefer these over UIKit's system colors.

### Papers (`HermexPaper`)

Each paper is one hue as a glow that adapts to the appearance: `glow` for text and symbols, `wash` (16%) behind small objects, `card` for a whole card's opaque fill, `edge` for its hairline, `onGlow` for text on a solid fill, and `secondaryInk` for supporting text on a card or wash. In dark, a card's fill is laid over `hxSurface`, and warm hues are lighter so they never turn brown.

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

Which paper each kind of thing wears, in full, is in [object-key.md](docs/design/object-key.md). By place:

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

### Surfaces

- **Neutral card** (`.hxCard()`): `hxSurface`, a hairline, `lg` corners. In a `List`, `.hxListCardRow(_:)` draws it a row at a time; settings and forms use `HXList` and `HXForm`. Rows never run full-bleed.
- **Glow card** (`HXCard`, `.hxCardSurface(_:)`): the `card` fill, `edge`, `xl` corners and the `paper` shadow. It sets its paper as the tint, so the controls inside take its color.
- **Request card** (`HXNeedsYouCard`): anything waiting on him.
- **Card foot.** A card's main action is pinned to its foot, under a hairline, at the same height on every card.
- **Supporting text** is `.foregroundStyle(.hxSecondary)`. A chip on another paper's card is opaque (`isOnAnotherPaper: true`).

### Screens

- **What opens first.** The menu, until he turns on **Open on the book** in Settings; then the book, unless something asked for a chat or a screen (an intent, a widget, a notification, a share). Only that switch turns it on: looking at the book from the menu, or writing in it, doesn't. With it on, the first return on a new day opens the book again if he left from the menu or the book. After a server switch, the menu opens.
- **The menu** (`ChatDrawerView`) slides in from the left edge: search, the book, the modules as tiles that each carry the one fact that matters now, Pinned and Recents, then Status and Settings. Back out of a screen it opened returns to it.
- **Module home.** The same order on every module: **Now** (one glow card), **Needs you** (only when something waits), **This week** (dots), then the rest.
- **The deck.** One card at a time, with pips under the header. Each card is a kicker, a headline, the words and the foot. Writing happens in one sheet (`DeckWritingSheet`) with the mic as its largest control. A question the book asks is not also a card.
- **Chat.** Flat and neutral. Objects in it are the only color. The composer is a pill that grows while typing and shrinks back on send.

## Space

One scale, `HXSpace`. A literal is for a measured optical fix only.

| Token | pt | Use |
|---|---|---|
| `xxs` | 2 | A title and the line under it |
| `xs` | 4 | An icon and its label, chips in a row |
| `sm` | 8 | Lines in a block, controls side by side |
| `md` | 12 | Rows in a card, a kicker and its headline |
| `lg` | 16 | The screen gutter, between blocks, a neutral card's inset |
| `xl` | 24 | A full-screen glow card's inset, between sections |
| `xxl` | 32 | Above the first block of a quiet screen |

The gutter is 16 pt, and 26 pt on a page of the book. A neutral card's inset is 16 pt; a glow card that fills the screen, 24. Rows are 52 pt with an icon or two lines, 44 pt with one. Touch targets are never under 44 pt.

## Shape

One radius scale, `HXRadius`, always `.continuous`. Chips are capsules. The composer keeps its own geometry (`ChatComposerMetrics`).

| Token | pt | Use |
|---|---|---|
| `xs` | 6 | Inline code, thumbnails, log icon tiles |
| `sm` | 10 | Rows, attachment tiles, buttons, drawer icon tiles |
| `md` | 14 | Inset blocks, choice buttons, Home's tiles |
| `lg` | 18 | Section cards, action cards (approval overlay, Bot request card) |
| `xl` | 28 | Glow cards (Brief cards, Goal hero) |

## Elevation

`.hxShadow(_:)`: `paper` for glow cards, `stacked` for deck cards behind the top one, `float` for the composer and floating glass, `modal` for a card over a dimmed screen. Everything inline in chat is flat, and so is a page of the book.

## Type

One voice, three faces, all Dynamic Type through `AppFont`. The book's sizes are in § Who is speaking.

- **Display: SF Pro Rounded**, semibold: titles, headlines, questions.
- **Body: SF Pro**: everything read at length, controls, metadata.
- **Saved words: New York** (`AppFont.serif`): only words he wrote or saved.

No `.system(size:)` on text; a symbol inside a fixed-size control is the one exception.

**Roles.** Use the role, not a size; `.hxText(_:)` applies one.

| Role | Font |
|---|---|
| Screen title | `AppFont.display(.headline)` |
| Card headline | `AppFont.display(.title3)`; `.title2` on a hero and a Brief card |
| Section header | `AppFont.display(.subheadline)` |
| Row title | `AppFont.body()`; `.subheadline(.semibold)` in a dense card |
| Row detail, metadata | `AppFont.subheadline()` or `.footnote()` in `.hxSecondary` |
| A sentence to read | `AppFont.body()`, never footnote |
| Kicker | `AppFont.caption(.semibold)`; `.footnote(.semibold)` on a Brief card |
| Chip, trailing note | `AppFont.caption(.medium)` |
| Button | `AppFont.body(.semibold)` |

A card's headline wears the card's hue while it is short, and `hxTextPrimary` past about two lines. His own answer is always `hxTextPrimary`.

## Controls

All in `Config/HermexControls.swift`. A screen never builds its own button capsule.

- **Buttons** (`HXButtonStyle`): `.hxPrimary`, `.hxSecondary`, `.hxDestructive`; 50 pt when `.large`, 40 pt otherwise with room around it. One primary per surface. A quiet action is plain text in the tint.
- **Press** (`HXPressStyle`): every other tappable thing uses `.hxPress(.row)`, `.card`, `.capsule` or `.icon`, never `.buttonStyle(.plain)`.
- **Choices** are `ChoiceButton`; **chips** `HXChip`, or `HXFilterChip` when they can be chosen; **rows** `HXRow`; **search** `HXSearchField`.
- **Header** (`.hxNavigationTitle`): a glass circle on the left, a centered title, at most two glass actions on the right. A page of the book has no header.
- **Section header** (`HXSectionHeader`): sentence case, at the edge of the card it heads.
- **Sheets.** Cancel leads; Done or Save trails. One that only shows has a close mark.
- **Icons.** One symbol per job: close `xmark`, more `ellipsis`, forward `chevron.right`, done `checkmark`, warning `exclamationmark.triangle.fill`, retry `arrow.clockwise`, edit `pencil`, compose `square.and.pencil`, send `arrow.up`, mic `mic.fill`. Outline by default.

## States

- **Loading.** Cache first, then the network in place. Only a cold open shows a placeholder, shaped like what will arrive (`.hxLoadSwap(phase)`). A spinner is for a control that is busy, never a screen.
- **Empty** (`HXEmptyState`). One line saying what would be here and the one action that fills it. A zero invites; it never reports.
- **Failed** (`HXFailedView`). What couldn't load, why, and **Try again**. In the book, a page that couldn't load still turns, and its words are kept until they can be sent.
- **Working** (`HXWorkingMark`). Atlas's three stars, beside the elapsed time in chat.

## Motion

All motion comes from `HXMotion`, chosen by what is moving, never by screen. No view builds its own curve. The curves, the few things allowed to loop, and loading are in [motion.md](docs/design/motion.md).

- **Four jobs:** answer a touch, connect a thing to where it came from, keep the place while content changes, and show life at a few named moments.
- **Reduce Motion.** Every curve takes `reduceMotion`. Movement becomes a snap or a fade, never a shorter ease.
- **Haptics** go through `.hxSensoryFeedback`. A success plays when the server takes the write, never on the tap. The live workout's three, and how a finished lift lands before its card folds, are in motion.md.
- **Nothing loops or repaints continuously**, except the cases listed in motion.md. A new one needs a reason there.

### Light

On cards and saved words, Atlas shows it is thinking with light: an event that plays once, as points and never lines, in the paper of the thing it belongs to, leaving from the card's mark. In the book, light is only the sun, the moon, windows and lanterns. What plays when is in [motion.md](docs/design/motion.md).

## Accessibility

- A row that cannot fit at large text sizes stacks. It never truncates what he came for. On a page of the book, the picture gives way to the words.
- Text clears 4.5:1 everywhere (`DesignSystemTests`), and a mark that carries meaning 3:1.
- Marks have a VoiceOver value in words ("3 of 5 this week"). A picture has one sentence: the weather, the hour and what is new in it. The hours are one adjustable control.
- Anything done by dragging can also be done by tapping.

## Keeping to it

`scripts/check-design-drift` blocks new drift in the commit hook, `ObjectKeyTests` asserts the object key, and [design-review.md](docs/agents/design-review.md) is the review to run before committing UI work. A new picture for the book also needs the owner's eye.

## Components

Every built screen and component has an entry in [components.md](docs/design/components.md).

## Decisions and exceptions

In [decisions.md](docs/design/decisions.md).
