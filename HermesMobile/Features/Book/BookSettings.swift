import SwiftUI

/// One server's book preferences, on this phone.
struct BookSettings {
    var defaults: UserDefaults = .standard

    static func opensOnBookKey(for server: URL) -> String { "book.opensOnBook|\(server.absoluteString)" }

    /// Whether the app opens on the book for this server. On until he turns it off.
    func opensOnBook(for server: URL) -> Bool {
        defaults.object(forKey: Self.opensOnBookKey(for: server)) as? Bool ?? true
    }

    /// Removing the server drops its choice.
    func remove(for server: URL) {
        defaults.removeObject(forKey: Self.opensOnBookKey(for: server))
    }
}

/// The rows of Settings' Book card, for webui servers. The Mac's own switch (`POST /api/book/settings`) and
/// "One line a day" join it here.
struct BookSettingsSection: View {
    @AppStorage private var opensOnBook: Bool

    init(server: URL) {
        _opensOnBook = AppStorage(wrappedValue: true, BookSettings.opensOnBookKey(for: server))
    }

    var body: some View {
        SettingsToggleRow(title: "Open on the book", systemImage: "book.closed", isOn: $opensOnBook)
        SettingsFootnote("Off, the app opens on the menu. The book stays in the menu either way.")
    }
}
