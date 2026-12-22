#if DEBUG
import Foundation

/// Debug-only sign-in from launch environment variables, so an agent driving a
/// simulator is never blocked on the login screen. `scripts/sim-login <udid>`
/// reads the credentials from the macOS Keychain and passes them through
/// `SIMCTL_CHILD_*`; see `DEVELOPMENT.md`. Both logins go through the normal
/// paths, so credentials land in the simulator's Keychain as a manual login would.
///
/// - `HERMEX_DEV_SERVER_URL`, `HERMEX_DEV_PASSWORD`: the webui server.
/// - `HERMEX_DEV_BOT_ADDRESS`, `HERMEX_DEV_BOT_USERNAME`, `HERMEX_DEV_BOT_PASSWORD`:
///   the Bot connection saved under that server. Also turns Bot Mode on.
/// - `HERMEX_DEV_OPEN=<screen>`: the screen to open once signed in (`launchScreen` lists the names; the detail
///   screens take a value, as in `goal:<slug>` or `page:people/<id>`).
/// - `HERMEX_DEV_HERMES_SERVER=1` (`scripts/sim-login --hermes`): also adds a Hermes
///   server at the Bot address with the same sign-in, and opens it once per launch.
@MainActor
enum DevAutoLogin {
    /// The sign-in under way, if any. It is owned here rather than by the calling
    /// view task, because the root view is rebuilt during launch and a cancelled
    /// view task would cancel the login requests with it.
    private static var inFlight: Task<Void, Never>?
    /// Set once this launch has opened the Hermes server, so switching away from it
    /// afterwards sticks.
    private static var didOpenHermesServer = false

    private static var didOpenLaunchScreen = false

