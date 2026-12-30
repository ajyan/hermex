import SwiftUI

/// The first page: the day outside, what matters about it, and six hours to slide through.
struct BookOpeningPage: View {
    let weather: BookWeatherModel
    /// Days he has written, each a light on the tree.
    var lanterns = 0
    /// The hour the page starts on, for a picture of it. Nil is now.
    let startingHour: Double?
    let openMenu: () -> Void
    let openToday: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var clock: BookClock

    /// `time` gives the time now. A test launch has its own.
    init(
        weather: BookWeatherModel, lanterns: Int = 0, time: @escaping () -> Date = { Date() }, startingHour: Double? = nil,
        openMenu: @escaping () -> Void, openToday: @escaping () -> Void
    ) {
        self.weather = weather
        self.lanterns = lanterns
        self.startingHour = startingHour
        self.openMenu = openMenu
        self.openToday = openToday
        _clock = State(initialValue: BookClock(time: time))
    }

    /// This reads nothing that moves with the hour, so the day is worked out only when it changes.
    var body: some View {
        let forecast: BookForecast? = switch weather.state {
        case .none: nil
        case .live(let forecast), .old(let forecast): forecast
        }
        let day = BookDay(now: clock.now, forecast: forecast, hemisphere: weather.hemisphere)
        BookOpeningHour(
            day: day, words: BookDayWords(day), clock: clock, weather: weather, lanterns: lanterns,
            openMenu: openMenu, openToday: openToday
        )
        .task {
            returnToNow()
            await weather.refresh()
        }
        .onDisappear { clock.reset() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            returnToNow()
            Task { await weather.refresh() }
        }
    }

    private func returnToNow() {
        clock.reset()
        if let startingHour { clock.hold(at: startingHour) }
    }
}

/// Follows the clock's hour, so only the scene is drawn again as it moves.
private struct BookOpeningHour: View {
    let day: BookDay
    let words: BookDayWords
    let clock: BookClock
    let weather: BookWeatherModel
    let lanterns: Int
    let openMenu: () -> Void
    let openToday: () -> Void

    var body: some View {
        BookOpeningScene(
            hour: clock.chosen ?? words.nowHour, day: day, dayWords: words, clock: clock, weather: weather,
            lanterns: lanterns, openMenu: openMenu, openToday: openToday
        )
    }
}

/// The page at one hour. `hour` animates, so while the sun drifts back every frame draws one whole hour:
/// its light, its ground and its text together.
private struct BookOpeningScene: View, Animatable {
    var hour: Double
    let day: BookDay
    let dayWords: BookDayWords
    let clock: BookClock
    let weather: BookWeatherModel
    let lanterns: Int
    let openMenu: () -> Void
    let openToday: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var hold: Hold?
    @State private var hasArrived = false
    @GestureState private var isTouched = false
    @ScaledMetric(relativeTo: .footnote) private var creditHeight: CGFloat = 13

    /// What a finger on the picture has hold of.
    private enum Hold {
        case air
        /// The sun, this far to the left of the finger.
        case sun(offset: CGFloat)
    }

    var animatableData: Double {
        get { hour }
        set { hour = newValue }
    }

