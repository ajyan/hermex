import SwiftUI

/// The day a page shows, at the time it is now.
struct BookMoment {
    let day: BookDay
    let words: BookDayWords
    let palette: BookPalette
    let light: BookLight
    let air: BookAir
    var isDay: Bool { light.isDay }
}

/// What the pages' pictures need to know of the weather: whether it is known, and which forecast they show.
struct BookOutlook: Equatable {
    /// A picture outside the book waits for nothing.
    var isKnown = true
    /// When the forecast was fetched.
    var forecast: Date?
}

extension EnvironmentValues {
    @Entry var bookOutlook = BookOutlook()
}

/// What is over a page's picture, where that isn't the menu and the date.
struct BookPageTop {
    /// In the date's place.
    var title: String?
    /// The first button closes the page instead of opening the menu.
    var closes = false
    /// At the far end.
    var more: AnyView?
}

/// Tells a tap from a finger on its way somewhere, also one that comes back to where it began.
@MainActor
final class BookTap {
    private static let slop: CGFloat = 10
    private var hasStrayed = false

    func moved(_ translation: CGSize) {
        // Each touch begins with no movement, also after one the system took away.
        if translation == .zero { hasStrayed = false }
        if hypot(translation.width, translation.height) > Self.slop { hasStrayed = true }
    }

    /// The finger is up. True when it was a tap.
    func ended(_ translation: CGSize) -> Bool {
        defer { hasStrayed = false }
        return !hasStrayed && hypot(translation.width, translation.height) <= Self.slop
    }
}

/// A page with its picture as it is now, and the page's own words. Coming back to the app brings
/// the light and the weather up to date.
struct BookNowPage<Picture: View, Words: View>: View {
    let weather: BookWeatherModel
    /// A page that shows the temperature also credits Apple (`BookPageFoot`).
    let showsTemperature: Bool
    let keepsFoot: Bool
    let top: BookPageTop
    let pictureFade: CGFloat
    let wordsFollowPicture: Bool
    let openMenu: () -> Void
    /// He tapped the picture. A finger that moves turns the page or stirs the air instead.
    let tapPicture: (() -> Void)?
    /// The picture, and whether its air stirs now.
    @ViewBuilder let picture: (BookMoment, Bool) -> Picture
    @ViewBuilder let words: (BookMoment) -> Words

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bookArrival) private var arrival
    @State private var clock: BookClock
    @GestureState private var isTouched = false
    @State private var tap = BookTap()

    init(
        weather: BookWeatherModel, showsTemperature: Bool, keepsFoot: Bool = false,
        top: BookPageTop = BookPageTop(), pictureFade: CGFloat = 160, wordsFollowPicture: Bool = false,
        time: @escaping () -> Date, openMenu: @escaping () -> Void, tapPicture: (() -> Void)? = nil,
        @ViewBuilder picture: @escaping (BookMoment, Bool) -> Picture, @ViewBuilder words: @escaping (BookMoment) -> Words
    ) {
        self.weather = weather
        (self.showsTemperature, self.keepsFoot, self.top, self.pictureFade) = (showsTemperature, keepsFoot, top, pictureFade)
        (self.openMenu, self.picture, self.words, self.wordsFollowPicture) = (openMenu, picture, words, wordsFollowPicture)
        self.tapPicture = tapPicture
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
        let moment = BookMoment(day: day, words: dayWords, palette: palette, light: light, air: day.air(at: day.nowHour))
        BookPageLayout(palette: palette, hasField: true, keepsFoot: keepsFoot, pictureFade: pictureFade, wordsFollowPicture: wordsFollowPicture) { _ in
            picture(moment, isTouched)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouched) { _, isTouched, _ in isTouched = true }
                    .onChanged { tap.moved($0.translation) }
                    .onEnded { if tap.ended($0.translation) { tapPicture?() } }
            )
        } top: { _ in
            BookPageLabels(
                words: dayWords, temperature: showsTemperature ? day.temperature(at: day.nowHour) : nil, top: top, openMenu: openMenu
            )
        } words: { _ in
            words(moment)
                .padding(.horizontal, BookPageParts.gutter)
        }
        .environment(\.bookOutlook, weather.outlook)
        .accessibilityElement(children: .contain)
        .task(id: arrival.isUp) {
            // While the page turns, nothing on it changes.
            guard arrival.isUp else { return }
            clock.reset()
            await weather.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            clock.reset()
            Task { await weather.refresh() }
        }
    }
}

extension BookNowPage where Picture == BookWorldView {
    /// A page whose picture is a scene of the world outside.
    init(
        weather: BookWeatherModel, scene: BookScene = .wide, lanterns: Int, isTodayLit: Bool, hasTraces: Bool = false,
        showsTemperature: Bool, keepsFoot: Bool = false, time: @escaping () -> Date, openMenu: @escaping () -> Void,
        @ViewBuilder words: @escaping (BookMoment) -> Words
    ) {
        self.init(weather: weather, showsTemperature: showsTemperature, keepsFoot: keepsFoot, time: time, openMenu: openMenu, picture: { moment, isStirring in
            BookWorldView(
                scene: scene, land: moment.words.land, light: moment.light, air: moment.air, lanterns: lanterns,
                isTodayLit: isTodayLit, hasTraces: hasTraces, isStirring: isStirring,
                spoken: moment.day.picture(of: scene, at: moment.day.nowHour, isTodayLit: isTodayLit, hasTraces: hasTraces)
            )
        }, words: words)
    }
}
