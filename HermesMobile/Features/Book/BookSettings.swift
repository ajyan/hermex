import SwiftUI

/// One server's book preferences, on this phone.
struct BookSettings {
    var defaults: UserDefaults = .standard

    static func opensOnBookKey(for server: URL) -> String { "book.opensOnBook|\(server.absoluteString)" }
    static func oneLineKey(for server: URL) -> String { "book.oneLine|\(server.absoluteString)" }
    /// The on or off the Mac has yet to hear.
    static func toSendKey(for server: URL) -> String { "book.switchToSend|\(server.absoluteString)" }
    /// The Mac has been on once, from here or there.
    static func toldKey(for server: URL) -> String { "book.macWasOn|\(server.absoluteString)" }

    /// Whether the app opens on the book for this server. On until he turns it off.
    func opensOnBook(for server: URL) -> Bool {
        defaults.object(forKey: Self.opensOnBookKey(for: server)) as? Bool ?? true
    }

    /// Whether a morning is one line. Off until he turns it on.
    func isOneLine(for server: URL) -> Bool { defaults.bool(forKey: Self.oneLineKey(for: server)) }
    func setOneLine(_ isOn: Bool, for server: URL) { defaults.set(isOn, forKey: Self.oneLineKey(for: server)) }

    /// He set the switch himself. It is sent even when the Mac last heard the same: it may have been changed there.
    func choose(_ isOn: Bool, for server: URL) {
        defaults.set(isOn, forKey: Self.opensOnBookKey(for: server))
        defaults.set(isOn, forKey: Self.toSendKey(for: server))
    }

    /// He used the book's pages. With the switch untouched, the Mac hears "on" once, unless it was on already, so
    /// that turning it off there holds.
    func usedPages(for server: URL) {
        guard defaults.object(forKey: Self.opensOnBookKey(for: server)) == nil, !defaults.bool(forKey: Self.toldKey(for: server))
        else { return }
        defaults.set(true, forKey: Self.toldKey(for: server))
        defaults.set(true, forKey: Self.toSendKey(for: server))
    }

    /// The Mac says the book is on there.
    func macIsOn(for server: URL) { defaults.set(true, forKey: Self.toldKey(for: server)) }

    /// What the Mac has yet to hear, nil when that is nothing.
    func switchToSend(for server: URL) -> Bool? { defaults.object(forKey: Self.toSendKey(for: server)) as? Bool }

    func macHas(_ isOn: Bool, for server: URL) {
        defaults.set(true, forKey: Self.toldKey(for: server))
        if switchToSend(for: server) == isOn { defaults.removeObject(forKey: Self.toSendKey(for: server)) }
    }

    /// Removing the server drops its choices.
    func remove(for server: URL) {
        for key in [Self.opensOnBookKey(for: server), Self.oneLineKey(for: server), Self.toSendKey(for: server), Self.toldKey(for: server)] {
            defaults.removeObject(forKey: key)
        }
    }
}

/// The rows of Settings' Book card, for webui servers. "One line a day" needs a server that has the book.
struct BookSettingsSection: View {
    @AppStorage private var opensOnBook: Bool
    @Environment(BookModel.self) private var book: BookModel?

    private let server: URL

    init(server: URL) {
        self.server = server
        _opensOnBook = AppStorage(wrappedValue: true, BookSettings.opensOnBookKey(for: server))
    }

    var body: some View {
        SettingsToggleRow(title: "Open on the book", systemImage: "book.closed", isOn: $opensOnBook)
            .onChange(of: opensOnBook) { _, isOn in
                BookSettings().choose(isOn, for: server)
                Task { await book?.sendSwitch() }
            }
        SettingsFootnote("Off, the app opens on the menu. The book stays in the menu either way.")
        if let book, book.hasPages {
            @Bindable var book = book
            SettingsDivider()
            SettingsToggleRow(title: "One line a day", systemImage: "mic", isOn: $book.oneLineMode)
            SettingsFootnote("The book opens on one large microphone, with your day a turn away. Off, it opens on the weather.")
        }
    }
}
