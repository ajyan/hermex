import SwiftUI

/// The day's six hours, evenly across the page's text. A light tile goes along them with the sun. Tap one or slide along
/// them. At the largest text sizes they are three rows, which are tapped.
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
    /// Half of an hour's words, so that the first and the last end at the margins.
    @ScaledMetric(relativeTo: .footnote) private var halfName: CGFloat = 18

    private static let tile: CGFloat = 52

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

    /// The stop nearest the hour shown, of those on the page.
    private func chosen(of stops: [BookDayWords.Stop]) -> Double? { stops.map(\.hour).min { abs($0 - hour) < abs($1 - hour) } }

    // MARK: Columns

    private var places: BookHourPlaces {
        let inset = BookPageParts.gutter + halfName
        return BookHourPlaces(hours: words.stops.map(\.hour), from: inset, to: BookArt.size.width * scale - inset)
    }

    private var columns: some View {
        let places = places, chosen = chosen(of: words.stops)
        // Without weather an hour is only its name, in one low row.
        let hasWeather = words.stops.contains { $0.mark != nil || $0.temperature != nil }
        return BookHoursLayout(centers: places.centers) {
            ForEach(words.stops) { stop in
                VStack(spacing: 1) {
                    mark(stop)
                    temperature(stop)
                    name(stop, isChosen: stop.hour == chosen)
                }
                .padding(.vertical, HXSpace.sm)
                .frame(minHeight: hasWeather ? 88 : HXSpace.rowCompact)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous)
                .fill(palette.field.color())
                .frame(width: max(Self.tile, halfName * 2 + HXSpace.lg))
                .offset(x: places.x(of: hour) - max(Self.tile, halfName * 2 + HXSpace.lg) / 2)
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
        if let x { clock.slide(to: places.hour(at: x)) }
    }

    /// Where on the strip a touch chooses its hour. A touch that starts at the page's left edge may be opening
    /// the menu, so it chooses nothing until it ends as a tap.
    static func touchedX(from start: CGPoint, to end: CGPoint, hasEnded: Bool) -> CGFloat? {
        guard start.x <= DrawerSettle.bookEdgeWidth else { return end.x }
        return hasEnded && hypot(end.x - start.x, end.y - start.y) < 10 ? start.x : nil
    }

    /// Where the sun stands in the picture at an hour, and the hour at a place on its path.
    static func x(of hour: Double) -> CGFloat { BookLight.sunPosition(hourFraction: hour).x }

    static func hour(at x: CGFloat) -> Double {
        let first = Self.x(of: BookDay.path.lowerBound), last = Self.x(of: BookDay.path.upperBound)
        let share = min(1, max(0, (x - first) / (last - first)))
        return BookDay.path.lowerBound + (BookDay.path.upperBound - BookDay.path.lowerBound) * share
    }

    // MARK: Rows

    private var rows: some View {
        let stops = words.nearStops, chosen = chosen(of: stops)
        return VStack(spacing: 0) {
            ForEach(stops) { stop in
                Button {
                    clock.slide(to: stop.hour)
                    clock.release(reduceMotion: reduceMotion)
                } label: {
                    HStack(spacing: HXSpace.md) {
                        name(stop, isChosen: stop.hour == chosen)
                        Spacer(minLength: 0)
                        mark(stop)
                        temperature(stop)
                    }
                    .padding(.horizontal, HXSpace.md)
                    .frame(minHeight: HXSpace.rowCompact)
                    .background {
                        if stop.hour == chosen {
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

    private func name(_ stop: BookDayWords.Stop, isChosen: Bool) -> some View {
        Text(stop.name)
            .font(AppFont.display(style: .footnote))
            .foregroundStyle((isChosen ? palette.text : palette.quiet).color())
            .fixedSize()
    }
}

/// Where the strip's hours stand, evenly from the first to the last, and any hour between two of them.
struct BookHourPlaces {
    private let hours: [Double]
    let centers: [CGFloat]

    init(hours: [Double], from first: CGFloat, to last: CGFloat) {
        self.hours = hours
        centers = hours.indices.map { first + (last - first) * CGFloat($0) / CGFloat(max(1, hours.count - 1)) }
    }

    /// Before the first and after the last it stays at that end.
    func x(of hour: Double) -> CGFloat { Self.along(hour, hours, centers.map(Double.init)) }
    func hour(at x: CGFloat) -> Double { Self.along(x, centers.map(Double.init), hours) }

    private static func along(_ value: Double, _ from: [Double], _ to: [Double]) -> Double {
        guard let first = from.first, let last = from.last, value > first else { return to.first ?? 0 }
        guard value < last, let next = from.firstIndex(where: { $0 > value }) else { return to.last ?? 0 }
        return to[next - 1] + (to[next] - to[next - 1]) * (value - from[next - 1]) / (from[next] - from[next - 1])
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
