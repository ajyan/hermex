import SwiftUI

/// One server's book preferences, on this phone.
struct BookSettings {
    /// What pausing does.
    static let pauseWords = "Stops the letters, her room and questions about her. Everything you've written stays."

    var defaults: UserDefaults = .standard

    static func opensOnBookKey(for server: URL) -> String { "book.opensOnBook|\(server.absoluteString)" }
    static func oneLineKey(for server: URL) -> String { "book.oneLine|\(server.absoluteString)" }
    /// The on or off the Mac has yet to hear.
    static func toSendKey(for server: URL) -> String { "book.switchToSend|\(server.absoluteString)" }
    /// The Mac's switch has been set, from here or there, so an untouched default has nothing more to say.
    static func isSetKey(for server: URL) -> String { "book.macIsSet|\(server.absoluteString)" }

    static func herPausedKey(for server: URL) -> String { "book.herPaused|\(server.absoluteString)" }
    /// The pause the Mac has yet to hear.
    static func herPausedToSendKey(for server: URL) -> String { "book.herPausedToSend|\(server.absoluteString)" }

    /// Whether everything about her is paused. Off until he or the Mac says so.
    func isHerPaused(for server: URL) -> Bool { defaults.bool(forKey: Self.herPausedKey(for: server)) }

    /// He set it here, which stands until the Mac has heard it.
    func pauseHer(_ isPaused: Bool, for server: URL) {
        defaults.set(isPaused, forKey: Self.herPausedKey(for: server))
        defaults.set(isPaused, forKey: Self.herPausedToSendKey(for: server))
    }

    /// The Mac says where it is. A choice made here that it hasn't heard stays.
    func macSaysHerPaused(_ isPaused: Bool, for server: URL) {
        if herPausedToSend(for: server) == nil { defaults.set(isPaused, forKey: Self.herPausedKey(for: server)) }
    }

    func herPausedToSend(for server: URL) -> Bool? { defaults.object(forKey: Self.herPausedToSendKey(for: server)) as? Bool }

    func macHasHerPaused(_ isPaused: Bool, for server: URL) {
        if herPausedToSend(for: server) == isPaused { defaults.removeObject(forKey: Self.herPausedToSendKey(for: server)) }
    }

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

    private func isUntouched(for server: URL) -> Bool { defaults.object(forKey: Self.opensOnBookKey(for: server)) == nil }

    /// He used the book's pages. With the switch untouched, the Mac hears "on" once, and only if it was never set.
    func usedPages(for server: URL) {
        guard isUntouched(for: server), !defaults.bool(forKey: Self.isSetKey(for: server))
        else { return }
        defaults.set(true, forKey: Self.isSetKey(for: server))
        defaults.set(true, forKey: Self.toSendKey(for: server))
    }

    /// The Mac's switch is set, on or off. That stands over a default still waiting to go, never over his own choice.
    func macIsSet(for server: URL) {
        defaults.set(true, forKey: Self.isSetKey(for: server))
        if isUntouched(for: server) { defaults.removeObject(forKey: Self.toSendKey(for: server)) }
    }

    /// What the Mac has yet to hear, nil when that is nothing.
    /// - Parameter hasHeard: the Mac has said where its switch is since the app opened. A default waits for that.
    func switchToSend(for server: URL, hasHeard: Bool) -> Bool? {
        guard hasHeard || !isUntouched(for: server) else { return nil }
        return defaults.object(forKey: Self.toSendKey(for: server)) as? Bool
    }

    func macHas(_ isOn: Bool, for server: URL) {
        defaults.set(true, forKey: Self.isSetKey(for: server))
        if switchToSend(for: server, hasHeard: true) == isOn { defaults.removeObject(forKey: Self.toSendKey(for: server)) }
    }

    /// Removing the server drops its choices.
    func remove(for server: URL) {
        for key in [
            Self.opensOnBookKey(for: server), Self.oneLineKey(for: server), Self.toSendKey(for: server), Self.isSetKey(for: server),
            Self.herPausedKey(for: server), Self.herPausedToSendKey(for: server),
        ] {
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
            SettingsDivider()
            SettingsToggleRow(title: "Pause pages about her", systemImage: "pause.circle", isOn: Binding(
                get: { book.isHerPaused }, set: { isPaused in Task { await book.pauseHer(isPaused) } }
            ))
            SettingsFootnote(BookSettings.pauseWords)
        }
    }
}
