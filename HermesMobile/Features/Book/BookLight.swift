import CoreGraphics
import Foundation

/// What the sky is doing. Every value runs 0...1. Snow lying on the ground is the land's (`BookLand.winterSnow`).
struct BookAir: Codable, Equatable {
    var cloud = 0.0
    var rain = 0.0
    var snow = 0.0
    var fog = 0.0
    var wind = 0.0
    var storm = 0.0

    /// 1 in still, dry air, down to 0 in any real rain, snow or wind.
    var calm: Double { 1 - BookLight.eased(max(rain, snow, wind, storm) / 0.35) }
}

/// The light at one moment, from the day's own sunrise and sunset.
struct BookLight: Equatable {
    /// 0 at night, 1 in full day.
    let day: Double
    /// The low warm light of sunrise and sunset.
    let gold: Double
    /// Whether the sun is in the sky. Otherwise the moon is.
    let isSunUp: Bool
    /// The hour where the reader is, with its fraction: 7.4 is 7:24.
    let hour: Double
    /// Where the sun stands in the whole scene (`BookArt.size`), or the moon after it.
    private(set) var sunOrMoon: CGPoint

    /// The same light through her window. Her mobile hangs before it, so the moon comes up and goes down between the
    /// pieces and stands under them, never behind one.
    var inHerWindow: BookLight {
        guard !isSunUp else { return self }
        var light = self
        light.sunOrMoon = CGPoint(x: 243, y: max(253, sunOrMoon.y))
        return light
    }

    /// Picks the colors of the whole page, ground and text together.
    var isDay: Bool { day > 0.5 }

    /// `timeZone` is the reader's place. The sun times may belong to another day, such as yesterday's saved
    /// forecast: both move by whole calendar days there, keeping their clock times, to the days around `date`.
    /// The light follows whichever sunrise or sunset is nearest, so it never jumps at midnight.
    init(at date: Date, sunrise: Date, sunset: Date, timeZone: TimeZone = .current) {
        let calendar = Self.calendar(timeZone)
        let suns = Self.suns(around: date, sunrise: sunrise, sunset: sunset, calendar: calendar)
        let height = Self.sunHeight(at: date, suns)
        day = Self.eased((height + 0.14) / 0.42)
        gold = exp(-pow((height - 0.05) / 0.2, 2))
        isSunUp = height > -0.05
        let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
        hour = Double(clock.hour ?? 0) + Double(clock.minute ?? 0) / 60 + Double(clock.second ?? 0) / 3600
        sunOrMoon = CGPoint(x: Self.x(of: hour), y: Self.y(at: isSunUp ? height : Self.moonHeight(at: date, suns)))
    }

    /// The light where no sunrise and sunset are known: no location, or a polar day or night. It uses
    /// typical local times for the season: winter 7:00 and 17:00, spring and autumn 6:30 and 18:30,
    /// summer 5:30 and 20:30.
    static func typical(at date: Date, hemisphere: BookLand.Hemisphere = .northern, timeZone: TimeZone = .current) -> BookLight {
        let calendar = calendar(timeZone)
        let sunrise: (hour: Int, minute: Int), sunset: (hour: Int, minute: Int)
        switch BookLand.for(date: date, hemisphere: hemisphere, snowOnGround: false, calendar: calendar) {
        case .winterBare, .winterSnow: (sunrise, sunset) = ((7, 0), (17, 0))
        case .spring, .autumn: (sunrise, sunset) = ((6, 30), (18, 30))
        case .summer: (sunrise, sunset) = ((5, 30), (20, 30))
        }
        func today(_ time: (hour: Int, minute: Int)) -> Date {
            calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: date) ?? date
        }
        return BookLight(at: date, sunrise: today(sunrise), sunset: today(sunset), timeZone: timeZone)
    }

    /// How far across the whole scene the sun or moon stands at an hour of the day, such as 7.4. The path runs from 6 AM
    /// to 11 PM, over the hours at the foot of the picture, and holds at its ends.
    static func x(of hour: Double) -> CGFloat {
        34 + 322 * (min(23, max(6, hour)) - 6) / 17
    }

    /// Half of the sun's or moon's width.
    static let discRadius: CGFloat = 27

    /// How far down it stands at a height of 1 in the sky's middle, 0 on the horizon and less below it. At its highest it
    /// is just clear of the clock and the date, and on the horizon the far hill covers its lower half. It climbs fast, as
    /// it looks from the ground.
    private static func y(at height: Double) -> CGFloat {
        let highest = 134.0, horizon = 314.0
        return horizon - (horizon - highest) * (height < 0 ? -1 : 1) * pow(abs(height), 0.6)
    }

    /// Eases 0...1, clamping what is outside.
    static func eased(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private typealias Sun = (rise: Date, set: Date)

    private static func suns(around date: Date, sunrise: Date, sunset: Date, calendar: Calendar) -> [Sun] {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: sunrise), to: calendar.startOfDay(for: date)
        ).day ?? 0
        // The days before and after count too: a sunset can come after midnight, and at night the
        // nearest sunrise is often tomorrow's.
        return (days - 1...days + 1).compactMap { offset -> Sun? in
            guard let rise = calendar.date(byAdding: .day, value: offset, to: sunrise),
                  let set = calendar.date(byAdding: .day, value: offset, to: sunset) else { return nil }
            return (rise, set)
        }
    }

    /// The same for the moon, which comes up where the sun went under and stands highest in the middle of the night.
    private static func moonHeight(at date: Date, _ suns: [Sun]) -> Double {
        // The sun is under 0.05 below the horizon, which it reaches this long after sunset.
        let under = 0.05, after = under / 0.4 * 3600
        for (sun, next) in zip(suns, suns.dropFirst()) where sun.set <= date && date <= next.rise {
            let night = max(1, next.rise.timeIntervalSince(sun.set) - 2 * after)
            let share = min(1, max(0, (date.timeIntervalSince(sun.set) - after) / night))
            return sin(.pi * share) * (1 + under) - under
        }
        return 1
    }

    /// 1 when the sun is highest, 0 on the horizon, down to -1 in the night.
    private static func sunHeight(at date: Date, _ suns: [Sun]) -> Double {
        if let sun = suns.first(where: { $0.rise < date && date < $0.set }) {
            return sin(.pi * date.timeIntervalSince(sun.rise) / sun.set.timeIntervalSince(sun.rise))
        }
        let away = suns.flatMap { [$0.rise, $0.set] }.map { abs(date.timeIntervalSince($0)) }.min() ?? .infinity
        return -min(1, away / 3600 * 0.4)
    }
}
