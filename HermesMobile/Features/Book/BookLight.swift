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

    /// Picks the colors of the whole page, ground and text together.
    var isDay: Bool { day > 0.5 }

    /// `timeZone` is the reader's place, which sets where the sun or moon stands on its path.
    init(at date: Date, sunrise: Date, sunset: Date, timeZone: TimeZone = .current) {
        let height = Self.sunHeight(at: date, sunrise: sunrise, sunset: sunset)
        day = Self.eased((height + 0.14) / 0.42)
        gold = exp(-pow((height - 0.05) / 0.2, 2))
        isSunUp = height > -0.05
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let clock = calendar.dateComponents([.hour, .minute, .second], from: date)
        hour = Double(clock.hour ?? 0) + Double(clock.minute ?? 0) / 60 + Double(clock.second ?? 0) / 3600
    }

    /// Where the sun or moon stands in the whole scene (`BookArt.size`) at an hour of the day, such as
    /// 7.4. The path runs from 6 AM to 11 PM, over the hours at the foot of the picture, and holds at its ends.
    static func sunPosition(hourFraction: Double) -> CGPoint {
        let along = (min(23, max(6, hourFraction)) - 6) / 17
        return CGPoint(x: 34 + 322 * along, y: 168 - 60 * sin(.pi * along))
    }

    /// Eases 0...1, clamping what is outside.
    static func eased(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    /// 1 when the sun is highest, 0 on the horizon, down to -1 in the night.
    private static func sunHeight(at date: Date, sunrise: Date, sunset: Date) -> Double {
        if date > sunrise, date < sunset {
            return sin(.pi * date.timeIntervalSince(sunrise) / sunset.timeIntervalSince(sunrise))
        }
        let hoursAway = min(abs(date.timeIntervalSince(sunrise)), abs(date.timeIntervalSince(sunset))) / 3600
        return -min(1, hoursAway * 0.4)
    }
}
