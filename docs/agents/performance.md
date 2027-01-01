# Performance — agent notes

"Performance without compromise" is a product pillar (`AGENTS.md`). This page
lists the rules the code keeps today and what catches a change that breaks
each one. Numbers live in the code: the table names the symbol that holds a
limit, so read the value there.

## Invariants

| Invariant | Lives in | Guard |
|---|---|---|
| Settled transcript rows skip re-evaluation while a reply streams: live-stream inputs reach only the anchor or streaming row, and rows compare by value | `ChatTranscriptView.transcriptScrollContent`, `.equatable()` on each `ChatTranscriptMessageBlock`, `ChatTranscriptMessageBlock.==` | `ChatTranscriptRenderBudgetTests` (zero settled-row body evaluations across text-only reveal ticks, counted by `RenderProbe`; local only, since PR CI skips it until #1516); `ChatTranscriptEnvironmentStabilityTests` (environment closures don't invalidate skipped rows) |
| A text-only stream tick doesn't re-derive transcript structure: it patches the reply's row, and the chat reuses its turn folds and end-of-turn rows until `transcriptStructureRevision` or another memo input changes (#1417). Reasoning, a first visible reply, and every non-text change take the full path | `ChatViewModel.replaceStreamingReply(at:with:)`, `ChatViewModel.transcriptStructureRevision`, `TranscriptStructureMemo` | `ChatViewModelStreamingPaceTests` (`testTextOnlyTicksPatchTheReplyWithoutReDerivingTheTranscript`, `testATickThatCompletesInTextReasoningReDerivesTheTranscript`). The memo's inputs are review only. |
| A settled reply's selection host rebuilds its hosted graph only when its text, declared inputs, or the compared environment change; environment values published over the transcript are stable references, not per-pass closures | `ResponseTextSelection`, `ResponseSelectionEnvironment`; `chatDisclosureToggled`, `transcriptLinks`, `filingReceiptActions(undoingIDs:perform:)` | `ResponseSelectionTests.testSettledReplyRebuildsOnlyWhenItsInputsOrEnvironmentChange`; `ChatTranscriptRenderBudgetTests` (zero `ResponseTextSelection.rebuild` across text-only ticks); `ChatTranscriptEnvironmentStabilityTests` |
| Sending writes only the new prompt to the cache; the window write and trim wait for the settled turn | `CacheStore.cacheMessage`, `ChatViewModel.performChatSend`, `cacheCompletedResponse` | `ChatViewModelSendTests.testSendCachesOnlyThePromptAndLeavesMaintenanceToTheSettledTurn` |
| Transcript media loads only once it scrolls into view, and an admitted load is never cancelled by scrolling away (#1370) | `View.loadsOnceVisible(id:admit:)` on images, MEDIA probes, audio, and link previews | `TranscriptMediaVisibilityTests`, `ResponseSelectionVisibilityTests`. Link previews are gated but untested: `LPMetadataProvider` has no loader seam. |
| The Sessions transcript is an eager `VStack` (#32, #1369: no `LazyVStack`). History arrives in pages, but loaded pages accumulate | `ChatTranscriptView.transcriptScrollContent`; `ChatViewModel.loadOlderMessages` prepends | **None.** The page size is not a cap on rendered rows, and no total-row bound exists. Don't document or assume one. |
| A Bot room opens building only its newest page of events; load earlier, a search jump, and later live events widen the anchored window | `BotRoomTranscriptWindow.pageSize` (`docs/agents/bots.md`) | `BotChatPresentationTests.testWarmRoomBuildsOnlyTheNewestPageOfReplies`, `BotRoomTranscriptWindowTests` |
| Streamed text reveals on a tick, not per token; completion, cancel, error, interim reply, and snapshot flush at once | `ChatViewModel.revealStreamingContentTick()`, `ChatViewModel.flushPendingStreamingContent()` | `ChatViewModelStreamingPaceTests`; `Stream Batch Apply` signpost (`forced=0` / `forced=1`) |
| Only the streaming tail re-parses: settled reply markdown seals into stable chunks, and streaming reasoning keeps a bounded active tail | `StreamingMarkdownBlockSplitter.stableChunkTargetUTF8Count`; `StreamingReasoningTextState.maximumActiveTailCharacterCount` | `StreamingMarkdownBlockSplitterTests` (`testStableChunkThresholdCountsUTF8Bytes`), `StreamingReasoningTextStateTests` (`testLargePrefixStreamReconstructsExactlyAndPreservesStableChunks`); `Markdown Parse` signpost |
| Transcript images: one load per key, decoded off main, capped at `ImagePreviewDownsampler.attachmentMaxPixelSize`, emptied on a memory warning, bounded in bytes and count, keyed by server and session | `TranscriptImageCache` (limits are literals in its `init`) | `TranscriptImageCacheTests` (single flight, memory warning, pixel cap). The byte and count limits are not asserted. |
| The diff canvas draws only the rows in the viewport plus a four-row overscan; rows are never views | `ReviewDiffCanvasView`, `ReviewDiffCanvasView+Drawing` | Partial: `ReviewDiffCanvasViewTests.testDrawnColumnsGrowPastZeroWidthCharactersAndAreMeasuredOncePerRow` guards width measurement, not viewport-only drawing; `reviewDiffSignposter` intervals `Draw`, `RebuildLayout`, `HighlightDiffRows` |
| SwiftData reads of the newest cached messages are fetch-limited | `CacheStore.cachedMessages(serverURL:sessionID:in:limit:)` | `Cache Read` / `Cache Write` signposts (`rows=`). `CacheStoreTests` covers correctness, not the limit. |
| Live frames held during a Hermes attach are bounded, matching the host's per-session replay ring | `HermesConversation.heldFrameLimit` | `HermesConversationTests` (the flood test past `heldFrameLimit`) |
| Signposts carry static names and integer metadata only | `PerformanceSignposts.swift` header | Review only |
| Debug instruments compile out of Release | `HitchMeter` (`#if DEBUG`), `RenderProbe` (Release `hit` is an empty inlined stub) | `HitchMeterTests` covers the hitch math only; the Release compile-out is review only |
| A cue diagram redraws only while its three reps play, then rests with its timeline paused; the equal frames of a hold aren't drawn again | `CueDiagramPlayback`, `CueDiagramView`, `CueDiagramCanvas.==` | `CueDiagramPlaybackTests` (three reps, then the start pose; Reduce Motion never plays). The paused timeline and the skipped hold frames are review only. |
| The book's world draws only when its light, weather, land or lanterns change; touching the page redraws only the falling air, which stops within 2 s. Its pictures are decoded off main and freed with the last page that holds them | `BookWorldView` (`BookStillView.==`), `BookAirView.isPaused`, `BookArt.pictures` | `BookLightTests` (`testSkyRestsWhenNotStirring`, `testAirSettlesWithinTwoSeconds`), `BookArtTests.testPicturesAreKeptOnlyWhileSomeoneHoldsThem`. The tests cover the rule for pausing; that the falling air's timeline really stands still at rest, and that the still picture skips its frames, is review only. |
| A turning book page moves one picture in thirteen layers. The live pages aren't evaluated while it moves, and the picture, the layers and the animation are gone when it lands. An entrance redraws only its own part, for 1.2 s, once a day. What stirs on a landing (fireflies, a flash) redraws only itself, for 1.6 s, and a turn stops both | `BookTurnLayer` (the only reader of `BookPager.progress` in a bending turn), `BookPager.show`, `BookLeafView.clear`, `BookArriving`, `BookLanding` | `BookTurnTests` (`testNothingIsLeftOfATurnThatLanded`, `testThePictureIsFreedAsTheTurnEnds`), `BookEntranceTests` (`testAnEntranceDrawsUntilItIsDoneAndThenNoMore`, `testATurnHoldsWhatStirsOnALanding`). That the pages aren't evaluated meanwhile is review only. |
| The book's pictures decode one at a time on `BookArt.decoder`, never on Swift's own threads: a HEIC decode blocks its thread while the system's decoder waits for more, so a room's worth at once locked up and nothing loaded | `BookArt.image(_:)`, which also shares a load under way | `BookArtTests.testEveryPictureLoadsWhenAllAreAskedForAtOnce` |
| The book's first picture is there with its first frame: at launch only the half (day or night) that the hour needs is decoded, in the kept forecast's land, and only when the app opens on the book. With the book off nothing is decoded | `BookStart.launch`, `BookLook`, `BookPictures.has` | `BookArtTests` (`testTheHalfAnHourNeedsComesAlone`, `testNothingIsDecodedAtLaunchUnlessTheBookOpens`), `BookWeatherTests.testWhatWasKeptIsThereFromTheFirstFrame`. The time itself is review only. |
| A card's light draws only while it plays: at rest the wake's view is empty and no spark is in the tree | `HXWakeLight` and `HXStarRing` (each a counter of events, empty at a whole number), `HXSparkFlight`, `CardDeal.gathering` | `HermexLightTests` (no brightness before a wake starts or after it ends; no gathering at rest, at release, or with no card to come) |
| No continuously repainting animation; every animation respects Reduce Motion | `AGENTS.md` § Taste | Review only. `repeatForever` has one use in `HermesMobile/`: `HXMotion.breathe` (`HXWorkingMark`, DESIGN.md § Motion). |

## Guards

A guard is a test class that fails when the invariant breaks, or a signpost
that makes the cost visible in Instruments. A signpost shows a regression; only
a test stops one. Put a new budget (a render count, a request count, a row
limit) in a test so a regression fails locally, and add its row here.

"None" and "review only" are deliberate: they mark the gaps. Today those are
the eager transcript's total row count, the image cache's byte and count
limits, viewport-only diff drawing, the cache fetch limit, link-preview
gating, signpost privacy, the Release compile-out, and animations.

## How to measure

- Time Release builds (Product → Profile). Debug is fine for counts, such as
  `RenderProbe` totals or request counts.
- Report a median of three or more runs. Interleave the builds you compare on
  one simulator from the same base, so warmup and network drift favor neither.
- Signpost names, metadata, and the `xctrace` record and export commands live
  in `DEVELOPMENT.md` § Launch arguments and profiling; reading `RenderProbe`
  by hand is under § Counting transcript renders there.

## Before you change the transcript

1. Make every new `ChatTranscriptMessageBlock` input `Equatable` and add it to
   `==`. A closure may stay out of `==` only if it is a pure function of values
   that are compared.
2. Pass a value to every row only if a stream tick doesn't change it. Scope live
   values to the anchor or streaming row, as `transcriptScrollContent` does.
3. Load new media or network content in a row through `loadsOnceVisible(id:admit:)`,
   never at mount.
4. Give turn folds or end-of-turn rows a new input only through
   `TranscriptStructureMemo.Inputs`. If reply text starts to affect transcript
   structure, exclude that case from `ChatViewModel.textOnlyTranscriptRow`.

Then run `ChatTranscriptRenderBudgetTests` and
`ChatTranscriptEnvironmentStabilityTests`.
