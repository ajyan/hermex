import SwiftUI

/// One server's book preferences, on this phone.
struct BookSettings {
    /// What pausing does.
    static let pauseWords = "Stops the letters, her room and questions about her. Everything you’ve written stays."

    var defaults: UserDefaults = .standard

    static func opensOnBookKey(for server: URL) -> String { "book.opensOnBook|\(server.absoluteString)" }
    static func oneLineKey(for server: URL) -> String { "book.oneLine|\(server.absoluteString)" }
    /// The on or off the Mac has yet to hear.
    static func toSendKey(for server: URL) -> String { "book.switchToSend|\(server.absoluteString)" }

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

    /// Whether the app opens on the book for this server. Off until he turns it on, which only its switch in Settings does.
    func opensOnBook(for server: URL) -> Bool { defaults.bool(forKey: Self.opensOnBookKey(for: server)) }

    /// Whether a morning is one line. Off until he turns it on.
    func isOneLine(for server: URL) -> Bool { defaults.bool(forKey: Self.oneLineKey(for: server)) }
    func setOneLine(_ isOn: Bool, for server: URL) { defaults.set(isOn, forKey: Self.oneLineKey(for: server)) }

    /// He set the switch himself. It is sent even when the Mac last heard the same: it may have been changed there.
    func choose(_ isOn: Bool, for server: URL) {
        defaults.set(isOn, forKey: Self.opensOnBookKey(for: server))
        defaults.set(isOn, forKey: Self.toSendKey(for: server))
    }

    /// What he chose that the Mac has yet to hear, nil when that is nothing. An "on" he never chose isn't his.
    func switchToSend(for server: URL) -> Bool? {
        guard defaults.object(forKey: Self.opensOnBookKey(for: server)) != nil else { return nil }
        return defaults.object(forKey: Self.toSendKey(for: server)) as? Bool
    }

    func macHas(_ isOn: Bool, for server: URL) {
        if switchToSend(for: server) == isOn { defaults.removeObject(forKey: Self.toSendKey(for: server)) }
    }

    /// Removing the server drops its choices.
    func remove(for server: URL) {
        for key in [
            Self.opensOnBookKey(for: server), Self.oneLineKey(for: server), Self.toSendKey(for: server),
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
        _opensOnBook = AppStorage(wrappedValue: false, BookSettings.opensOnBookKey(for: server))
    }

    var body: some View {
        SettingsToggleRow(title: "Open on the book", systemImage: "book.closed", isOn: $opensOnBook)
            .onChange(of: opensOnBook) { _, isOn in
                BookSettings().choose(isOn, for: server)
                // With the book off, it may never have been read.
                Task { await book?.sync() }
            }
            // The rows below need the book.
            .task { await book?.syncIfOff() }
        SettingsFootnote("On, the question, the two of you and her letter move into the book. Off, they go back to the Daily Brief.")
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
