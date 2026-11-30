import SwiftUI

/// A person page's title block: monogram, name and a subtitle (the relationship, or the
/// person layout's "relationship · location · seen 6 days ago"), then a grid of the page's
/// facts (last contacted, birthday, location, industry; whichever exist). A page with the
/// person layout passes no facts: its chips carry them.
/// Dates read in the one Brain format (`BrainStyle.displayDate`); anything else shows as is.
struct BrainPersonCardView: View {
    private struct Fact {
        let label: String
        let value: String
    }

    let item: BrainItem
    private let subtitle: String
    /// Formatted once, never in `body`.
    private let facts: [Fact]
    @ScaledMetric(relativeTo: .title) private var monogramSide: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(item: BrainItem, facts: [BrainFact], subtitle: String? = nil) {
        self.item = item
        self.subtitle = subtitle ?? item.subtitle
        self.facts = facts
            .filter { !$0.label.isEmpty && !$0.value.isEmpty }
            .map { Fact(label: $0.label, value: BrainStyle.displayDate($0.value)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            HStack(alignment: .center, spacing: HXSpace.md) {
                BrainMonogram(name: item.title, size: monogramSide, font: AppFont.display(style: .title))
                VStack(alignment: .leading, spacing: HXSpace.xs) {
                    Text(verbatim: item.title)
                        .hxText(.readerTitle)
                        .accessibilityAddTraits(.isHeader)
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .hxText(.rowSubtitle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !facts.isEmpty {
                factGrid
            }
        }
    }

    private var factGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: HXSpace.md, alignment: .topLeading),
            count: BrainListLayout.columnCount(2, dynamicType: dynamicTypeSize)
        )
        return LazyVGrid(columns: columns, alignment: .leading, spacing: HXSpace.md) {
            // Facts arrive in a fixed server order, so position is a stable id.
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: HXSpace.xs) {
                    Text(verbatim: fact.label)
                        .hxText(.meta)
                    Text(verbatim: fact.value)
                        .hxText(.rowTitle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, HXSpace.cardInset)
        .hxClippedCard()
    }
}
