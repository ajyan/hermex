# Multi-server state isolation

Which app state is **per-server** versus intentionally **global**, where each
lives, and which tests guard the isolation. Almost all isolation holds by
construction through the server-keyed view tree and cache keys described below;
"Clear Offline Cache" is explicitly scoped to the active server.

## How a server switch works (the mechanism most isolation relies on)

`ContentView` keys the logged-in subtree on the active server URL:

```swift
case .loggedIn(let server):
    SessionListView(authManager: authManager, server: server, …)
        .id(server)   // ContentView.swift
```

A Hermes server (#899) is routed by its kind first: `HermesServerHome` (the Bots
inbox) while signed in, its own sign-in form while signed out, each keyed by
`.id(server)` the same way.

`AuthManager.State.loggedIn(server: URL)` carries the active server's normalized
URL. Switching servers stays in `.loggedIn` but changes the URL, so `.id(server)`
**tears down and rebuilds the entire session/chat/settings stack** against the
new server. Every view passes that same `server: URL` down to its view model and
to `CacheStore`. Two consequences:

- All transient, view-local selection state (`@State` for selected session,
  project filter, composer pickers, etc.) is destroyed on switch — it **cannot**
  carry between servers.
- Every cache read/write is parameterised by the active `server` URL.

## Per-server state

