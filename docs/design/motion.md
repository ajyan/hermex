# Motion and light in detail

The curves, the exceptions to "nothing loops", and what each kind of light does. The rules are in [DESIGN.md](../../DESIGN.md) § Motion and § Light; read this when you add or change movement. How the book moves is in DESIGN.md § The book, How it moves.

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
| `turn` | timing curve (0.3, 0.4, 0.7, 0.85), 0.42 s for a whole turn, less for what is left, at least 0.18 s. It doesn't slow at the end, because the paper is leaving the screen | The rest of a book page's turn when he lets go, or all of it for a button |
| `arrive` | linear 1.2 s | A page of the book arriving. `BookEntrance` shapes each part of it |
| `daylight` | linear 0.7 s | The light coming up on the book's opening page (`BookVeil`) |
| `landed` | linear 1.6 s | What stirs once as a page lands: fireflies, a flash (`BookLanding`) |
| `drift` | easeOut 0.9 s | The book's sun, and the light with it, going back to now 1.6 s after he lets the hours go |
| `breathe` | easeOut 1.6 s, repeating | Atlas at work (`HXWorkingMark`), the only repeating curve; each of the mark's three stars starts a third of the clock after the last |
| `wake` | easeOut 1.1 s | One shell of light crossing a card's stars (`.hxWake`): a card coming on top, a card opening |
| `spark` | smooth 0.4 s | A point of light crossing from one thing to another (`HXSparkFlight`), or hopping between the fan's marks |

A page of the book bends like paper under his finger, both ways, and is still when the finger is (`BookPageTurn`). It is one picture of the page, taken as the turn begins, in thirteen upright strips that curl from the outer edge, with one soft shade along the fold, a shadow on the page beneath that is darkest beside the leaf's edge and gone a quarter of the page on, and plain paper on the back, muted at night. The leaf's edge goes with the finger, and the shadow is gone as the leaf is, so a turn is over when the paper leaves the screen and the next tap is the new page's. Letting go past 30%, or with a flick, finishes the turn on `turn`; otherwise it falls back on the same curve. A touch past the menu's edge catches it on its way, and a second flick the same way lands it and turns the next page. Buttons, VoiceOver and the arrow keys play the same turn. The first and the last page only give a little. Under Reduce Motion nothing follows the finger and the pages crossfade, as they do when no picture can be taken. A turn starts to move only once its first frame is on screen (`BookPager.turnIsDrawn`): SwiftUI may drop an animation that begins in the same pass as what it moves, and then the page jumps. `BookTurnLog` counts jumps and refused pictures, in numbers only.

Each page of the book then arrives in its own way (`BookEntrance`), from something in its picture, once a day and only after the turn has landed. It never holds up a tap or a word. A turn that begins meanwhile holds it where it is; if the page falls back, it goes on from there. Whenever a page lands, its air stirs once and settles in under two seconds (`BookArrival.stirsAir`), not on a hard morning. Under the opening page's dark it keeps its pace until the light is up (`airHolds`), so that he sees it settle. What else stirs on a landing, the fireflies and a storm's one flash, plays on `landed` and ends where it began (`BookLanding`). A turn holds that too, and it goes on if the page falls back.

The book opens with its picture there, not fading in: the light coming up is its entrance. An entrance starts once the page’s picture has been drawn and three frames in a row were on time (`BookFrames`), and `arrive`, `daylight` and `landed` count only the time that was shown (`HXSteady`), so a busy moment makes one longer, never makes it jump. A later forecast, and a page outside the book, fade in on `panel`.

| Page | What plays, on `arrive` (the opening page's on `daylight`) |
|---|---|
| Opening | The light comes up over the picture |
| One line | The sun or the moon comes out: its glow first, then its face |
| Question | The lanterns of his earlier days light one after another |
| The two of them | Their footprints come up the path in a run of steps that starts and ends slowly; without snow, the porch light comes on and their boots are set down by the door one after another. Plays once he has written |
| Letter | The mobile over the crib stirs, swings over and back and comes to rest, its stars a moment behind the bar. When a letter was just written its keepsake lands instead, on `pop`, and the mobile hangs still |
| Last | Today's lantern is lit, with a small warm glow around it that opens and goes, wider at night, once there are words to light it |

On a hard morning only the opening page's light comes up, without the weather; on every other page all is simply there. Under Reduce Motion the entrance is already finished.

When the question's page changes (his answer makes room for the follow-up, a gentler question comes), what goes is gone before what comes shows, and his words slide up on `swap`. Under Reduce Motion the words fade out where they were and in where they are now: `HXMotion.changePlaces` moves them in between, while `hxFadesBetweenPlaces` has them out of sight.

`clarificationToggle` (easeOut 0.22 s, the keyboard's clock) and the transcript's row transitions stay chat-only.

**Reduce Motion.** Every curve takes `reduceMotion` and returns `nil`, so the change snaps, never a shorter ease. The one exception is `panel`, which returns `HXMotion.crossfade` (easeInOut 0.2 s), because a surface appearing must still read as a change. The deck uses the same crossfade to turn a page instead of flying a card, and its fan opens and closes without moving. No light plays (§ Light): a wake, a spark and the swipe's gathering light are skipped, and what they would have lit is simply there. Movement transitions (`bottomOverlayTransition`, `disclosureTransition`) become a plain fade, and `replaceTransition` (one piece of content replacing another in place: a card's front and back, a question and its answer) is a blur crossfade that becomes a plain fade.

**Loading.** Cache first, then the network in place: a screen with something saved shows it and refreshes under it, and only a cold open shows a placeholder ([components](components.md), Loading placeholder). The swap from placeholder to content, or to a failure, is `.hxLoadSwap(phase)` on the screen's state switch: one crossfade on `swap`, keyed on which branch shows (loading, loaded, failed), never on the payload, so a refresh that brings new data doesn't fade the screen. A section that arrives late uses it too, keyed on whether the section is there. A change that lands after a server write goes inside an animated transaction keyed on the one value that changed (Meals' Tonight on `tonightLogged`, a day's dot on its state), so a `DeckDot` landing or a `numericText` roll actually plays; a `contentTransition` with no transaction does nothing.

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
