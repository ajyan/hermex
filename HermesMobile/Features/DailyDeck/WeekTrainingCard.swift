import Observation
import SwiftUI

/// Hulcher's proposals on the Sunday review's training card. A decision hides the proposal at once and
/// brings it back, with a note, if the Body API doesn't take it. It lives on the deck's view model, so
/// a card the stack redraws keeps what was decided. Without a client the proposals are read-only.
@MainActor
@Observable
final class WeekTrainingModel {
    /// Proposal ids decided on this screen, hidden from the card.
    private(set) var decided: Set<String> = []
    /// Proposal ids with a decision in flight; further taps on them are ignored.
    private(set) var deciding: Set<String> = []
    /// Why the last decision didn't take; cleared by the next one.
    private(set) var error: String?
    /// The ids Body home still lists as pending, once read; nil until then. The deck file never changes
    /// after Sunday, so this is what tells a proposal decided earlier (or on the Body tab) from a new one.
    private(set) var pendingOnServer: Set<String>?

    @ObservationIgnored private let client: (any BodyDataClient)?

    init(client: (any BodyDataClient)?) { self.client = client }

    var canDecide: Bool { client != nil }

    /// The proposals still waiting on an answer.
    func visible(_ proposals: [BodyProposal]) -> [BodyProposal] {
        proposals.filter { $0.isPending && !decided.contains($0.id) && pendingOnServer?.contains($0.id) ?? true }
    }

    /// Reads which proposals are still pending on the server. A failed read leaves the card as the deck wrote it.
    func reconcile() async {
        guard let client, let home = try? await client.home() else { return }
        pendingOnServer = Set(home.proposals.map(\.id))
    }

    func decide(_ proposal: BodyProposal, accept: Bool) async {
        guard let client, !deciding.contains(proposal.id), !decided.contains(proposal.id) else { return }
        deciding.insert(proposal.id)
        decided.insert(proposal.id)
        error = nil
        defer { deciding.remove(proposal.id) }
        do {
            _ = try await client.decide(proposalID: proposal.id, accept: accept)
        } catch {
            if BodyProposal.isAlreadyDecided(error) { return }
            // Roll back even when cancelled, so a dismissed screen never loses the proposal.
            decided.remove(proposal.id)
            if !(error is CancellationError), (error as? URLError)?.code != .cancelled {
                let message = "Couldn't save that. Try again."
                self.error = message
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }
}

/// The Sunday review's training card: Hulcher's headline, the week's lifting in numbers (pounds lifted, time, the
/// lifts that went up; e28ba62e11a9), his one line, then each proposal as a compact `CoachProposalCard` (Use,
/// Not now). The days trained and active minutes stay on the Body value card, drawn once. A card from before
/// the numbers keeps its bullets. Its kind label stands in for the corner mark, as on the deck's other act cards.
struct WeekTrainingCard: View {
    let card: DeckCard
    let palette: DeckPalette
    let model: WeekTrainingModel

    var body: some View {
        let proposals = model.visible(card.proposals)
        VStack(alignment: .leading, spacing: 0) {
            DeckKindLabel(symbol: palette.symbol, text: "Training · this week", ink: palette.secondaryInk)
            Text(verbatim: card.headline ?? card.title ?? "The week's training")
                .font(AppFont.display(style: .title2, weight: .semibold))
                .foregroundStyle(palette.headline(for: card.headline ?? card.title ?? ""))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            if let stats = card.trainingStats {
                numbers(stats).padding(.top, 16)
                ForEach(Array(card.bullets.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                }
            } else if !card.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(card.bullets.enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "•").accessibilityHidden(true)
                            Text(verbatim: bullet).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(AppFont.body())
                        .foregroundStyle(Color.hxTextPrimary)
                    }
                }
                .padding(.top, 14)
            }
            if !proposals.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(proposals) { proposal in
                        Rectangle().fill(palette.ink.opacity(0.12)).frame(height: 0.5)
                        row(proposal)
                    }
                }
                .padding(.top, 18)
            }
            if let error = model.error {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(AppFont.footnote(weight: .medium))
                    .foregroundStyle(Color.hxDanger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            DeckFootnote(card: card, palette: palette)
        }
        .task(id: card.id) { await model.reconcile() }
    }

    /// The tiles, then the lifts that went up as tiles under "Went up".
    private func numbers(_ stats: DeckTrainingStats) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if !stats.tiles.isEmpty {
                MonthNumberTiles(tiles: stats.tiles, palette: palette)
            }
            if !stats.improved.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "Went up")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                        .accessibilityAddTraits(.isHeader)
                    MonthNumberTiles(tiles: stats.improved.map(\.tile), palette: palette)
                }
            }
        }
    }

    /// Hulcher's proposal as Body home and the finish screen draw it, in this card's paper.
    private func row(_ proposal: BodyProposal) -> some View {
        CoachProposalCard(
            proposal: proposal, style: .compact, paper: palette.colors,
            isBusy: model.deciding.contains(proposal.id), canDecide: model.canDecide,
            use: { Task { await model.decide(proposal, accept: true) } },
            notNow: { Task { await model.decide(proposal, accept: false) } },
            ask: nil)
            .padding(.vertical, 12)
    }
}
