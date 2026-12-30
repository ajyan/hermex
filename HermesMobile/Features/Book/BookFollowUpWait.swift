import Foundation

/// One wait for the question that follows his answer. `heard` gets the Mac's reply, or nil when it failed or
/// `limit` passed first, and is called at most once: never after `leave()`. After either, a reply that comes yet counts
/// only for having heard something hard (`heardHard`). After `stop()` nothing counts.
@MainActor
final class BookFollowUpWait {
    /// The page waits this long and no longer.
    static let limit = Duration.seconds(12)

    private var heard: ((BookFollowUp?) -> Void)?
    private var heardHard: (() -> Void)?
    private var tasks: [Task<Void, Never>] = []

    init(
        clock: @escaping (Duration) async throws -> Void, ask: @escaping () async throws -> BookFollowUp,
        heard: @escaping (BookFollowUp?) -> Void, heardHard: @escaping () -> Void
    ) {
        (self.heard, self.heardHard) = (heard, heardHard)
        tasks = [
            Task { [weak self] in
                let reply = try? await ask()
                self?.replied(reply)
            },
            Task { [weak self] in
                guard (try? await clock(Self.limit)) != nil else { return }
                self?.end(with: nil)
            },
        ]
    }

    /// Returns once nothing more can come of it.
    func finished() async { for task in tasks { await task.value } }

    /// The page no longer waits.
    func leave() {
        heard = nil
        tasks.last?.cancel()
    }

    func stop() {
        (heard, heardHard) = (nil, nil)
        tasks.forEach { $0.cancel() }
    }

    private func replied(_ reply: BookFollowUp?) {
        if heard != nil { return end(with: reply) }
        let heardHard = heardHard
        stop()
        if reply?.hard == true { heardHard?() }
    }

    private func end(with reply: BookFollowUp?) {
        let heard = heard
        leave()
        heard?(reply)
    }
}
