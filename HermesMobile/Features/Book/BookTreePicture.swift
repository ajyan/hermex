import SwiftUI

/// The question page's picture: close on the tree, or from further back when anything the day may put under it leaves too
/// little room for all of it (`BookFraming`). It goes by the longest question with an empty field, and once he has answered
/// by his words with what follows them, so it stands as it is until then.
struct BookTreePicture: View {
    let askings: [BookModel.Asking]
    /// What he said, once he has.
    var answer: Answer?
    let moment: BookMoment
    let lanterns: Int
    let isTodayLit: Bool
    let isStirring: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// From the question to the page's foot, at the ordinary text size: `BookUnderQuestion` with an empty field, the
    /// foot, and the room under it.
    static let underQuestion: CGFloat = 326
    @ScaledMetric(relativeTo: .body) private var underQuestion: CGFloat = Self.underQuestion

    struct Answer: Equatable {
        var words: [String]
        /// The question after it, while it is there or may still come.
        var followUp: String?
    }

    var body: some View {
        BookFramed { room in
            // The largest words need the room more.
            BookFraming(room: typeSize.isAccessibilitySize ? BookFraming.largeTypeRoom : room)
        } picture: { framing in
            BookWorldView(
                scene: framing.scene, lift: framing.lift, land: moment.words.land, light: moment.light, air: moment.air,
                lanterns: lanterns, isTodayLit: isTodayLit, isStirring: isStirring,
                spoken: moment.day.picture(of: framing.scene, at: moment.day.nowHour, isTodayLit: isTodayLit)
            )
        } measured: {
            ForEach(Array(askings.enumerated()), id: \.offset) { _, asking in
                BookAsking(lead: asking.lead, question: asking.question, palette: moment.palette, isFirst: false)
                    .padding(.bottom, underQuestion)
            }
            if let answer {
                VStack(alignment: .leading, spacing: HXSpace.sm) {
                    ForEach(Array(answer.words.enumerated()), id: \.offset) { _, words in BookKeptShape(text: words) }
                    if let followUp = answer.followUp {
                        BookAsk(question: followUp, palette: moment.palette, isFirst: false).padding(.bottom, underQuestion)
                    } else {
                        BookPlainLine(text: " ", palette: moment.palette).padding(.bottom, BookPageParts.footHeight + HXSpace.md)
                    }
                }
                .padding(.top, HXSpace.sm)
            }
        }
    }
}

/// The picture of a page with the whole house and tree: as it is, or from further back when what he has said leaves too
/// little room for them.
struct BookHousePicture<Words: View>: View {
    let moment: BookMoment
    let lanterns: Int
    let isTodayLit: Bool
    let isStirring: Bool
    /// What stands under it, only to be measured.
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        BookFramed { room in
            BookFraming(wideRoom: typeSize.isAccessibilitySize ? BookFraming.largeTypeRoom : room)
        } picture: { framing in
            BookWorldView(
                scene: framing.scene, lift: framing.lift, land: moment.words.land, light: moment.light, air: moment.air,
                lanterns: lanterns, isTodayLit: isTodayLit, isStirring: isStirring,
                spoken: moment.day.picture(of: framing.scene, at: moment.day.nowHour, isTodayLit: isTodayLit)
            )
        } measured: {
            VStack(alignment: .leading, spacing: HXSpace.sm) { words }
                .padding(.top, HXSpace.sm)
                .padding(.bottom, BookPageParts.footHeight + HXSpace.md)
        }
    }
}

/// His saved words as tall as `BookKeptWords` has them.
struct BookKeptShape: View {
    let text: String
    var time: String?

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.xxs) {
            if let time { Text(time).font(AppFont.display(style: .footnote)) }
            Text(text).bookHisWords().fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, HXSpace.sm)
        .padding(.trailing, HXSpace.rowCompact)
    }
}

/// A picture framed by the room that the tallest of some views leaves above it on the page.
private struct BookFramed<Picture: View, Measured: View>: View {
    let framing: (_ room: CGFloat) -> BookFraming
    @ViewBuilder let picture: (BookFraming) -> Picture
    /// Each reaches from its words' top to the foot of the page.
    @ViewBuilder let measured: Measured
    @Environment(\.bookPageHeight) private var pageHeight

    var body: some View {
        BookRoomAbove(pageHeight: pageHeight) {
            GeometryReader { proxy in
                let scale = proxy.size.width / BookArt.size.width
                picture(framing(proxy.size.height / max(scale, 0.01)))
                    .frame(width: proxy.size.width, height: BookArt.size.height * scale, alignment: .top)
            }
            // Only measured, never seen or read. Not `.hidden()`: under it, text that VoiceOver may start on measures as nothing.
            measured
                .padding(.horizontal, BookPageParts.gutter)
                .opacity(0).accessibilityHidden(true).allowsHitTesting(false)
        }
    }
}

/// Offers its first view the room that the tallest of the others leaves above it on the page.
private struct BookRoomAbove: Layout {
    let pageHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: BookArt.size)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let across = ProposedViewSize(width: bounds.width, height: nil), others = subviews.dropFirst()
        let tallest = others.map { $0.sizeThatFits(across).height }.max() ?? 0
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: max(0, pageHeight - tallest)))
        for other in others { other.place(at: bounds.origin, proposal: across) }
    }
}
