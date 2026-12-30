import SwiftUI

/// The day's six hours, each standing under the sun's place at that hour. Tap one or slide along them.
/// At the largest text sizes they stack as rows, which are tapped.
struct BookHoursStrip: View {
    let day: BookDay
    let hour: Double
    let palette: BookPalette
    /// The page's points for one of the picture's.
    let scale: CGFloat
    let clock: BookClock

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
            case .increment: clock.step(1, on: day)
            case .decrement: clock.step(-1, on: day)
            @unknown default: break
            }
        }
    }

    /// The stop nearest the hour shown.
    private var chosenStop: Double? { day.stops.min { abs($0 - hour) < abs($1 - hour) } }

    // MARK: Columns

    private var columns: some View {
        BookHoursLayout(centers: day.stops.map { Self.x(of: $0) * scale }) {
            ForEach(day.stops, id: \.self) { stop in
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
                .onChanged { value in
                    // A drag from the page's left edge opens the menu, so here it is only a tap.
                    let isMenus = value.startLocation.x <= DrawerSettle.bookEdgeWidth
                    clock.slide(to: Self.hour(at: (isMenus ? value.startLocation : value.location).x / scale))
                }
                .onEnded { _ in clock.release(reduceMotion: reduceMotion) }
        )
        .onChange(of: isTouched) { _, isTouched in
            // The gesture state also clears when the system takes the touch away.
            if !isTouched { clock.release(reduceMotion: reduceMotion) }
        }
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
            ForEach(day.stops, id: \.self) { stop in
                Button {
                    clock.slide(to: stop)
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
                        if stop == chosenStop {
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
    private func mark(_ stop: Double) -> some View {
        if let kind = day.mark(at: stop) {
            BookSkyMark(kind: kind, isSunUp: day.light(at: stop).isSunUp, palette: palette)
        }
    }

    @ViewBuilder
    private func temperature(_ stop: Double) -> some View {
        if let temperature = day.temperature(at: stop) {
            Text(temperature)
                .font(AppFont.display(style: .callout, weight: .bold))
                .foregroundStyle(palette.text.color())
                .fixedSize()
        }
    }

    private func name(_ stop: Double) -> some View {
        Text(day.clock(at: stop))
            .font(AppFont.display(style: .footnote))
            .foregroundStyle((stop == chosenStop ? palette.text : palette.quiet).color())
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
