import SwiftUI

/// One server's book preferences, on this phone.
struct BookSettings {
    var defaults: UserDefaults = .standard

    static func opensOnBookKey(for server: URL) -> String { "book.opensOnBook|\(server.absoluteString)" }
    static func oneLineKey(for server: URL) -> String { "book.oneLine|\(server.absoluteString)" }
    /// The last on or off the Mac confirmed. Missing until it has heard one.
    static func macHasKey(for server: URL) -> String { "book.macHas|\(server.absoluteString)" }

    /// Whether the app opens on the book for this server. On until he turns it off.
    func opensOnBook(for server: URL) -> Bool {
        defaults.object(forKey: Self.opensOnBookKey(for: server)) as? Bool ?? true
    }

    /// Whether a morning is one line. Off until he turns it on.
    func isOneLine(for server: URL) -> Bool { defaults.bool(forKey: Self.oneLineKey(for: server)) }
    func setOneLine(_ isOn: Bool, for server: URL) { defaults.set(isOn, forKey: Self.oneLineKey(for: server)) }

    /// What the Mac has yet to hear about "Open on the book", nil when it is up to date.
    func switchToSend(for server: URL) -> Bool? {
        let isOn = opensOnBook(for: server)
        return defaults.object(forKey: Self.macHasKey(for: server)) as? Bool == isOn ? nil : isOn
    }

    func macHas(_ isOn: Bool, for server: URL) { defaults.set(isOn, forKey: Self.macHasKey(for: server)) }

    /// Removing the server drops its choices.
    func remove(for server: URL) {
        for key in [Self.opensOnBookKey(for: server), Self.oneLineKey(for: server), Self.macHasKey(for: server)] {
            defaults.removeObject(forKey: key)
        }
    }
}

/// The rows of Settings' Book card, for webui servers. "One line a day" needs a server that has the book.
struct BookSettingsSection: View {
    @AppStorage private var opensOnBook: Bool
    @Environment(BookModel.self) private var book: BookModel?

    init(server: URL) {
        _opensOnBook = AppStorage(wrappedValue: true, BookSettings.opensOnBookKey(for: server))
    }

    var body: some View {
        SettingsToggleRow(title: "Open on the book", systemImage: "book.closed", isOn: $opensOnBook)
            .onChange(of: opensOnBook) { Task { await book?.sendSwitch() } }
        SettingsFootnote("Off, the app opens on the menu. The book stays in the menu either way.")
        if let book, book.hasPages {
            @Bindable var book = book
            SettingsDivider()
            SettingsToggleRow(title: "One line a day", systemImage: "mic", isOn: $book.oneLineMode)
            SettingsFootnote("The book opens on one large microphone. The other pages are a turn away.")
        }
    }
}
