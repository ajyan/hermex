import SwiftUI

// A review card's sources as drawers (DESIGN.md § Screens, The deck): his own words, his
// advisors' read and his saved quotes each show a title, how many, and a two-line taste, and
// open in place. A card reads on one screen and the rest is a tap away.

/// One drawer on a review card: a wash block with a header (a leading mark, a title and a count
/// or name), a short peek while shut, and its content when open.
struct ReviewDrawer<Lead: View, Peek: View, Content: View>: View {
    let title: String
    /// Beside the title: how many it holds ("4"), or who else ("+2 advisors").
    var note: String?
    /// What VoiceOver says in place of `note` ("4 entries" for "4").
    var spokenNote: String?
    let palette: DeckPalette
    /// Whether the drawer is open when the card first shows.
    var startsOpen = false
    @ViewBuilder var lead: () -> Lead
    @ViewBuilder var peek: () -> Peek
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nil until he taps: the drawer then follows him, not `startsOpen`.
    @State private var chosen: Bool?
    @ScaledMetric(relativeTo: .caption) private var markSize: CGFloat = ReviewDrawerMark.size

    private var isOpen: Bool { chosen ?? startsOpen }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { chosen = !isOpen }
            } label: {
                HStack(spacing: HXSpace.sm) {
                    lead()
                    Text(verbatim: title)
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.leading)
                    if let note {
                        Text(verbatim: note)
                            .font(AppFont.caption(weight: .medium))
                            .foregroundStyle(palette.secondaryInk)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Spacer(minLength: HXSpace.sm)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: HXSpace.rowCompact + 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .accessibilityLabel(Text(verbatim: [title, spokenNote ?? note].compactMap { $0 }.joined(separator: ", ")))
            .accessibilityValue(Text(verbatim: isOpen ? "Expanded" : "Collapsed"))
            .accessibilityAddTraits(.isHeader)

            if isOpen {
                content()
                    .padding(.bottom, HXSpace.md)
                    .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
            } else {
                peek()
                    .padding(.leading, markSize + HXSpace.sm)
                    .padding(.bottom, HXSpace.md)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, HXSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
    }
}

/// A drawer's leading mark: a symbol or a monogram on a small tile in the card's wash.
struct ReviewDrawerMark: View {
    var symbol: String?
    var text: String?
    let palette: DeckPalette

    /// The tile's side at the default text size; it grows with the text.
    static let size: CGFloat = 26
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = ReviewDrawerMark.size

    var body: some View {
        Group {
            if let symbol {
                Image(systemName: symbol).font(AppFont.caption(weight: .semibold))
            } else {
                Text(verbatim: text ?? "").font(AppFont.caption2(weight: .semibold)).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(palette.ink)
        .frame(width: side, height: side)
        .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Cuts a review's long text down for a card's front. The full text is always one tap away.
enum ReviewText {
    /// The opening of `text`, whole sentences only, within `maxWords`: an advisor's pull line, a
    /// card's gist. A first sentence longer than the limit is kept whole rather than cut mid-thought.
    static func lead(_ text: String, maxWords: Int = 25) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var end: String.Index?
        var words = 0
        trimmed.enumerateSubstrings(in: trimmed.startIndex..., options: [.bySentences, .localized]) { part, range, _, stop in
            let more = wordCount(part ?? "")
            guard more > 0 else { return }
            if end != nil, words + more > maxWords {
                stop = true
                return
            }
            end = range.upperBound
            words += more
        }
        guard let end else { return trimmed }
        // A slice of the text itself, so what it leaves out is exactly what follows.
        return String(trimmed[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether `lead(text)` left anything out.
    static func hasMore(_ text: String, than lead: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count > lead.count
    }

    static func wordCount(_ text: String) -> Int {
        var count = 0
        text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .localized, .substringNotRequired]) { _, _, _, _ in
            count += 1
        }
        return count
    }
}

/// A card's opening paragraph as a gist: its first sentence or two, with the rest behind "more".
struct ReviewGist: View {
    let text: String
    let palette: DeckPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAll = false

    var body: some View {
        let lead = ReviewText.lead(text)
        let hasMore = ReviewText.hasMore(text, than: lead)
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            Text(verbatim: showsAll || !hasMore ? text : lead)
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if hasMore {
                Button {
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { showsAll.toggle() }
                } label: {
                    Text(verbatim: showsAll ? "Less" : "More")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .frame(minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
            }
        }
    }
}
