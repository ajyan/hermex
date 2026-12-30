import SwiftUI

/// The chat the shell's main stack is rooted on.
enum ShellRoot: Hashable {
    case newChat(PendingNewChatRoute)
    case session(SessionSummary)
}

/// Screens pushed over the chat root from the drawer or a route.
enum ShellPushDestination: Hashable {
    case projects
    case project(String)
    case tasks
    case kanban
    case dailyDeck
    /// The Brain home, from the drawer.
    case brain
    /// Any screen inside the Brain, pushed from the home or another Brain screen.
    case brainRoute(BrainRoute)
    /// Goals home, from the drawer.
    case goals
    /// One personal goal, by slug.
    case goal(String)
    /// A finished goal's record, by slug.
    case finishedGoal(String)
    /// Every finished goal, by year.
    case finishedGoals
    /// Money: net worth and the market card, from the drawer.
    case money
    /// The in-app feedback inbox, from the drawer.
    case feedback
    /// Body home, from the drawer.
    case body
    /// One lift's history, by lift id.
    case bodyLift(String)
    /// One lift's Form page (setup, cues, faults), by lift id.
    case bodyLiftForm(String)
    /// The training plan editor.
    case bodyPlan
    /// A finished workout with Hulcher's note, by session id.
    case bodySession(String)
    /// A workout: the given day (push, legs, pull), or the next in the rotation when nil.
    case bodyWorkout(String?)
    /// A saved workout opened again to add sets or finish it, by session id.
    case bodyReopen(String)
    /// Meals: tonight and the week, from the drawer or the Tonight widget.
    case meals
    /// The recipe book, from Meals.
    case mealsBook
    /// One dish's recipe, from Meals or the book, scaled to the night it was opened from.
    case mealsDish(MealsDishRoute)
    /// A season's record (any day in it), from the recipe book.
    case mealsSeason(String)
    /// Status: is everything OK, from the drawer's Status bar.
    case status
    /// One Status tile opened, by its id.
    case statusTile(String)
    case settings(SettingsScrollAnchor?)
    #if DEBUG
    /// A screen or sheet from `DevScreenGallery`, by name.
    case devScreen(String)
    #endif
}

/// Whether a server's screens are the app's launch or came from switching servers. It is a launch for the first
/// server the app shows, of either kind, until that server's screens have been up.
struct ShellLaunch {
    private var firstServer: URL?
    private var isOver = false

    func isLaunch(on server: URL) -> Bool { !isOver && (firstServer ?? server) == server }

    /// Call after each change of sign-in state.
    mutating func showed(_ state: AuthManager.State) {
        guard let server = state.server else { return }
        if case .loggedIn = state { isOver = true }
        if firstServer != nil, firstServer != server { isOver = true }
        firstServer = firstServer ?? server
    }
}

/// Navigation for the chat-first shell: one chat root, the book over it, a push path over both, and
/// whether the drawer is open. Every launch and server switch starts on a new chat.
struct ShellNavigationState: Equatable {
    private(set) var root: ShellRoot = .newChat(PendingNewChatRoute())
    var path: [ShellPushDestination] = [] {
        // Any other change to the stack (a deep link, a route, Back) takes back a drawer row's
        // screen that was waiting for the drawer to close, so it never lands on top of it.
        didSet {
            if path != oldValue { pendingDrawerPush = nil }
            if path.isEmpty { bookIsLeaving = false }
        }
    }
    var isDrawerOpen = false {
        // Opening the drawer again takes back a row's screen that was waiting for it to close.
        didSet { if isDrawerOpen { pendingDrawerPush = nil } }
    }
    /// The book shows in place of the chat root. Pushed screens and the drawer go over it, and it is
    /// there again when they leave, unless the drawer opened the screen.
    private(set) var isBookOpen = false
    /// Goes up each time the book opens, so it always opens on its first page.
    private(set) var bookRevision = 0
    /// The drawer's screen is sliding over the book it closed. Drawing the book until it is covered keeps
    /// the chat from showing under the slide.
    private var bookIsLeaving = false
    private(set) var rootRevision = 0
    /// The session a new-chat root created, once the server returns it. The root
    /// stays `.newChat` so its view (and any live stream) is never rebuilt.
    private var newChatSessionID: String?
    /// True once the new-chat root has a first turn (typed or spoken on a call).
    private var newChatHasStarted = false
    private var deepLinkedSessionLoadID: String?

