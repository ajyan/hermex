import Foundation

/// The one line about what to do today: the thing that matters most in the hours still ahead.
enum BookAdvice {
    /// Empty when the forecast has no hour left today.
    static func line(for forecast: BookForecast, now: Date, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = forecast.timeZone
        let day = forecast.hours.filter { calendar.isDate($0.date, inSameDayAs: now) }
        let ahead = day.filter { $0.date + 3600 > now }
        guard !ahead.isEmpty else { return "" }

        /// "Snow from 3 PM", or "Snow today" once it has begun.
        func starting(_ what: String, _ hour: BookHour) -> String {
            guard hour.date > now else { return "\(what) today" }
            var style = Date.FormatStyle.dateTime.hour()
            style.timeZone = forecast.timeZone
            return "\(what) from \(hour.date.formatted(style.locale(locale)))"
        }

        if ahead.contains(where: { $0.air.storm > 0 }) { return "Storms today. Stay in if you can." }
        if let snow = ahead.first(where: { $0.air.snow > 0 && $0.air.rain == 0 }) {
            return "\(starting("Snow", snow)). Wear your boots."
        }
        // Rain and snow in one hour.
        if let sleet = ahead.first(where: { $0.air.snow > 0 }) { return "\(starting("Sleet", sleet)). Watch your step." }
        if ahead.contains(where: { $0.air.rain > 0 }) { return "Take an umbrella." }
        if let fog = ahead.first(where: { BookSkyKind($0.air) == .fog }) { return "\(starting("Fog", fog)). Take it slow." }
        if ahead.contains(where: { $0.air.wind >= 0.6 }) { return "Take a jacket." }
        if ahead.contains(where: { $0.celsius >= 32 }) { return "Very hot today. Drink water." }
        if ahead.contains(where: { $0.celsius <= -10 }) { return "Very cold today. Wear your warm coat." }

        // Too little to plan around, but enough that the day is not dry.
        func isWet(_ hour: BookHour) -> Bool { hour.precipitationMM >= 0.1 || hour.air.rain > 0 || hour.air.snow > 0 }
        if let damp = ahead.first(where: isWet) {
            return damp.celsius < 0 ? "Maybe a few flakes today." : "Maybe a few drops today."
        }
        let knowsTheDay = reachesMidnight(forecast, from: now, calendar: calendar)
        if day.contains(where: isWet) { return knowsTheDay ? "Dry for the rest of the day." : "Dry for now." }
        let isClear = day.allSatisfy { $0.air.cloud < 0.5 && $0.air.fog < 0.3 }
        let isEvening = calendar.component(.hour, from: now) >= 17
        let span = knowsTheDay ? (isEvening ? "tonight" : "all day") : "for now"
        return "\(isClear ? "Clear" : "Dry") \(span)."
    }

    /// Whether the forecast has every hour from `now` to the end of the day. A saved one can stop short.
    private static func reachesMidnight(_ forecast: BookForecast, from now: Date, calendar: Calendar) -> Bool {
        guard let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return false }
        var known = now
        while known < midnight {
            guard let hour = forecast.hour(covering: known) else { return false }
            known = hour.date + 3600
        }
        return true
    }
}
