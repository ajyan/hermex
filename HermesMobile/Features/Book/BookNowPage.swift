import SwiftUI

/// The day a page shows, at the time it is now.
struct BookMoment {
    let day: BookDay
    let words: BookDayWords
    let palette: BookPalette
    let isDay: Bool
}

/// A page with its scene as it is now, and the page's own words. Coming back to the app brings
/// the light and the weather up to date.
struct BookNowPage<Words: View>: View {
    let weather: BookWeatherModel
    let scene: BookScene
    let lanterns: Int
    let isTodayLit: Bool
    let hasTraces: Bool
    /// A page that shows the temperature also credits Apple (`BookPageFoot`).
    let showsTemperature: Bool
    let keepsFoot: Bool
    let openMenu: () -> Void
    @ViewBuilder let words: (BookMoment) -> Words

    @Environment(\.scenePhase) private var scenePhase
    @State private var clock: BookClock
    @State private var hasArrived = false
    @GestureState private var isTouched = false

    init(
        weather: BookWeatherModel, scene: BookScene = .wide, lanterns: Int, isTodayLit: Bool, hasTraces: Bool = false,
        showsTemperature: Bool, keepsFoot: Bool = false, time: @escaping () -> Date, openMenu: @escaping () -> Void,
        @ViewBuilder words: @escaping (BookMoment) -> Words
    ) {
        (self.weather, self.scene, self.lanterns) = (weather, scene, lanterns)
        (self.isTodayLit, self.hasTraces, self.keepsFoot) = (isTodayLit, hasTraces, keepsFoot)
        (self.showsTemperature, self.openMenu, self.words) = (showsTemperature, openMenu, words)
        _clock = State(initialValue: BookClock(time: time))
    }

    var body: some View {
        let forecast: BookForecast? = switch weather.state {
        case .none: nil
        case .live(let forecast), .old(let forecast): forecast
        }
        let day = BookDay(now: clock.now, forecast: forecast, hemisphere: weather.hemisphere)
        let dayWords = BookDayWords(day), light = day.light(at: day.nowHour)
        let palette = BookPalette(light: light, land: dayWords.land)
        let moment = BookMoment(day: day, words: dayWords, palette: palette, isDay: light.isDay)
        BookPageLayout(palette: palette, hasField: true, keepsFoot: keepsFoot) { _ in
            BookWorldView(
                scene: scene, land: dayWords.land, light: light, air: day.air(at: day.nowHour), lanterns: lanterns,
                isTodayLit: isTodayLit, hasTraces: hasTraces, isStirring: isTouched || !hasArrived,
                spoken: day.picture(of: scene, at: day.nowHour, isTodayLit: isTodayLit, hasTraces: hasTraces)
            )
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($isTouched) { _, isTouched, _ in isTouched = true })
        } top: { _ in
            BookPageLabels(
                words: dayWords, temperature: showsTemperature ? day.temperature(at: day.nowHour) : nil, openMenu: openMenu
            )
        } words: { _ in
            words(moment)
                .padding(.horizontal, BookPageParts.gutter)
        }
        .accessibilityElement(children: .contain)
        .task {
            clock.reset()
            await weather.refresh()
        }
        .task {
            // The air stirs once as the page opens, then settles.
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            hasArrived = true
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            clock.reset()
            Task { await weather.refresh() }
        }
    }
}