    /// How the shell starts. A plain launch opens the book, or the drawer when the book is off here; after
    /// a server switch it is the drawer. Anything already asked for is shown by its own route.
    static func opening(isLaunch: Bool, somethingPending: Bool, opensOnBook: Bool) -> ShellNavigationState {
        var state = ShellNavigationState()
        guard !somethingPending else { return state }
        if isLaunch, opensOnBook { state.openBook() } else { state.isDrawerOpen = true }
        return state
    }

    /// Whether to draw the book over the chat root.
    var showsBook: Bool { isBookOpen || bookIsLeaving }

    /// He is on the menu or the book itself, not in a chat or a screen.
    var isAtHome: Bool { path.isEmpty && pendingDrawerPush == nil && (isDrawerOpen || isBookOpen) }

    /// Shows the book on its first page, over the chat, with nothing pushed and the drawer closed.
    mutating func openBook() {
        path = []
        returnsToDrawer = false
        pendingDrawerPush = nil
        isDrawerOpen = false
        isBookOpen = true
        bookRevision += 1
    }

    /// Leaves the book for the chat under it.
    mutating func closeBook() {
        isBookOpen = false
    }

    /// A pushed screen now covers the root completely.
    mutating func rootWasCovered() {
        bookIsLeaving = false
    }

    var selectedSessionID: String? {
        switch root {
        case .session(let session): Self.normalized(session.sessionId)
        case .newChat: newChatSessionID
        }
    }

    var isCreatingNewChat: Bool {
        guard case .newChat = root else { return false }
        return newChatSessionID == nil
    }

    /// The root is a new chat nothing has been said in yet, so starting
    /// another new chat would land right back here.
    var isOnEmptyNewChat: Bool {
        guard case .newChat = root else { return false }
        return !newChatHasStarted
    }

    /// The root is an untouched new chat that carries nothing (no draft, attachments, profile,
    /// project or call) and nothing is pushed over it, so swapping it for a fresh one loses nothing.
    var isOnBareNewChat: Bool {
        guard isOnEmptyNewChat, path.isEmpty, case .newChat(let route) = root else { return false }
        return route.carriesNothing
    }

    /// The root is a voice mock's chat, whose call may still be live.
    var isOnMockChat: Bool {
        guard case .newChat(let route) = root else { return false }
        return route.mockID != nil
    }

    mutating func select(_ session: SessionSummary) {
        setRoot(.session(session))
    }

    mutating func select(_ route: PendingNewChatRoute) {
        setRoot(.newChat(route))
    }

    /// The screens a chat was opened over ("Go deeper in Atlas" from a Prep run), offered back
    /// from that chat; any other root change forgets them.
    private(set) var returnPath: [ShellPushDestination] = []

    /// A new chat that remembers the screens it was opened over, so the user can go back to them.
    mutating func select(_ route: PendingNewChatRoute, returningTo screens: [ShellPushDestination]) {
        setRoot(.newChat(route))
        returnPath = screens
    }

    /// Back over the chat to the screens it was opened from; Back from them returns to the chat.
    mutating func returnToSavedScreens() {
        guard !returnPath.isEmpty else { return }
        path = returnPath
        returnPath = []
        returnsToDrawer = false
        pendingDrawerPush = nil
        isDrawerOpen = false
    }

    mutating func push(_ destination: ShellPushDestination) {
        if path.isEmpty { returnsToDrawer = false }
        path.append(destination)
        isDrawerOpen = false
    }

    /// The screens on the path were opened from the drawer, which is home (DESIGN.md § Screens),
    /// so backing all the way out of them returns there, not to the chat under it.
    private(set) var returnsToDrawer = false

    /// The screen a drawer row asked for, waiting for the drawer to finish closing.
    private(set) var pendingDrawerPush: ShellPushDestination?