    /// The module screen `HERMEX_DEV_OPEN` names, once per launch, so going back stays back.
    static func launchScreen(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> ShellPushDestination? {
        guard !didOpenLaunchScreen, let name = environment["HERMEX_DEV_OPEN"] else { return nil }
        didOpenLaunchScreen = true
        let parts = name.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : nil
        switch parts[0] {
        case "brief": return .dailyDeck
        case "brain" where value != nil: return BrainModuleID(rawValue: value ?? "").map { .brainRoute(.module($0)) }
        case "brain": return .brain
        case "goals": return .goals
        case "body": return .body
        case "meals": return .meals
        case "money": return .money
        case "book": return .mealsBook
        case "plan": return .bodyPlan
        case "workout": return .bodyWorkout(value)
        case "lift": return value.map { .bodyLift($0) }
        case "goal": return value.map { .goal($0) }
        case "finished": return value.map { .finishedGoal($0) } ?? .finishedGoals
        case "form": return value.map { .bodyLiftForm($0) }
        case "session": return value.map { .bodySession($0) }
        case "dish": return value.map { .mealsDish(MealsDishRoute(slug: $0)) }
        case "season": return value.map { .mealsSeason($0) }
        case "tile": return value.map { .statusTile($0) }
        case "shelf": return BrainShelfKind(rawValue: value ?? "").map { .brainRoute(.shelf($0)) }
        case "page":
            // `page:people/alex-fisher`: a module, then the page's id.
            let page = (value ?? "").split(separator: "/", maxSplits: 1).map(String.init)
            guard page.count == 2, let module = BrainModuleID(rawValue: page[0]) else { return nil }
            return .brainRoute(.page(module, page[1]))
        case "mock": return PrepMockKind(rawValue: value ?? "").map { .brainRoute(.prep(.mockLadder($0))) }
        case "lesson": return value.map { .brainRoute(.prep(.lesson($0))) }
        case "story": return value.map { .brainRoute(.prep(.storyPage($0))) }
        case "gap": return value.map { .brainRoute(.prep(.gap($0))) }
        case "review": return .brainRoute(.review)
        case "prep": return .brainRoute(.prep(.home))
        case "tasks": return .tasks
        case "kanban": return .kanban
        case "projects": return .projects
        case "feedback": return .feedback
        case "status": return .status
        case "settings": return .settings(nil)
        case "screen": return value.map { .devScreen($0) }
        default: return nil
        }
    }

    /// Called from the root view's `.task(id: authManager.state)`, so an expired
    /// session signs back in. Concurrent calls share one attempt. A failed login
    /// leaves the state unchanged and is therefore not retried.
    static func run(
        authManager: AuthManager,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) async {
        if let inFlight { return await inFlight.value }
        let task = Task { await signIn(authManager: authManager, environment: environment) }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private static func signIn(authManager: AuthManager, environment: [String: String]) async {
        guard let serverText = environment["HERMEX_DEV_SERVER_URL"],
              let server = try? AuthManager.normalizedServerURL(from: serverText) else { return }

        // The Bot connection is saved first so the Bots inbox finds it on first load.
        await connectBot(server: server, environment: environment)

        switch authManager.state {
        case .loggedIn:
            break
        case .loggedOut(let active) where authManager.kind(of: active) == .hermes:
            // A signed-out Hermes server keeps its own sign-in form; the webui login never replaces it.
            break
        case .loggedOut, .unconfigured:
            await authManager.configure(
                serverURLString: serverText,
                password: environment["HERMEX_DEV_PASSWORD"] ?? ""
            )
            if let message = authManager.lastErrorMessage {
                NSLog("DevAutoLogin: server login failed: %@", message)
            }
        }

        if environment["HERMEX_DEV_HERMES_SERVER"] == "1", !didOpenHermesServer {
            didOpenHermesServer = true
            await openHermesServer(authManager: authManager, environment: environment)
        }
    }

    /// Switches to the Hermes server at the Bot address, adding it first with a fresh sign-in
    /// when it isn't configured yet.
    private static func openHermesServer(authManager: AuthManager, environment: [String: String]) async {
        guard let addressText = environment["HERMEX_DEV_BOT_ADDRESS"],
              let username = environment["HERMEX_DEV_BOT_USERNAME"],
              let password = environment["HERMEX_DEV_BOT_PASSWORD"],
              let address = try? BotConnection.address(addressText) else { return }
        UserDefaults.standard.set(true, forKey: BotModeGate.isEnabledKey)
        if let account = authManager.servers.first(where: { $0.id == address.absoluteString }) {
            authManager.switchActiveServer(to: account)
            return
        }
        do {
            var connection = BotConnection(id: UUID(), name: address.host ?? "Hermes",
                                           address: address, username: username, password: password)
            let wire = BotClient(connection: connection)
            defer { wire.close() }
            try await wire.connect()
            connection.hermesVersion = wire.serverVersion
            connection.installID = wire.serverInstallID
            if !authManager.addHermesServer(connection) {
                NSLog("DevAutoLogin: adding the Hermes server failed: %@", authManager.lastErrorMessage ?? "Bot Mode is off")
            }
        } catch {
            NSLog("DevAutoLogin: Hermes server login failed: %@", String(describing: error))
        }
    }

    private static func connectBot(server: URL, environment: [String: String]) async {
        let store = BotConnectionStore()
        guard let addressText = environment["HERMEX_DEV_BOT_ADDRESS"],
              let username = environment["HERMEX_DEV_BOT_USERNAME"],
              let password = environment["HERMEX_DEV_BOT_PASSWORD"] else { return }
        // Turning Bot Mode off keeps the saved connection, so the gate is restored either way.
        if (try? store.load(server: server)) != nil {
            UserDefaults.standard.set(true, forKey: BotModeGate.isEnabledKey)
            return
        }
        do {
            let address = try BotConnection.address(addressText)
            var connection = BotConnection(id: UUID(), name: address.host ?? "Hermes",
                                           address: address, username: username, password: password)
            // Not saved yet, so it signs in on its own cookie jar, like the connection form.
            let wire = BotClient(connection: connection)
            defer { wire.close() }
            try await wire.connect()
            connection.hermesVersion = wire.serverVersion
            connection.installID = wire.serverInstallID
            try store.save(connection, server: server)
            UserDefaults.standard.set(true, forKey: BotModeGate.isEnabledKey)
        } catch {
            NSLog("DevAutoLogin: bot login failed: %@", String(describing: error))
        }
    }
}
#endif