| State | Server kinds | Where it lives | How it's scoped |
| --- | --- | --- | --- |
| Push notification preferences | webui (Hermes: #706) | Server-scoped shared Keychain pairing (`PushPairing.preferences`) | Replies, subagent mute, and previews apply to this device for that server. Every relay registration sends its confirmed choices, including after token rotation. Settings → Interaction → Notifications separates these from the global local-alert and Live Activity excerpt preferences. |
| Auth cookies | webui | `WebUICookieJar`: one in-memory jar for every webui server, mirrored to one Keychain item (`webui_cookies`, this device only) | Cleared/queried per active server URL (#16); a clear is mirrored, so sign-out and server removal drop the saved copy too. Never in `HTTPCookieStorage.shared`, which persists to backed-up `Library/Cookies`; the first launch after the move migrates and empties it. Same-host/different-port servers still share the jar — documented #16 limitation. |
| Custom request headers | webui | Keychain, per-server-scoped keys (#16) | `CustomHeaderStore` is hydrated for the active server; SSE + requests source headers from the active store. |
| Display name / initials / **Header Logo Color** | both | `ServerAccount` in the Keychain registry blob (`Models/ServerAccount.swift`) | Per-server. The **active** server's identity is mirrored into the global `@AppStorage` keys (`SessionIdentitySettings.*`, `HeaderLogoColor.storageKey`) by `ServerRegistry.mirrorIdentityToDefaults`, on activate / set-active / identity-edit / remove — **never on first insert**, so first-run/single-server behavior is unchanged. Consumers (session-list avatar, header logo tint, New Chat / Send primary-action tint) read the mirrored global keys and therefore follow the active server automatically. |
| Offline session/message cache | webui | SwiftData (`CachedSession`, `CachedMessage`) | Keyed by `serverURLString` (the active server URL's `absoluteString`) on the unique `cacheKey` and on every read/write predicate. See below. |
| Brain offline cache | webui | SwiftData (`CachedBrainEntry`, `Persistence/BrainCache.swift`) | Keyed by server URL: the unique `cacheKey` is `<server absoluteString>|<kind>|<id>` and every read and write goes through it, so one server's Brain modules, lists and pages never show under another. The 500-entry LRU cap (`BrainCache.maxEntries`) is shared by all servers: eviction drops the least recently used rows whichever server they belong to, which can cost a cached copy but never exposes one. `CacheStore.clearCache(for:in:)` (Settings "Clear Offline Cache" and server removal) also clears that server's Brain entries via `BrainCache.clear(server:in:)`. Tested in `BrainCacheTests`. |
| Session unread marks | webui | UserDefaults (`SessionUnreadStore`) | Per-server dictionary under `session-inbox-seen.<server absoluteString>`, with session IDs as keys and server `lastMessageAt` timestamps as values. A successful list load seeds new rows and prunes absent sessions; sign-out or server removal drops that server's dictionary. |
| Default model / profile | webui | Server defaults are not persisted locally; unfinished new-chat choices can be | Settings re-fetches defaults from the **active** server. A non-empty new-chat draft may also retain that server's effective composer choices in `ChatDraftStore`, keyed by server URL plus `newChat`; removing the server discards those records. Without a saved draft, new sessions use the server's current defaults. |
| Active project / session selection | webui | View-local `@State` only | Not persisted. Destroyed and rebuilt on switch via `.id(server)`. |
| Browsed Kanban Board | webui | UserDefaults, per-server key (`KanbanBoardPreference.key(for:)` = `kanban.selectedBoard|<server absoluteString>`) | Per-server since #259: `KanbanFeatureState` restores the last locally browsed Board on load after validating it against the server's fresh Board list, and drops a stale slug silently. Local browsing never calls the server's switch endpoint. Tested in `KanbanFeatureStateTests` (`testBrowsedBoardIsRestoredForTheSameServerAndIsolatedFromOthers`). |
| "Show CLI sessions" toggle | webui | UserDefaults, per-server key (`SessionRowDisplaySettings.showCliSessionsKey(for:)` = `sessionRow.showCliSessions|<server absoluteString>`) | Per-server since #19: the toggle mirrors the server's own `show_cli_sessions` setting (adopted on Settings load, written back via `POST /api/settings`), so an adopted value on one server cannot leak to another. Reads fall back to the pre-#19 global key as a migration seed, then to shown-by-default. Tested in `CliSessionsSyncModelTests`. |
| Daily Deck (personal fork) | webui | UserDefaults (`DailyDeckStore`) | Per-server keys `dailyDeck.<name>|<server absoluteString>`: the brief's workspace path, today's session id (one day kept), and the unsent answers of the last seven decks, plus those held while pages about her are paused (`dailyDeck.held`, until filed; `DeckPauseTests`). Sign-out and server removal drop them. Tested in `DailyDeckTests.testStoreIsPerServerAndRemoveClearsOnlyThatServer`. |
| Book weather (personal fork) | webui | UserDefaults (`BookWeatherModel`) | Per-server key `book.weather|<server absoluteString>`: the last forecast and the rounded place it was for. A cancelled refresh saves nothing. Sign-out and server removal drop it. Tested in `BookWeatherTests.testForecastIsKeptPerServer` and `AuthManagerStateTests.testSignOutAndServerRemovalDropOnlyTheirBookWeather`. |
| Open on the book (personal fork) | webui | UserDefaults (`BookSettings`) | Per-server key `book.opensOnBook|<server absoluteString>`, off until he turns it on in Settings › Book, which nothing else does. Sign-out keeps it; server removal drops it. Tested in `ShellNavigationStateTests.testTheBookSwitchIsPerServerAndOffUntilChosen`, `testTheAppOpensOnTheBookOnlyForOneWhoChoseIt` and `AuthManagerStateTests.testOnlyServerRemovalDropsItsBookSwitch`. |
| Book answers, unfinished words and last book (personal fork) | webui | Files in Application Support (`BookStore`), one folder per server named by a hash of its URL | A day carries which pages have made their entrance (`BookEntranceTests`), whether his answer was heard as a hard one (`BookQuestionTests`), whether he let her letter be (`BookHardDayTests.testNotTodayBelongsToOneServer`), and the answers and revision its own server last confirmed, and only that server's `BookModel` sends it. Signing out ends that sign-in's book: nothing still under way is written down. Sign-out drops the last book and sent days older than a week; server removal drops every sent day. Words put away while pages about her are paused have a file of their own (`putaway.json`, `BookLetterTests.testWordsOnAQuestionThatMayBeAboutHerArePutAway`). Words the server never got stay on the phone, and go if that server is signed in to again. A file that can't be read is set aside, never written over. Tested in `BookStoreTests`, `BookModelTests.testNothingIsWrittenAfterSigningOut` and `AuthManagerStateTests.testSignOutKeepsAWeekOfBookDaysAndRemovalOnlyUnsentWords`. |
| One line a day, and what the Mac has yet to hear of "Open on the book" (personal fork) | webui | UserDefaults (`BookSettings`) | Per-server keys `book.oneLine` and `book.switchToSend`, each with `|<server absoluteString>`. His own choice is always sent. Nothing else is: opening the book, turning its pages or writing in it tells the Mac nothing of the switch. Sign-out keeps them; server removal drops them. Tested in `BookModelTests.testOneLineModeIsPerServer`, `testHisOwnChoiceIsAlwaysSent` and `testUsingTheBookNeverTurnsItOn`. |
| Habit reminders while pages about her are paused (personal fork) | webui | UserDefaults (`HabitHerPause`), key `habits.herPause` | The device has one set of `habits.` reminders, so one value: the server whose pause they last followed, and whether they are cleared, set again from a card without her, or due to come back. Another server's pause starts over, and an unpaused server drops the value. Pausing also takes the delivered ones out of Notification Center. Tested in `DeckPauseTests.testHabitRemindersFollowThePause`, `testPausingTakesDeliveredHabitRemindersToo` and `testHabitRemindersWaitForTheCard`. |
| Ask Atlas widget recents | webui | App-group UserDefaults (`AtlasWidgetRecentsStore`, key `atlasWidget.recents`) | One snapshot, written by the active server's session list after each successful load, holding that server's URL and its two most recent sessions. Each row opens through `webuiSessionURL(server:sessionID:)`, so a tap routes to its own server. Sign-out and server removal drop it only when it belongs to that server. Tested in `AtlasWidgetRecentsTests` (`AtlasWidgetSnapshotsTests.swift`). |
| Goals widget (personal fork) | webui | App-group UserDefaults (`AtlasWidgetGoalsStore`, key `atlasWidget.goals`) | One snapshot of the active server's goal commitments due today, with whether they were read while pages about her were paused (sent back with a check-in), refreshed by `GoalsWidgetSync` on launch, server switch, foreground (at most every 15 minutes), and each Goals home load. A widget check-in runs in the app (`GoalWidgetCheckInIntent` is a `LiveActivityIntent`) and posts only when the snapshot's server is still the active one; otherwise it flags the snapshot. A 404 from `/api/goals` drops it, as do sign-out and server removal for its server. Tested in `GoalsWidgetSyncTests`. |
| Auto-archive (personal fork) | webui | UserDefaults (`AutoArchiveStore`) | Per-server keys `autoArchive.<name>|<server absoluteString>`: the on/off toggle, idle threshold, ask-before-archiving toggle, the learned keep model (`KeepPreferenceModel`, at most 500 decisions) and the chats the user chose to keep. The pass runs once per foreground on the server whose list loaded and archives only through that server's client. Removing the server drops the keys; sign-out keeps them. Tested in `AutoArchivePolicyTests.testStoreKeepsSettingsModelAndKeepMarksPerServer`. |
| Module home last-good answers (personal fork) | webui | In-memory `ModuleHomeCache` (`Persistence/ModuleHomeCache.swift`, process-wide, never on disk) | Keyed by `<server absoluteString>` plus the answer's type: the last home the server answered for Goals, Body (with Hulcher's note for its newest workout), Meals and Status. A module's screen takes only its own server's `Slot`, so it opens drawn and refreshes in place instead of from a placeholder; the drawer's note reads fill the same slot. An answer is handed back only on the calendar day it was saved (Meals also checks the week's own day), a 404 from the module's route drops it, and sign-out and server removal drop every answer for that server (in `AuthManager.advanceAfterRemoving`, after the sign-out's awaits, and in `removeServer` for a server that isn't active). Removal also retires every `Slot` made for that server so far, so a read still in flight when the user signs out saves nothing when it comes back. Each read hands in when it was sent (`Slot.stamp()`), and an answer sent before the one already kept is dropped, so the drawer's slow GET never writes over what a later POST answered. Money keeps nothing here. Tested in `ModuleHomeCacheTests`. |
| Bots inbox section order | both | UserDefaults (`BotSectionOrderStore`) | Per-server and per-Bot-connection key `bot-inbox-section-order.<connection UUID>|<server absoluteString>`, holding the Desktop section ids the user placed from "Reorder Sections…". Never sent to Desktop; removing the Bot connection deletes it. Tested in `BotInboxTests.testPlacedSectionsKeepTheirOrderPerConnectionAndResetReturnsToAToZ`. |
| Chat attachment and linked-image thumbnails | webui | In-memory `TranscriptImageCache` (process-wide `NSCache`, 48 MB / 150 images, emptied on memory warning) | Keyed by `AttachmentImageCacheKey(namespace, path).cacheKey` or `TranscriptMediaImageCacheKey(namespace, reference).cacheKey`, where `namespace` is `server.absoluteString|session`. Each flattened key is `attachment|` or `media|`, then the namespace's UTF-8 length, the namespace, and the path or reference ID, so the two kinds and the namespace boundary can't collide. The cache survives `.id(server)` teardown, so the key—not view identity—is the isolation; it is not cleared on a server switch or sign-out. Callers cannot default to an empty namespace. Tested in `TranscriptMediaParserTests` (`testAttachmentImageCacheKeySeparatesSamePathAcrossServersAndSessions`, `testImageCacheKeySeparatesSameReferenceAcrossSessions`, `testAttachmentAndMediaCacheKeysNeverCollide`). |
| Server kind and release | both | `ServerAccount.kind` and `serverVersion` in the Keychain registry blob | Set when the server is added; a missing or unknown kind reads as webui, and one unreadable entry never drops the list. A webui server and a Hermes server never share a URL (`addServer`, `addHermesServer` and onboarding refuse one already registered). Tested in `ServerRegistryTests`. |
| Hermes server sign-in | Hermes | Keychain, `bot_connection::<Hermes server URL>` | The same `BotConnection` record a webui server keeps for its own Hermes connection, under the Hermes server's own URL, so every Bot store keys by it unchanged. Sign Out deletes it and its Bot data but keeps the server; removing the server deletes only its record and Bot data, never a same-host webui server's cookies, and never calls the relay. A refused login signs out only the active Hermes server, and a webui 401 never does. Tested in `AuthManagerStateTests`. |

### Offline cache keying (`Persistence/CacheStore.swift`)

- `CachedSession.cacheKey = "\(serverURLString)|session|\(sessionID)"`;
  `CachedMessage.cacheKey` additionally includes the message + sort index.
- **Reads** (`cachedSessions`, `cachedMessages`) filter on
  `serverURLString == <active>` (and `sessionID` for messages).
- **Writes** (`cacheSessions`, `cacheSession`, `cacheMessages`) insert with
  `serverURLString` and run their stale-row cleanup under a `serverURLString`-
  scoped `FetchDescriptor`, so re-caching one server **cannot** delete another
  server's rows.
- TTL expiry (a store-side `delete(model:where:)`) and the 5,000-message
  overflow eviction (counted with `fetchCount` first), both run by
  `saveAndTrim`, are intentionally **global** cache-health policies — a shared
  on-device budget across all servers, not a per-server leak.
- All call sites pass the active `server` URL: `SessionListViewModel` and
  `ChatViewModel`.

## Retained draft attachments

Draft content and settings remain keyed by server and context. Their app-owned
attachment copies share a 200 MB device-wide budget, measured from file lengths
on disk rather than optional server upload sizes. New staging reclaims only the
oldest inactive copies needed to fit. Unreferenced copies left by interrupted
saves or cleanup are reclaimed first, excluding live reservations. There is no
age expiry or cleanup UI.
Optional `lastUsedAt` metadata in the version-4 draft document records genuine
use; reading drafts for enumeration does not refresh it. Equal recency uses the
persisted attachment order, then filename, for a stable eviction order.

`ChatDraftStore` serializes admission with persistence and cleanup. It writes
removed references before deleting copies, rechecks live ownership after a
suspending write, and remeasures after deletion. A shared copy takes its newest
reference's recency and survives while any reference is protected. Composer and
operation leases protect open windows, restores, uploads, queued and in-flight
sends. A protected-only budget refuses new staging through the attachment error
path. Retained restores and standalone voice uploads do not consume new space.

Webui staging keeps the 20 MB file limit and admits at most 10 attachments,
including concurrent reservations and retained records awaiting restore. Bot
attachments use the same disk budget and protection, while retaining their
existing transport limits (8 files, 25 MB each, 50 MB total). Share-inbox originals
and server uploads are outside this store and are never eviction targets.

## Global (intentionally shared) state

These are app-wide preferences, stored as plain `@AppStorage` (see the block at
the top of `Features/Settings/SettingsView.swift`). They are deliberately **not**
per-server:

- App theme (`AppTheme`)
- Haptics (`AppHaptics`)
- Response-completion notifications + permission flag (`ResponseCompletionNotifications`). Local alerts cover runs that complete or fail (never stopped ones). Each carries a hash of its server, so a tap only opens its own server's chat, and an alert whose server was removed opens nothing. A server with a stored push pairing suppresses local alerts on both chat run end and cold-launch reconciliation; disabling its pairing restores this global preference without affecting other servers.
- One-time notification offer flag (`NotificationOffer.hasOfferedKey`): asked once per install after the first run started from the phone, whichever server it ran on (#863). #769's offer after the first Hermes connection shares it. The offer reads only the active server's pairing and saved Hermes connection.
- Live Activity response-excerpt privacy (`AgentRunLiveActivityPrivacy`)
- Session-row display toggles (`SessionRowDisplaySettings`: message count, workspace, cron — the CLI toggle moved to per-server storage in #19, see the per-server table above)
- Sidebar disclosure state (`sessionSidebar.profilesAreExpanded` / `projectsAreExpanded`)
- Chat transcript display toggles (`ChatTranscriptDisplaySettings`: thinking/tool cards, attachment paths, timestamps, code-block wrap)
- Streaming send behavior (`StreamingSendBehavior`)
- Bot quick replies (`BotQuickReplyStore`): the user's own text, the same chips for every server, connection and Profile
- Adaptive Glass preference (`adaptiveGlass.isEnabled`)
- **Primary-action tint *toggle*** (`PrimaryActionTintSettings.isEnabledKey`) — the
  on/off behavior is global; only the *color* it applies (Header Logo Color) is
  per-server.

`APIClient`'s HTTP sessions (`APIClient.sharedSession` and
`sharedPublicMediaSession`) are also process-wide and outlive server switches,
so a newly opened chat reuses warm connections (#688). They hold nothing
server-specific: connections pool per host, auth cookies live in `WebUICookieJar`
(scoped as in the table above; the event streams use it too), custom headers are applied per request, and the
#277 cross-origin redirect guard is a per-task delegate bound to each client's
server. Never invalidate these sessions or give them a session delegate.
`CrossOriginRedirectHeaderTests` covers the sharing and the per-task guard.

"Which server am I on" is surfaced only by the avatar + Settings (+ the #283
long-press menu) — there is no separate on-screen server label.

## Clear-cache behavior (issue #18 change)

"Clear Offline Cache" (Settings → Offline Data) is **scoped to the active
server**: `CacheStore.clearCache(for: server, in:)` deletes only that server's
cached sessions/messages. Other configured servers' offline data and the Hermes
server itself are untouched. The footnote and confirmation copy state this
explicitly, matching the implemented behavior.

Additionally, removing a server (`ServerDetailView`) purges that server's cache
via the same scoped call, so a removed server leaves **no orphaned rows**
(resolves the W2 follow-up deferred from PR #286). This is done in the Settings
view layer (which holds the SwiftData `modelContext`) rather than in
`AuthManager`, to avoid coupling auth to persistence. The purge is best-effort:
because the cache is server-keyed, a leftover row can never surface as another
server's content even if the purge fails.

## Where isolation is tested

| Dimension | Tests |
| --- | --- |
| Session cache read isolation | `CacheStoreTests.testCachedSessionsReturnsOnlyUnexpiredVisibleSessionsForServer` |
| Message cache read isolation (same sessionID, two servers) | `CacheStoreTests.testCachedMessagesAreScopedToTheirServerForTheSameSessionID` |
| Cross-server stale-deletion guard (sessions) | `CacheStoreTests.testCacheSessionsForOneServerDoesNotDeleteAnotherServersStaleSessions` |
| Cross-server stale-deletion guard (messages) | `CacheStoreTests.testCacheMessagesForOneServerDoesNotDeleteAnotherServersMessages` |
| Session unread scoping and removal | `SessionRowAttentionStateTests.testUnreadStoreScopesEqualSessionIDsByServer`, `AuthManagerStateTests.testSignOutAndServerRemovalClearOnlyTheirUnreadMarks` |
| Scoped clear-cache (one server cleared, other intact) | `CacheStoreTests.testClearCacheRemovesOnlyTheGivenServersData` |
| Per-server identity (no re-seed, mirror on activate/set-active/update/remove) | `ServerRegistryTests` (`testActivateDoesNotReseedIdentityWhenServerAlreadyExists`, `testSetActiveMirrorsTheNewActiveIdentityToDefaults`, `testUpdateMirrorsToDefaultsOnlyWhenServerIsActive`, `testReactivatingAnExistingServerMirrorsItsIdentityToDefaults`, `testActivatingANewServerDoesNotMirrorIntoEmptyDefaults`), `AuthManagerStateTests.testUpdateServerIdentityPersistsAndMirrorsTheActiveServer` |
| Per-server browsed Kanban Board | `KanbanFeatureStateTests.testBrowsedBoardIsRestoredForTheSameServerAndIsolatedFromOthers`, `testStaleSavedBoardIsDroppedAndColdStartFallsBackToCurrentBoard` |
| Per-server custom headers | `CustomHeaderInjectionTests` (`testSSEStreamSourcesHeadersFromActiveServerStore`, `testLaunchMigratesLegacyGlobalHeadersToActiveServerScope`), `AuthManagerStateTests` (`testSignOutLeavesOtherServerHeadersAndRegistryIntact`, `testAddServerFailureKeepsActiveServerAndItsHeaders`) |
| Per-server cookies | `AuthManagerStateTests` (`testSignOutClearsOnlyActiveServerCookies`, `testRemoveNonActiveServerClearsOnlyItsCookies`, `testUnauthorizedClearsOnlyActiveServerCookies`) |
| Default model/profile | No persisted state to leak (server-fresh per active server); covered by the switch mechanism + `9.3` Settings tests. |
| Chat thumbnail cache (same path, two servers/sessions; attachment vs. media key) | `TranscriptMediaParserTests` (`testAttachmentImageCacheKeySeparatesSamePathAcrossServersAndSessions`, `testImageCacheKeySeparatesSameReferenceAcrossSessions`, `testAttachmentAndMediaCacheKeysNeverCollide`) |
| Module home last-good answers (one server's home never opens under another; sign-out and removal) | `ModuleHomeCacheTests` (`testOneServersHomeNeverShowsUnderAnother`, `testSignOutOrRemovalDropsOnlyThatServersAnswers`, `testAReadThatComesBackAfterSignOutDoesNotRefillTheServer`), `AuthManagerStateTests.testSignOutAndServerRemovalDropOnlyTheirModuleHomes`, `BodyHomeViewModelTests.testAHomeKeptForOneServerNeverOpensUnderAnother`, `GoalsViewModelsTests.testGoalsKeptForOneServerNeverOpenUnderAnother` |

## Bot connection and drafts

Bot Mode has a separate per-server Keychain connection and ephemeral cookie jar.
`HermesConnections` keeps one shared `HermesConnection` for the active server's saved
connection, keyed by configured server and connection UUID and compared on address,
account, password and headers; another server or a changed configuration retires it,
so its jar, sign-in, gateway socket and late replies never reach another server or
account (`HermesConnectionTests`, `HermesGatewayTests`). Switching, signing out,
removing the server and replacing or removing its Bot credentials or headers retire it
at once, even with a sign-in in flight (`AuthManagerStateTests`, `HermesConnectionTests`).
Its Connection Headers belong to the Hermes connection's own record, never the webui's
`custom_headers::<server>`: it never reads, copies or falls back to the webui's
custom headers (`HermesConnectionTests`).
Its stored `install_id` is only compared with the same record's host, never matched
across configured servers. The connect form offers a webui server's saved Hermes sign-in
to a new Hermes server only at exactly the same parsed address, never by `install_id`;
accepting copies it into the new server's own record with a new UUID and leaves the
webui server's record as it was (`AuthManagerStateTests.testASavedSignInIsOfferedOnlyAtExactlyTheSameAddress`).
Bot drafts use configured server + connection UUID + Profile, independently of
webui session IDs. Recent Bot/room transcript value snapshots stay in a bounded memory cache keyed by
configured server hash + connection UUID + bot/room. New screens can display them
before reconnecting, but never restore runtime identity or action permissions.
The same removal/clear paths invalidate recent snapshots and their writer tokens.
The bounded local search cache uses a hash
of the configured server URL plus connection UUID and Profile, and is cleared
with that server’s offline cache or connection removal. See [Bot Mode](bots.md) for
identity, removal and recovery rules. `BotDraftTests` covers disk persistence,
connection/server removal and compatibility with existing webui records.
