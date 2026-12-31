import SwiftUI

/// The question page's picture: close on the tree, or from further back when any question the day may ask leaves too
/// little room for all of it (`BookFraming`). It goes by the longest of them with an empty field, so it is the same
/// through the whole page.
struct BookTreePicture: View {
    let askings: [BookModel.Asking]
    let moment: BookMoment
    let lanterns: Int
    let isTodayLit: Bool
    let isStirring: Bool
    @Environment(\.bookPageHeight) private var pageHeight
    /// From the question to the page's foot: the empty field, the microphone and the quiet words under them.
    @ScaledMetric(relativeTo: .body) private var underQuestion: CGFloat = 305

    var body: some View {
        BookRoomAbove(pageHeight: pageHeight, underQuestion: underQuestion) {
            GeometryReader { proxy in
                let scale = proxy.size.width / BookArt.size.width
                picture(BookFraming(room: proxy.size.height / max(scale, 0.01)), scale)
                    .frame(width: proxy.size.width, height: BookArt.size.height * scale, alignment: .top)
            }
            // Only measured, never seen or read. Not `.hidden()`: under it, text that VoiceOver may start on measures as nothing.
            ForEach(Array(askings.enumerated()), id: \.offset) { _, asking in
                VStack(alignment: .leading, spacing: HXSpace.sm) {
                    if let lead = asking.lead { BookBefore(lead: lead, palette: moment.palette, isFirst: false) }
                    BookAsk(question: asking.question, palette: moment.palette, isFirst: false)
                }
                .padding(.horizontal, BookPageParts.gutter)
                .opacity(0).accessibilityHidden(true).allowsHitTesting(false)
            }
        }
    }

    private func picture(_ framing: BookFraming, _ scale: CGFloat) -> some View {
        BookWorldView(
            scene: framing.scene, lift: framing.lift, land: moment.words.land, light: moment.light, air: moment.air,
            lanterns: lanterns, isTodayLit: isTodayLit, isStirring: isStirring,
            spoken: moment.day.picture(of: framing.scene, at: moment.day.nowHour, isTodayLit: isTodayLit)
        )
        .overlay(alignment: .top) {
            // From far back the land is painted down to 217. A shorter question may leave more than that in view.
            if framing.scene == .far {
                VStack(spacing: 0) {
                    LinearGradient(colors: [moment.palette.ground.color(0), moment.palette.ground.color()], startPoint: .top, endPoint: .bottom)
                        .frame(height: 55 * scale)
                    moment.palette.ground.color()
                }
                .padding(.top, (160 + framing.lift) * scale)
                .allowsHitTesting(false)
            }
        }
    }
}

/// Offers its first view the room that the tallest of the others leaves above it on the page.
private struct BookRoomAbove: Layout {
    let pageHeight: CGFloat
    let underQuestion: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: BookArt.size)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let across = ProposedViewSize(width: bounds.width, height: nil), questions = subviews.dropFirst()
        let tallest = questions.map { $0.sizeThatFits(across).height }.max() ?? 0
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: max(0, pageHeight - underQuestion - tallest)))
        for question in questions { question.place(at: bounds.origin, proposal: across) }
    }
}
