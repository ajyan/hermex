import SwiftUI

/// The day's six hours, each standing under the sun's place at that hour. Tap one or slide along them.
/// At the largest text sizes they stack as rows, which are tapped.
struct BookHoursStrip: View {
    let day: BookDay
    let words: BookDayWords
    let hour: Double
    let palette: BookPalette
    /// The page's points for one of the picture's.
    let scale: CGFloat
    let clock: BookClock

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.bookTouch) private var touch
    @GestureState private var isTouched = false

    /// Half of an hour's column, in the picture's points.
    private static let halfColumn: CGFloat = 26

    var body: some View {
        Group {
            if dynamicTypeSize >= .xxxLarge { rows } else { columns }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hours today")
        .accessibilityValue(day.spoken(at: hour))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: clock.step(1, in: words)
            case .decrement: clock.step(-1, in: words)
            @unknown default: break
            }
        }
    }

    /// The stop nearest the hour shown.
    private var chosenStop: Double? { words.stops.map(\.hour).min { abs($0 - hour) < abs($1 - hour) } }

    // MARK: Columns

    private var columns: some View {
        BookHoursLayout(centers: words.stops.map { Self.x(of: $0.hour) * scale }) {
            ForEach(words.stops) { stop in
                VStack(spacing: 1) {
                    mark(stop)
                    temperature(stop)
                    name(stop)
                }
                .padding(.vertical, HXSpace.sm)
                .frame(minHeight: 88)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous)
                .fill(palette.field.color())
                .frame(width: Self.halfColumn * 2 * scale)
                .offset(x: (Self.x(of: hour) - Self.halfColumn) * scale)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, isTouched, _ in isTouched = true }
                .onChanged { move($0, hasEnded: false) }
                .onEnded { value in
                    move(value, hasEnded: true)
                    clock.release(reduceMotion: reduceMotion)
                }
        )
        .onChange(of: isTouched) { _, isTouched in
            touch?.isTaken = isTouched
            // The gesture state also clears when the system takes the touch away.
            if isTouched { clock.touch() } else { clock.release(reduceMotion: reduceMotion) }
        }
    }

    private func move(_ value: DragGesture.Value, hasEnded: Bool) {
        let x = Self.touchedX(from: value.startLocation, to: value.location, hasEnded: hasEnded)
        if let x { clock.slide(to: Self.hour(at: x / scale)) }
    }

    /// Where on the strip a touch chooses its hour. A touch that starts at the page's left edge may be opening
    /// the menu, so it chooses nothing until it ends as a tap.
    static func touchedX(from start: CGPoint, to end: CGPoint, hasEnded: Bool) -> CGFloat? {
        guard start.x <= DrawerSettle.bookEdgeWidth else { return end.x }
        return hasEnded && hypot(end.x - start.x, end.y - start.y) < 10 ? start.x : nil
    }

    /// Where an hour stands in the picture, and the hour at a place in it.
    static func x(of hour: Double) -> CGFloat { BookLight.sunPosition(hourFraction: hour).x }

    static func hour(at x: CGFloat) -> Double {
        let first = Self.x(of: BookDay.path.lowerBound), last = Self.x(of: BookDay.path.upperBound)
        let share = min(1, max(0, (x - first) / (last - first)))
        return BookDay.path.lowerBound + (BookDay.path.upperBound - BookDay.path.lowerBound) * share
    }

    // MARK: Rows

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(words.stops) { stop in
                Button {
                    clock.slide(to: stop.hour)
                    clock.release(reduceMotion: reduceMotion)
                } label: {
                    HStack(spacing: HXSpace.md) {
                        name(stop)
                        Spacer(minLength: 0)
                        mark(stop)
                        temperature(stop)
                    }
                    .padding(.horizontal, HXSpace.md)
                    .frame(minHeight: HXSpace.rowCompact)
                    .background {
                        if stop.hour == chosenStop {
                            RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous).fill(palette.field.color())
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
            }
        }
        .padding(.horizontal, HXSpace.md)
    }

    // MARK: Parts

    @ViewBuilder
    private func mark(_ stop: BookDayWords.Stop) -> some View {
        if let kind = stop.mark {
            BookSkyMark(kind: kind, isSunUp: stop.isSunUp, palette: palette)
        }
    }

    @ViewBuilder
    private func temperature(_ stop: BookDayWords.Stop) -> some View {
        if let temperature = stop.temperature {
            Text(temperature)
                .font(AppFont.display(style: .callout))
                .foregroundStyle(palette.text.color())
                .fixedSize()
        }
    }

    private func name(_ stop: BookDayWords.Stop) -> some View {
        Text(stop.name)
            .font(AppFont.display(style: .footnote))
            .foregroundStyle((stop.hour == chosenStop ? palette.text : palette.quiet).color())
            .fixedSize()
    }
}

/// One hour's weather as a small mark.
private struct BookSkyMark: View {
    let kind: BookSkyKind
    let isSunUp: Bool
    let palette: BookPalette

    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(tints.0.color(), tints.1.color())
            .font(AppFont.title3())
            .frame(height: height)
    }

    private var symbol: String {
        switch kind {
        case .clear: isSunUp ? "sun.max.fill" : "moon.fill"
        case .someCloud: isSunUp ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .windy: "wind"
        case .fog: "cloud.fog.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.fill"
        }
    }

    private var tints: (BookTint, BookTint) {
        switch kind {
        case .clear: (palette.sun, palette.sun)
        case .windy: (palette.cloud, palette.cloud)
        case .someCloud, .storm: (palette.cloud, palette.sun)
        case .cloudy, .fog: (palette.cloud, palette.cloud)
        case .rain, .snow: (palette.cloud, palette.drop)
        }
    }
}

/// Places each hour with its middle at its own x, all as tall as the tallest.
private struct BookHoursLayout: Layout {
    let centers: [CGFloat]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, center) in zip(subviews, centers) {
            subview.place(at: CGPoint(x: bounds.minX + center, y: bounds.midY), anchor: .center, proposal: .unspecified)
        }
    }
}
