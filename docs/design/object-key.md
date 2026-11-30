# The object key

Which paper each kind of thing wears. The system is in [DESIGN.md](../../DESIGN.md); the papers table is there. `HermesMobileTests/ObjectKeyTests.swift` asserts this file's table. Add a new kind of object here, in `Config/HermexStyle.swift` and in `ObjectKeyTests` in the same change.

## The object key

Named in `Config/HermexStyle.swift`. Every tool step wears `.tool` (`HermexPaper.forTool(_:)`).

| Object | Name | Paper |
|---|---|---|
| Approval, clarification, anything waiting on the user | `.request` | `opener` |
| Anything from the Brain: a wiki page, journal day, article, highlight, quote, video or library item, as a page, a review bite, a `brain://` citation, or a Daily Brief card (Quote, Book highlight, From your wiki / reading / notes, Video, A year ago, Your journal, Library) | `.knowledge` | `wiki` |
| A call memory: a node in the call's constellation and its chip under the cloud (journal day, wiki page, person, note, article, book highlight) | `VoiceCallSourceKind.paper` | `wiki` for a journal day, wiki page, article and book highlight (the Brain's), `advisor` for a person, `notes` for a loose note (the file paper) |
| A filed page: a chip in a reply's filing receipt or in the receipt after a call (person, journal day, wiki page, letter, story, note) | `FiledPageKind.paper` | `advisor` (person, letter), `wiki` (journal day, wiki page), `orchid` (a story wears Prep's), `notes` (a loose note, the file paper) |
| Interview prep: its drawer and Brain home rows, and every Prep card and screen (readiness card, path, runs, stories, mocks, gaps, the tutor) | `.prep` | `orchid` |
| Brain review bite: idea or takeaway, quote, book highlight | `BrainBite.paper` | `wiki`, every kind (the Brain's); the kicker and symbol name the kind |
| Inside the Brain, a page of each kind: wiki, person, journal day, article, highlight, letter to his daughter, photo story (`memories/`, with its photo under the title; a story row on a person's timeline) | `BrainModuleID.paper` | `wiki` for wiki, journal, articles, highlights and photo stories (`.knowledge`; a story lives in the Brain, like the shelf's Memories); `advisor` for a person and for letters (a letter is to a person) |
| The shelf for his writing, in the Brain: a letter in the Letters book, a take on an idea in My takes, a memory in Memories; and their three Brain home rows | `BrainShelfKind.paper` | `advisor` for Letters, `wiki` for My takes and Memories (they live in the Brain) |
| The Daily Brief's "From your people" card (a week source from the CRM) | `DeckPalette.people` | `advisor` (`BrainModuleID.people.paper`: a person wears one paper in the Brief and the Brain) |
| The People list's "Due for a catch-up" rows: the time since last seen | `HermexPaper.opener` | `opener` (the trailing "4 mo" in the glow; other rows' times stay `meta`) |
| On a person page: Catch up, the rhythm strip, a timeline row's tile and its open card, and a journal day in it | `BrainModuleID.people.paper`; a journal day on its own `BrainModuleID.journal.paper` | `advisor` (Catch up and an opened note as glow cards, seen months as `advisor` glow dots, unseen ones `hxSeparator`); `wiki` for a journal day (the Brain's); the name in a journal snippet is marked in `advisor` |
| A file as an object: attachments, changed-file and browser rows, a loose note | `.file` | `notes` |
| The Memory and Skills screens and their Settings rows | `.recall` | `advisor` |
| Every tool step in chat and on a call (file, web, memory, skill, shell, code, delegation): Atlas's own machinery, so one paper; the chip's symbol and label say what ran. Chat source badges | `.tool` | `plain` |
| Goal | the goal's own paper (`GoalPaper`) | any but `opener`: amber means waiting on you, so no goal wears it, and a goal file's `color: opener` wears `reading` |
| The Daily Brief's Dad card (a letter to his daughter: the countdown, then her age, over the prompt) | `DeckPalette.letter` | `advisor` (the Dad advisor's paper, with a heart mark instead of the check-in's bubble) |
| The Daily Brief's Looking back card (a story, a friend, a time of his life, or something to let go; the subject in its kind label) | `DeckPalette.lookingBack` | `dusk` (reflection: with Looking ahead and the reviews) |
| The Daily Brief's Looking ahead card (who he's becoming, or a message to future him with "Comes back to you in" chips; a message that came back quoted as its thread) | `DeckPalette.lookingAhead` | `dusk` (the chips are controls on the card, so the chosen one fills with the `dusk` glow) |
| The Daily Brief's Tell a story card (a time of his life and his age then, one question, three speaking techniques to pick from, then a minute on the front camera or Write it instead; watched back with a 1–5 dot rating each for words, voice, gestures and energy, and what he noticed; a written telling shows his words in place of the video, with Record it instead and what he noticed, and no ratings). Its recording screen is always dark and wears the card's paper: the ring and stop are its glow | `DeckPalette.story` (`HermexPaper.story`) | `notes` (practice he learns from, kin to Lessons and Feedback) |
| The Sunday review's Keep your best telling card (the week's tellings, each a still that plays, the technique and his four ratings as pips under fixed columns; pick one, what he liked, Keep this one uploads it to the Mac; kept, it says so with Take it off your Mac) | `DeckPalette.story` | `notes`, the story card's own, not the review's `dusk` (a telling is the story card's, as the sleep card stays Body's) |
| The Daily Brief's Mandarin practice card (Tell, Hear it, Tell again: a question from his life, his story retold naturally with its upgrades, the upgrades he used) | `DeckPalette.mandarin` | `mandarin` |
| The Daily Brief's "Atlas asks" cards (open questions from last night's self-review, a short title over one question) | `DeckPalette.dream` | `plain` (Atlas's own system cards, like What changed, with a moon mark) |
| The morning deck's close, the week's habit tracker | `DeckPalette.tracker`; each row `DeckFrontRow.habitPaper` | a neutral summary card; each habit's dots in its own paper (`video` sleep and lifting, both Body's, `mandarin`, `advisor` the letter, `orchid` the job search) |
| The week's question: the morning's This week divider, and the Sunday review's close of it (his answers, Still open / Settled) on its own page | `DeckPalette.section`, `DeckPalette.weekQuestion` | `opener`, as a neutral summary card like the opener |
| A season front's divider in the morning deck (Landing the AI role, Becoming a dad, Body, People, and Also), and the week's divider wearing its front's symbol | `DeckPalette.front(_:)`, `DeckPalette.section(front:)` | `opener`, neutral like the This week divider; each front keeps its own symbol. Its week shows as `DeckDots`: one fixed column per day or pip so every row lines up; numbers are dots, never bars. Yesterday with no check-in yet is a ring with a plus (tap it), never missed |
| A week: weekly review cards (the cover's moment rows, each weekday and line with an `HXChip` naming its value; last week's intention; one value card per value, its fact, question, line and 1–10 score; the intention card's four fields and coach changes; the note to the future), week page, year tiles | `DeckPalette.week` | `dusk` |
| A week: the weekly review v4, in the monthly's format (`WeeklyWrappedCards.swift` plus the monthly cards). Steer-first: the cover's days (one row each, a value chip in `dusk` naming its value, a star to mark what mattered; a letter sealed a year ago opens on the cover), Did it hold (Held / Partly / Didn't, then what got in the way), the week in numbers (habit dots M–S, counts, then sleep), five value cards with the 1–10 under the title (Cared for my body then carries the week as Body home draws it, `ReviewBodyWeek`: "Your week", the Lifted, Ran, Walked and Yoga day dots, then under a hairline the active-minute pips, with "Enough for this week" trailing when it was; all in the card's paper, as the week stood when the review was built, with no today mark since the card is read on later days too), proud and challenged with the answer under the title, the thread this week (its answers folded under the questions they answered, as the idea card's parts fold), Baki's training card (headline, then the week's lifting as `MonthNumberTiles`: Lifted against last week and Time, and under "Went up" a tile per lift that went up; then his one line and any proposals; the days trained and active minutes stay on Cared for my body), the week question's take (only the answers that speak to it, folded under their days), next week's intention as Atlas proposes it (Use this, or tap a line), a letter to next year that seals with the week, and a close ring of 52 weeks. Each number, quote and coach appears once | `DeckPalette.month(_:)` | as the month: `dusk` on every card and value chip; the letter `advisor` |
| A month: the monthly review (`MonthlyReview*.swift`, `DeckPalette.month`). The cover, weeks arc, dots, and close (the year as a ring of twelve months) wear `dusk`; every dot calendar on the dots card uses the card's one paper. Every other card wears `dusk` too (reflection questions, the insight on his own words, each value; the Body value card carries the month, `ReviewBodyMonth`: "Weeks with enough", a `BodySetPip` per week, filled when it had two lifting days and its active minutes, a glow ring when it ended without, a ring in the paper's `edge` for the week still running or ahead, then under a hairline a dot calendar each for Lifted, Ran, Walked and Yoga, drawn like the dots card's, in the card's paper), except sleep, `video` (Body's, the Sleep card's), and letters, `advisor` (the Dad card's). Numbers count up and dots fill once the card is on top; themes are wash tiles; his words are serif; second-brain quotes are serif italic on a wash with the book and author | `DeckPalette.month(_:)` | `dusk` on every card and every value chip, whatever color the vault names (a review is one place; the value's name tells them apart); the sleep card `video` (Body's) |
| Money: net worth, accounts, the market card, spending | `.money` | `past` (gold; olive sat too close to the Brain's green) |
| The Sunday review's money card (`WeekMoneyCard`): the week's day-to-day spending against a usual week, the last eight weeks as one line with a dollar gutter, the week and month against their averages, category trends (`HermexSeries` dots), and what was out of the ordinary, each row asking Atlas. Supporting text in `secondaryInk`, the ask bubbles in the card's ink; amounts open hidden behind the eye | `DeckPalette.money` | `past`, Money's, as the sleep card wears Body's; the open card's foot button opens Money |
| Meals: the Daily Brief's "Last night's dinner?" card, the Meals screen, the weekend planner, the recipe book and dish pages. Atlas's proposed recipe fix (on a dish page, and the planner's "waiting" card) is a request: `opener`; the planner's "This time last year" card and Meals' "A year ago this week" stay Meals' paper: last year's dinners are still meals | `.meal` (`DeckPalette.dinner`), `.request` for fixes | `reading` (terracotta; sage sat too close to the Brain's green) |
| Workouts, the runs, walks and yoga Garmin recorded or he logged, lifts, a lift's cue diagram (its muscle and cue marks), coach notes and proposals, Sleep (its Brief card, the Sleep screen and trends, Body's sleep row) | `.training` | `video` |
| Feedback inbox | `.feedback` | `notes` |
| Drawer sections, in order: Daily Brief, People, Brain, Interview prep, Goals, Body, Meals, Money (`DrawerSection`) | `opener`, `BrainModuleID.people.paper`, `.knowledge`, `.prep` (`orchid`, also on its Brain home row), `.goals` (`book`, the one hue free in the drawer; each goal keeps its own `GoalPaper`), `.training`, `.meal` (`reading`), `.money`: each a different hue. The tools (Projects, Tasks, Kanban, Skills, Memory, Usage, Feedback) are not drawer rows: they sit in Settings' Tools card | |

## Shared papers

These papers carry more than one kind. Each group is related (a person, saved thinking, the past, Atlas's own machinery), so a shared hue still reads as kin. A new kind takes a free hue when one is left, else joins its closest kin here.

- `wiki`: everything from the Brain (see the object key).
- `advisor`: the advisor's Check-in, Letter to her and letters in the Brain (the module and the shelf's Letters book), a person (People pages, Catch up, From your people), the Memory and Skills screens, Energy and mood.
- `book`: the Goals drawer row.
- `notes`: Lessons, files as objects, the Feedback inbox, the Brief's Tell a story card.
- `orchid`: Interview prep, the Daily Ask and the Brief's search card.
- `video`: Body, Sleep.
- `dusk` also carries Looking back and Theme.
- `past`: Money.
- `plain`: Follow-ups, Atlas asks, What changed, Recap, every tool step.
- `opener`: requests waiting on you, the Brief opener and its dividers, People rows due for a catch-up.
- `dusk`: the weekly and monthly review frames, Looking ahead.

Add a new kind of object here and in the code together. A failed tool step keeps its color and adds an `hxDanger` mark; the color never turns red.

## Spending categories (`HermexSeries`, `Config/HermexColors.swift`)

Spending's charts color data, not objects, so the categories have their own set outside the papers: the share ring (no legend: the group rows under it carry the names and shares), the dot on every category, charge, place and Worth a look row, and the Needs a group pips (`rest`, one per unplaced merchant). A category keeps its color in every month and in the year, and the ring keeps their order, so a slice never moves or repaints when the month changes. There is no blue, so a slice never reads as a control, and amounts beside a dot stay in `hxTextPrimary`, money in included (its "+" and a semibold weight mark it, since `hxSuccess` sits too close to Food & drink). A group's row reads against its usual by shape, not hue: under the amount an `arrow.up` or `arrow.down` with the gap ("↑ $158"), or "= usual", all in secondary text (`.hxSecondary`; Money's gold is too close to `hxWarning` to tint the over rows), spoken "158 dollars more than usual"; the name carries only its share under it. The order passed a colorblind check (adjacent pairs, the ring's wrap included) in both appearances. Groups without their own color (loans, fees and interest, fun, travel, cash, other) share `rest` and fold into one "Everything else" slice.

| Key | Category | Light | Dark |
|---|---|---|---|
| `home` | Rent & utilities | `#EB6834` | `#D95926` |
| `food` | Food & drink | `#1BAF7A` | `#199E70` |
| `shopping` | Shopping | `#EDA100` | `#C98500` |
| `transport` | Getting around | `#E87BA4` | `#D55181` |
| `subscriptions` | Subscriptions | `#008300` | `#008300` |
| `health` | Health & insurance | `#6250D6` | `#9085E9` |
| `rest` | Everything else | `#8B919C` | `#6E7681` |

Money's own lines (the pace line, Spent on the year chart, the end dot) stay in Money's glow (`past`), with usual and money in drawn quieter in `hxTextSecondary`. A month the log only partly covers is dashed or hollow. The pace chart's height is fitted to its two lines (`MoneySpendingCopy.paceDomain`: from just under the lower, never below zero, to a quarter over the higher, room for the end dot's amount, which sits on the card's fill so the usual's dots pass behind it), so the gap to the usual reads. The share ring's middle names the whole slice (two lines, shrinking to fit, capped at xLarge text since the ring is a fixed size).

