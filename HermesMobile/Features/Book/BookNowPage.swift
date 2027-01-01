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
    /// The picture is her room: its wall is behind the clock, and its floor runs into the ground.
    var isIndoors = false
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
struct BookNowPage<Picture: View, Words: View, Main: View, Choices: View>: View {
    let weather: BookWeatherModel
    /// A page that shows the temperature also credits Apple (`BookWeatherRow`).
    let showsTemperature: Bool
    let keepsFoot: Bool
    let top: BookPageTop
    let pictureFade: CGFloat
    let wordsFade: CGFloat
    let wordsFillPage: Bool
    let least: CGFloat
    let microphone: (BookMoment) -> BookMicrophone?
    let openMenu: () -> Void
    /// He tapped the picture. A finger that moves turns the page or stirs the air instead.
    let tapPicture: (() -> Void)?
    /// The picture, and whether its air stirs now.
    @ViewBuilder let picture: (BookMoment, Bool) -> Picture
    @ViewBuilder let words: (BookMoment) -> Words
    /// The page's capsule, and the quiet choices under it (`BookPageLayout`).
    @ViewBuilder let main: (BookMoment) -> Main
    @ViewBuilder let choices: (BookMoment) -> Choices

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bookArrival) private var arrival
    @State private var clock: BookClock
    @GestureState private var isTouched = false
    @State private var tap = BookTap()

    init(
        weather: BookWeatherModel, showsTemperature: Bool, keepsFoot: Bool = false,
        top: BookPageTop = BookPageTop(), pictureFade: CGFloat = 160, wordsFade: CGFloat = BookPagePlan.wordsFade.upperBound, wordsFillPage: Bool = false,
        least: CGFloat = 0, microphone: @escaping (BookMoment) -> BookMicrophone? = { _ in nil },
        time: @escaping () -> Date, openMenu: @escaping () -> Void, tapPicture: (() -> Void)? = nil,
        @ViewBuilder picture: @escaping (BookMoment, Bool) -> Picture, @ViewBuilder words: @escaping (BookMoment) -> Words,
        @ViewBuilder main: @escaping (BookMoment) -> Main, @ViewBuilder choices: @escaping (BookMoment) -> Choices
    ) {
        self.weather = weather
        (self.wordsFade, self.least, self.microphone) = (wordsFade, least, microphone)
        (self.showsTemperature, self.keepsFoot, self.top, self.pictureFade) = (showsTemperature, keepsFoot, top, pictureFade)
        (self.openMenu, self.picture, self.words, self.wordsFillPage) = (openMenu, picture, words, wordsFillPage)
        (self.main, self.choices) = (main, choices)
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
        let palette = BookPalette(light: light, land: dayWords.land, isIndoors: top.isIndoors)
        let air = day.air(at: day.nowHour)
        let moment = BookMoment(day: day, words: dayWords, palette: palette, light: light, air: air)
        BookPageLayout(palette: palette, hasField: true, keepsFoot: keepsFoot, pictureFade: pictureFade, wordsFade: wordsFade, least: least, microphone: microphone(moment), wordsFillPage: wordsFillPage) { _ in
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
        } main: {
            main(moment)
        } choices: {
            choices(moment)
        }
        .bookBehindClock(top.isIndoors ? BookRoomLook.wall(day: light.day) : BookSky(light: light, air: air).behindClock)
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
        showsTemperature: Bool, keepsFoot: Bool = false, least: CGFloat = 0, microphone: @escaping (BookMoment) -> BookMicrophone? = { _ in nil },
        time: @escaping () -> Date, openMenu: @escaping () -> Void,
        @ViewBuilder words: @escaping (BookMoment) -> Words, @ViewBuilder main: @escaping (BookMoment) -> Main,
        @ViewBuilder choices: @escaping (BookMoment) -> Choices
    ) {
        self.init(weather: weather, showsTemperature: showsTemperature, keepsFoot: keepsFoot, least: least, microphone: microphone, time: time, openMenu: openMenu, picture: { moment, isStirring in
            BookWorldView(
                scene: scene, land: moment.words.land, light: moment.light, air: moment.air, lanterns: lanterns,
                isTodayLit: isTodayLit, hasTraces: hasTraces, isStirring: isStirring,
                spoken: moment.day.picture(of: scene, at: moment.day.nowHour, isTodayLit: isTodayLit, hasTraces: hasTraces)
            )
        }, words: words, main: main, choices: choices)
    }
}
