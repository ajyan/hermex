import Foundation

/// The last good answer each module home got from its server (Body, Goals, Meals, Status), so a
/// home opens already drawn and refreshes in place instead of rebuilding from its placeholder
/// (DESIGN.md § States, Loading). Memory only: it starts empty at every launch.
///
/// Every entry is keyed by its server's URL and its type, and every read names the server, so
/// one server's home never shows under another (`docs/agents/multi-server-state-isolation.md`).
/// A home is about today (tonight's dinner, today's dots), so an answer saved on an earlier day
/// is not handed back. Sign-out and server removal drop that server's entries, and a slot made
/// before then saves nothing after, so a read still in flight can't put them back.
///
/// Two readers share a slot (the module's screen and the drawer's note), so each read hands in
/// when it was sent (`Slot.stamp()`), and an answer sent before the one already kept is dropped:
/// a slow GET never writes over what a later POST answered.
@MainActor
final class ModuleHomeCache {
    nonisolated static let shared = ModuleHomeCache()

    private struct Key: Hashable {
        let server: String
        let type: ObjectIdentifier
    }

    private struct Entry {
        let value: Any
        let savedAt: Date
        /// When the request that got `value` was sent.
        let sentAt: Date
    }

    private var entries: [Key: Entry] = [:]
    /// Goes up each time a server's answers are dropped; a slot carries the count it was made at.
    private var epochs: [String: Int] = [:]
    private let now: () -> Date
    private let calendar: Calendar

    nonisolated init(now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    /// The `Value` last saved for `server` today, or nil.
    func value<Value>(_ type: Value.Type = Value.self, for server: URL) -> Value? {
        guard let entry = entries[Self.key(type, server)],
              calendar.isDate(entry.savedAt, inSameDayAs: now()) else { return nil }
        return entry.value as? Value
    }

    /// Keeps `value` for `server`. A read passes when it was sent; an answer to a write passes
    /// nothing and counts as of now. An answer sent before the one already kept is dropped.
    func save<Value>(_ value: Value, for server: URL, sentAt: Date? = nil) {
        let key = Self.key(Value.self, server)
        let savedAt = now()
        let sentAt = sentAt ?? savedAt
        if let kept = entries[key], sentAt < kept.sentAt { return }
        entries[key] = Entry(value: value, savedAt: savedAt, sentAt: sentAt)
    }

    /// Drops one kind of answer for `server`: the server stopped serving it (a 404).
    func remove<Value>(_ type: Value.Type, for server: URL) {
        entries[Self.key(type, server)] = nil
    }

    /// Drops everything saved for `server` (sign-out, server removal), and retires every slot
    /// made for it so far.
    func remove(for server: URL) {
        entries = entries.filter { $0.key.server != server.absoluteString }
        epochs[server.absoluteString, default: 0] += 1
    }

    /// This cache for one server, which is all a view model is handed.
    func slot(for server: URL) -> Slot {
        Slot(cache: self, server: server, epoch: epochs[server.absoluteString, default: 0])
    }

    private static func key<Value>(_ type: Value.Type, _ server: URL) -> Key {
        Key(server: server.absoluteString, type: ObjectIdentifier(type))
    }

    /// One server's corner of the cache. A view model reads its seed from it at init and saves
    /// each answer the server gives; it can reach no other server's entries. Once the server is
    /// signed out or removed the slot is retired: it reads nothing and saves nothing.
    struct Slot: Sendable {
        fileprivate let cache: ModuleHomeCache
        fileprivate let server: URL
        fileprivate let epoch: Int

        @MainActor
        private var isCurrent: Bool { cache.epochs[server.absoluteString, default: 0] == epoch }

        /// The time now, taken as a read is sent and handed back to `save` with its answer.
        @MainActor
        func stamp() -> Date { cache.now() }

        @MainActor
        func value<Value>(_ type: Value.Type = Value.self) -> Value? {
            isCurrent ? cache.value(type, for: server) : nil
        }

        @MainActor
        func save<Value>(_ value: Value, sentAt: Date? = nil) {
            guard isCurrent else { return }
            cache.save(value, for: server, sentAt: sentAt)
        }

        @MainActor
        func remove<Value>(_ type: Value.Type) {
            guard isCurrent else { return }
            cache.remove(type, for: server)
        }
    }
}
