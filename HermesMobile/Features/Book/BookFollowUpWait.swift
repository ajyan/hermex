import Foundation

/// One wait for the question that follows his answer. `heard` gets the Mac's reply, or nil when it failed or
/// `limit` passed first, and is called at most once: never after `stop()`.
@MainActor
final class BookFollowUpWait {
    /// The page waits this long and no longer.
    static let limit = Duration.seconds(12)

    private var heard: ((BookFollowUp?) -> Void)?
    private var tasks: [Task<Void, Never>] = []

    init(
        clock: @escaping (Duration) async throws -> Void, ask: @escaping () async throws -> BookFollowUp,
        heard: @escaping (BookFollowUp?) -> Void
    ) {
        self.heard = heard
        tasks = [
            Task { [weak self] in
                let reply = try? await ask()
                self?.end(with: reply)
            },
            Task { [weak self] in
                guard (try? await clock(Self.limit)) != nil else { return }
                self?.end(with: nil)
            },
        ]
    }

    /// Returns once nothing more can come of it.
    func finished() async { for task in tasks { await task.value } }

    func stop() {
        heard = nil
        tasks.forEach { $0.cancel() }
    }

    private func end(with reply: BookFollowUp?) {
        let heard = heard
        stop()
        heard?(reply)
    }
}