    var body: some View {
        let light = day.light(at: hour), land = dayWords.land
        let palette = BookPalette(light: light, land: land)
        BookPageLayout(palette: palette) { scale in
            picture(light, land, scale)
        } top: { _ in
            labels
        } words: { scale in
            words(palette, isDay: light.isDay, scale)
        }
        // The animation is `hour` alone. Everything drawn from it changes at once.
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .contain)
        .task {
            // The air stirs once as the page opens, then settles.
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            hasArrived = true
        }
    }

    // MARK: Picture

    private func picture(_ light: BookLight, _ land: BookLand, _ scale: CGFloat) -> some View {
        BookWorldView(
            scene: .wide, land: land, light: light, air: day.air(at: hour), lanterns: lanterns,
            isStirring: isTouched || clock.isStirring || !hasArrived
        )
        .overlay {
            if clock.isAway { sunLabel(scale) }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($isTouched) { _, isTouched, _ in isTouched = true }
                .onChanged { drag($0, scale) }
        )
        .onChange(of: isTouched) { _, isTouched in
            // Also when the system takes the touch away.
            guard !isTouched else { return clock.touch() }
            if case .sun = hold { clock.release(reduceMotion: reduceMotion) }
            hold = nil
        }
    }

    private func drag(_ value: DragGesture.Value, _ scale: CGFloat) {
        guard let hold else {
            let sun = BookLight.sunPosition(hourFraction: hour)
            let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
            // A drag from the page's left edge opens the menu.
            let isSun = hypot(start.x - sun.x, start.y - sun.y) < 44 && value.startLocation.x > DrawerSettle.bookEdgeWidth
            hold = isSun ? .sun(offset: start.x - sun.x) : .air
            return
        }
        if case .sun(let offset) = hold {
            clock.slide(to: BookHoursStrip.hour(at: value.location.x / scale - offset))
        }
    }

    /// The hour and its temperature, following the sun.
    private func sunLabel(_ scale: CGFloat) -> some View {
        let sun = BookLight.sunPosition(hourFraction: hour)
        return Text([day.clock(at: hour), day.temperature(at: hour)].compactMap { $0 }.joined(separator: ", "))
            .font(AppFont.display(style: .subheadline))
            .fixedSize()
            .padding(.horizontal, HXSpace.md)
            .padding(.vertical, HXSpace.xs)
            .bookPill()
            .position(x: min(328, max(62, sun.x)) * scale, y: (sun.y + 50) * scale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Over the picture. At large text sizes the date goes under the menu button, where it has the whole width.
    private var labels: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HXSpace.sm) {
                menuButton
                dateLabel.fixedSize()
                Spacer(minLength: 0)
                temperature
            }
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                HStack(spacing: 0) {
                    menuButton
                    Spacer(minLength: HXSpace.sm)
                    temperature
                }
                dateLabel.fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, HXSpace.lg)
        .padding(.top, HXSpace.xs)
    }

    private var menuButton: some View {
        Button(action: openMenu) {
            Image(systemName: "line.3.horizontal")
                .font(AppFont.body(weight: .semibold))
                // The circle is a fixed size, so its mark stops growing with it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact)
                .bookPill()
        }
        .buttonStyle(.hxPress(.icon))
        .accessibilityLabel("Open menu")
        .accessibilitySortPriority(2)
    }

    /// VoiceOver reads the date and the weather now as one.
    private var dateLabel: some View {
        label(dayWords.dateLine)
            .accessibilityLabel(dayWords.spokenNow)
            .accessibilitySortPriority(5)
    }

    @ViewBuilder
    private var temperature: some View {
        if let temperature = day.temperature(at: hour) {
            label(temperature).fixedSize().accessibilityHidden(true)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(AppFont.display(style: .subheadline))
            .padding(.horizontal, HXSpace.md)
            .padding(.vertical, HXSpace.xs)
            .bookPill()
    }

    // MARK: Words

    private func words(_ palette: BookPalette, isDay: Bool, _ scale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                Text(dayWords.greeting)
                    .font(AppFont.display(style: .largeTitle, weight: .bold))
                Text(day.isNow(hour) ? dayWords.advice : day.reading(at: hour))
                    .font(AppFont.display(style: .body, weight: .medium))
            }
            .foregroundStyle(palette.text.color())
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Self.gutter)
            .accessibilityElement(children: .ignore)
            // VoiceOver keeps the line that matters. The hours speak for themselves.
            .accessibilityLabel("\(dayWords.greeting). \(dayWords.advice)")
            .accessibilitySortPriority(6)

            BookHoursStrip(day: day, words: dayWords, hour: hour, palette: palette, scale: scale, clock: clock)
                .padding(.top, HXSpace.sm)
                .accessibilitySortPriority(4)

            Button("Open today", action: openToday)
                .buttonStyle(.hxPrimary(.large))
                .padding(.horizontal, Self.gutter)
                .padding(.top, HXSpace.md)
                .accessibilitySortPriority(3)

            // Its place is kept while there is nothing to say, so weather arriving moves nothing.
            ZStack { foot(palette, isDay: isDay) }
                .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact)
                .padding(.horizontal, Self.gutter)
                .accessibilitySortPriority(1)
        }
    }

    /// A page's side margin (DESIGN.md § Space).
    private static let gutter: CGFloat = 26

    /// Under the action: whose weather it is and how old, or the way to have some.
    @ViewBuilder
    private func foot(_ palette: BookPalette, isDay: Bool) -> some View {
        switch weather.state {
        case .none:
            if weather.needsPermission {
                Button { Task { await weather.allowLocation() } } label: {
                    Text("Show the weather here")
                        .font(AppFont.display(style: .subheadline))
                        .foregroundStyle(palette.question.color())
                        .frame(minHeight: HXSpace.rowCompact)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.row))
            }
        case .live:
            credit(palette, isDay: isDay)
        case .old(let forecast):
            let age = Text("From \(forecast.fetchedTime(now: day.now))")
                .font(AppFont.display(style: .footnote))
                .foregroundStyle(palette.quiet.color())
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HXSpace.md) {
                    age.fixedSize()
                    credit(palette, isDay: isDay)
                }
                VStack(spacing: 0) {
                    age.padding(.top, HXSpace.sm)
                    credit(palette, isDay: isDay)
                }
            }
        }
    }

    /// Apple's mark, and the way to its sources.
    private func credit(_ palette: BookPalette, isDay: Bool) -> some View {
        let credit = weather.attribution
        return Button { openURL(credit.legalPageURL) } label: {
            let mark = AsyncImage(url: isDay ? credit.lightMarkURL : credit.darkMarkURL) { mark in
                mark.resizable().scaledToFit().frame(height: creditHeight)
            } placeholder: {
                Text(credit.serviceName)
            }
            let sources = Text("Data sources").underline()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HXSpace.sm) {
                    mark
                    sources
                }
                VStack(spacing: HXSpace.xs) {
                    mark
                    sources
                }
            }
            .font(AppFont.display(style: .footnote))
            .foregroundStyle(palette.quiet.color())
            .frame(minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityLabel("\(credit.serviceName), data sources")
        .accessibilityAddTraits(.isLink)
    }
}