    /// Something is over the chat (the book, the drawer, a pushed screen, a screen about to push, or the
    /// drawer about to return), so the chat must not raise the keyboard.
    var coversChat: Bool { isBookOpen || isDrawerOpen || !path.isEmpty || returnsToDrawer || pendingDrawerPush != nil }

    /// A drawer row opening its screen. It closes the book: Back leads to the drawer.
    mutating func pushFromDrawer(_ destination: ShellPushDestination) {
        let wasAtRoot = path.isEmpty
        push(destination)
        guard wasAtRoot else { return }
        returnsToDrawer = true
        bookIsLeaving = isBookOpen
        isBookOpen = false
    }

    /// A drawer row opening its screen, in two steps so only one surface moves at a time
    /// (DESIGN.md § Motion): this closes the drawer and holds the screen, and
    /// `finishDrawerPush` pushes it once the drawer has closed. The shell runs the first inside
    /// `HXMotion.panel` and the second from that animation's completion. With the drawer
    /// already closed there is nothing to wait for, so the screen pushes at once.
    mutating func beginDrawerPush(_ destination: ShellPushDestination) {
        guard isDrawerOpen else { return pushFromDrawer(destination) }
        isDrawerOpen = false
        pendingDrawerPush = destination
    }

    /// Pushes the screen `beginDrawerPush` held. Nothing happens when it was taken back since:
    /// the drawer opened again, the stack changed in any way, or the chat changed.
    mutating func finishDrawerPush() {
        guard let destination = pendingDrawerPush else { return }
        pushFromDrawer(destination)
    }

    /// Changes the chat root (`change` calls a `select`) under an open drawer and leaves the
    /// drawer open, for the shell to close on `HXMotion.panel`: the chat swaps where it can't
    /// be seen moving and the drawer is the one surface that moves. Returns whether the drawer
    /// is still to be closed.
    mutating func changeRootUnderDrawer(_ change: (inout ShellNavigationState) -> Void) -> Bool {
        let wasOpen = isDrawerOpen
        change(&self)
        isDrawerOpen = wasOpen
        return wasOpen
    }

    /// Call once the drawer has reopened after the path emptied.
    mutating func clearDrawerReturn() {
        returnsToDrawer = false
    }

    /// Swaps the top pushed screen for `destination` (or pushes it onto an empty path).
    mutating func replaceTop(with destination: ShellPushDestination) {
        if !path.isEmpty { path.removeLast() }
        path.append(destination)
    }

    /// Leaves a finished workout: pops it and anything pushed over it, back to the screen it started
    /// from (Body home, or the past workout's page it was reopened from).
    mutating func closeWorkout() {
        guard let index = path.lastIndex(where: { destination in
            switch destination {
            case .bodyWorkout, .bodyReopen: true
            default: false
            }
        }) else { return }
        path.removeSubrange(index...)
    }

    /// Replaces whatever is pushed with `destination` alone.
    mutating func showOnly(_ destination: ShellPushDestination) {
        pendingDrawerPush = nil
        path = [destination]
        returnsToDrawer = false
        isDrawerOpen = false
    }

    /// The Brain home, in place of the Brain screens on top of the path: back to the nearest
    /// home in that run of screens, or, for a page opened from outside the Brain (a chat link,
    /// a Daily Brief card), the run swapped for the home so Back still leads where it began.
    mutating func showBrainHome() {
        var start = path.endIndex
        while start > path.startIndex, path[start - 1].isBrain { start -= 1 }
        if let home = path[start...].lastIndex(of: .brain) {
            path.removeSubrange(path.index(after: home)...)
        } else {
            path.removeSubrange(start...)
            path.append(.brain)
        }
        isDrawerOpen = false
    }

    mutating func markNewChatStarted() {
        guard case .newChat = root else { return }
        newChatHasStarted = true
    }

    mutating func remember(_ session: SessionSummary) {
        guard case .newChat = root, let sessionID = Self.normalized(session.sessionId) else { return }
        newChatSessionID = sessionID
    }

