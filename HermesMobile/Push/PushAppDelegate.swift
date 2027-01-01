import UIKit
import UserNotifications

/// The app's one UIKit delegate. SwiftUI has no scene-level hook for APNs device tokens or
/// notification taps, so this delegate hands tokens to `PushRegistrar`, relay taps to
/// `PushNotificationRouter`, Daily Brief reminder taps to the brief, and local run alert taps to
/// `ResponseCompletionNotificationRequest`. It also gives the scene `AppLockSceneDelegate`.
/// It also supplies the iPhone orientation policy: portrait during a call, locked while recording.
final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if VoiceCallOrientationLock.isLocked, window?.traitCollection.userInterfaceIdiom == .phone {
            return .portrait
        }
        return ComposerDictationLease.supportedOrientations(for: window)
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // A workout screen doesn't outlive its process, so its Lock Screen view shouldn't either.
        Task { await WorkoutLiveActivity.endLeftovers() }
        // Set before launch finishes, or the tap that cold-started the app is lost.
        UNUserNotificationCenter.current().delegate = self
        HabitReminders.registerCategories()
        MainActor.assumeIsolated { PushRegistrar.shared?.refreshOnLaunch() }
        return true
    }

    /// SwiftUI still builds the scene and its window; the extra delegate adds the app lock's
    /// window above it (#885).
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = AppLockSceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        MainActor.assumeIsolated { PushRegistrar.shared?.didRegisterForRemoteNotifications(deviceToken: deviceToken) }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        MainActor.assumeIsolated { PushRegistrar.shared?.didFailToRegisterForRemoteNotifications(error: error) }
    }

    /// A relay push that arrives while the app is open shows as a banner, except the
    /// open conversation's quiet kinds (`PushPresence`).
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        if DailyBriefReminder.isDailyBrief(userInfo) || HabitReminders.isHabit(userInfo) {
            completionHandler([.banner, .list, .sound])
            return
        }
        Task { @MainActor in
            completionHandler(PushPresence.presentation(
                userInfo: userInfo, viewer: PushPresence.shared.viewer, pairings: Self.configuredPairings() ?? [:]))
        }
    }

    /// A tapped banner queues the conversation deep link on `AppIntentRouter`, which
    /// `ContentView` drains on cold and warm launch alike. A local run alert names its
    /// server by hash and needs no pairing; a relay banner needs its pairing.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if HabitReminders.isHabit(response.notification.request.content.userInfo) {
            let content = response.notification.request.content
            Task { @MainActor in
                let server = ServerRegistry.shared.activeServerID.flatMap(URL.init(string:))
                await HabitReminders.respond(
                    to: response.actionIdentifier, content: content, isHerPaused: server.map { BookSettings().isHerPaused(for: $0) } ?? false
                )
                completionHandler()
            }
            return
        }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else {
            completionHandler()
            return
        }
        let userInfo = response.notification.request.content.userInfo
        // The system does not promise a thread here, so hop rather than assume.
        Task { @MainActor in
            let activeServer = ServerRegistry.shared.activeServerID.flatMap(URL.init(string:))
            if DailyBriefReminder.isDailyBrief(userInfo) {
                AppIntentRouter.shared.requestDeepLink(DailyBriefReminder.url(for: userInfo))
            } else if let destination = ResponseCompletionNotificationRequest.destination(
                userInfo: userInfo, servers: ServerRegistry.shared.servers.compactMap { URL(string: $0.id) }) {
                AppIntentRouter.shared.requestDeepLink(destination.url)
            } else if let pairings = Self.configuredPairings() {
                if let destination = PushNotificationRouter.webuiDestination(
                    userInfo: userInfo, pairings: pairings, activeServer: activeServer) {
                    AppIntentRouter.shared.requestDeepLink(destination.url)
                } else if let destination = PushNotificationRouter.botDestination(
                    userInfo: userInfo, pairings: pairings, activeServer: activeServer) {
                    AppIntentRouter.shared.requestDeepLink(HermesDeepLink.botURL(for: destination))
                }
            }
            completionHandler()
        }
    }

    /// Stored pairings for servers still configured; nil when the Keychain can't be read.
    @MainActor private static func configuredPairings() -> [URL: PushPairing]? {
        guard let stored = try? KeychainPushPairingStore()?.allPairings() else { return nil }
        let configured = Set(ServerRegistry.shared.servers.map(\.id))
        return stored.filter { configured.contains($0.key.absoluteString) }
    }
}