    /// A removed (deleted or archived) current chat leaves the user on a fresh new
    /// chat. The drawer and the book stay as they were: the removal usually happened in the drawer.
    mutating func remove(sessionID: String?) {
        guard let sessionID = Self.normalized(sessionID), sessionID == selectedSessionID else { return }
        let wasDrawerOpen = isDrawerOpen, wasBookOpen = isBookOpen
        select(PendingNewChatRoute())
        isBookOpen = wasBookOpen
        isDrawerOpen = wasDrawerOpen
    }

    mutating func beginDeepLinkedSessionLoad(id: String?) -> String? {
        guard deepLinkedSessionLoadID == nil, let sessionID = Self.normalized(id) else { return nil }
        deepLinkedSessionLoadID = sessionID
        return sessionID
    }

    mutating func finishDeepLinkedSessionLoad(id: String?) {
        guard Self.normalized(id) == deepLinkedSessionLoadID else { return }
        deepLinkedSessionLoadID = nil
    }

    /// Opening the drawer is when its rows must catch up with what happened in the chat.
    static func drawerOpenRequestsRefresh(wasOpen: Bool, isOpen: Bool) -> Bool {
        !wasOpen && isOpen
    }

    private mutating func setRoot(_ newRoot: ShellRoot) {
        rootRevision += 1
        returnPath = []
        newChatSessionID = nil
        newChatHasStarted = false
        root = newRoot
        path = []
        isBookOpen = false
        returnsToDrawer = false
        pendingDrawerPush = nil
        isDrawerOpen = false
    }

    private static func normalized(_ sessionID: String?) -> String? {
        guard let sessionID else { return nil }
        let trimmed = sessionID.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension ShellPushDestination {
    /// The module this screen belongs to, as the chat's way back names it ("Back to Meals").
    var moduleName: String {
        switch self {
        case .projects, .project: "Projects"
        case .tasks: "Tasks"
        case .kanban: "Kanban"
        case .dailyDeck: "the Brief"
        case .brain: "Brain"
        case .brainRoute(.prep): "Prep"
        case .brainRoute: "Brain"
        case .goals, .goal, .finishedGoal, .finishedGoals: "Goals"
        case .money: "Money"
        case .feedback: "Feedback"
        case .body, .bodyLift, .bodyLiftForm, .bodyPlan, .bodySession, .bodyWorkout, .bodyReopen: "Body"
        case .meals, .mealsBook, .mealsDish, .mealsSeason: "Meals"
        case .status, .statusTile: "Status"
        case .settings: "Settings"
        #if DEBUG
        case .devScreen(let name): name
        #endif
        }
    }
}

extension ShellNavigationState {
    /// The chat's way back to the screens it was opened over, named for the screen on top of them
    /// ("Back to the Brief"); nil when there are none.
    var returnTitle: String? { returnPath.last.map { "Back to \($0.moduleName)" } }
}

extension EnvironmentValues {
    /// The drawer (home) or a pushed screen is over the chat (`ShellNavigationState.coversChat`),
    /// so the chat must not raise the keyboard under it.
    @Entry var shellHomeIsOpen = false
}

/// Keeps the shell's chat streaming while a screen is pushed over it, so a reply
/// still arrives (and alerts) while the user is in the Deck, the Brain or Goals.
/// The shell keeps `isCovered` in step with its push path; a covered chat that
/// disappears hands over its suspension here instead of running it, and the shell
/// runs it when that chat goes away for good (a new root, or the shell closing).
@MainActor
final class CoveredChatStream {
    /// A screen is pushed over the chat root.
    var isCovered = false
    private var suspendHeldChat: (@MainActor () -> Void)?

    /// Called by a covered chat as it disappears: `suspend` runs if it never comes back.
    func hold(suspend: @escaping @MainActor () -> Void) {
        suspendHeldChat = suspend
    }

    /// Called by the chat when it is back on screen.
    func release() {
        suspendHeldChat = nil
    }

    /// The held chat is gone for good: suspend its stream now.
    func suspendHeld() {
        let suspend = suspendHeldChat
        suspendHeldChat = nil
        suspend?()
    }
}

private struct CoveredChatStreamKey: EnvironmentKey {
    static let defaultValue: CoveredChatStream? = nil
}

extension EnvironmentValues {
    /// The shell's covered-chat holder; nil outside the shell, where a chat that
    /// disappears always suspends its stream.
    var coveredChatStream: CoveredChatStream? {
        get { self[CoveredChatStreamKey.self] }
        set { self[CoveredChatStreamKey.self] = newValue }
    }
}

/// Resolves the hardware-keyboard chat shortcuts (⌘1–⌘9, Next and Previous
/// Chat) against the ordinary chat rows in on-screen order.
enum ChatShortcutNavigation {
    /// The chat at a 1-based list position, or nil when the list is shorter.
    static func chat(atPosition position: Int, in chats: [SessionSummary]) -> SessionSummary? {
        chats.indices.contains(position - 1) ? chats[position - 1] : nil
    }

    /// The chat `offset` rows from the selection, wrapping at the ends. Without
    /// a selection in the list, next starts at the first chat and previous at
    /// the last.
    static func adjacentChat(
        offset: Int,
        from selectedSessionID: String?,
        in chats: [SessionSummary]
    ) -> SessionSummary? {
        guard !chats.isEmpty else { return nil }
        guard let selectedSessionID,
              let selectedIndex = chats.firstIndex(where: { $0.sessionId == selectedSessionID })
        else {
            return offset > 0 ? chats.first : chats.last
        }

        let count = chats.count
        return chats[((selectedIndex + offset) % count + count) % count]
    }
}

/// Device-local last-seen server timestamps for session rows. The server URL
/// scopes equal session IDs on different configured servers independently.
struct SessionUnreadStore {
    var defaults: UserDefaults = .standard

    private func key(for server: URL) -> String {
        "session-inbox-seen." + server.absoluteString
    }

    func load(for server: URL) -> [String: Double] {
        defaults.dictionary(forKey: key(for: server)) as? [String: Double] ?? [:]
    }

    func save(_ seen: [String: Double], for server: URL) {
        defaults.set(seen, forKey: key(for: server))
    }

    func remove(for server: URL) {
        defaults.removeObject(forKey: key(for: server))
    }
}

// MARK: - Zoom transitions

extension ShellPushDestination {
    /// The Brain home or any screen inside the Brain.
    var isBrain: Bool {
        switch self {
        case .brain, .brainRoute: true
        case .projects, .project, .tasks, .kanban, .dailyDeck, .goals, .goal, .finishedGoal, .finishedGoals, .money,
             .feedback, .body, .bodyLift, .bodyLiftForm, .bodyPlan, .bodySession, .bodyWorkout, .bodyReopen, .meals, .mealsBook, .mealsDish,
             .mealsSeason, .status, .statusTile, .settings: false
        #if DEBUG
        case .devScreen: false
        #endif
        }
    }

    /// Whether this screen opens with a zoom out of the card or chip that pushed it. Screens
    /// the drawer opens slide in as usual; a zoom screen pushed with no source on screen
    /// (an inline link) falls back to the system's zoom from the middle of the screen.
    var zoomsFromSource: Bool {
        switch self {
        case .goal, .finishedGoal: true
        // A run's answer is unsent until Submit, and a zoom screen can be pulled down to dismiss,
        // so run screens slide in as usual.
        case .brainRoute(.prep(.run)), .brainRoute(.prep(.testout(_))), .brainRoute(.prep(.bonus)),
             .brainRoute(.prep(.story(_))), .brainRoute(.prep(.gapRun(_))), .brainRoute(.prep(.lessonRun(_))): false
        case .brainRoute: true
        case .projects, .project, .tasks, .kanban, .dailyDeck, .brain, .goals, .finishedGoals, .money, .feedback,
             .body, .bodyLift, .bodyLiftForm, .bodyPlan, .bodySession, .bodyWorkout, .bodyReopen, .meals, .mealsBook, .mealsDish,
             .mealsSeason, .status, .statusTile, .settings: false
        #if DEBUG
        case .devScreen: false
        #endif
        }
    }
}
