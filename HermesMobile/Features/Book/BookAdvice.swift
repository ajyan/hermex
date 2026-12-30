import Foundation

/// The one line about what to do today: the thing that matters most in the hours still ahead.
enum BookAdvice {
    /// Empty when the forecast has no hour left today.
    static func line(for forecast: BookForecast, now: Date, locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = forecast.timeZone
        let ahead = forecast.hours.filter { $0.date + 3600 > now && calendar.isDate($0.date, inSameDayAs: now) }
        guard !ahead.isEmpty else { return "" }

        if ahead.contains(where: { $0.air.storm > 0 }) { return "Storms today. Stay in if you can." }
        if let snow = ahead.first(where: { $0.air.snow > 0 }) {
            guard snow.date > now else { return "Snow today. Wear your boots." }
            var style = Date.FormatStyle.dateTime.hour().locale(locale)
            style.timeZone = forecast.timeZone
            return "Snow from \(snow.date.formatted(style)). Wear your boots."
        }
        if ahead.contains(where: { $0.air.rain > 0 }) { return "Take an umbrella." }
        if ahead.contains(where: { $0.air.wind >= 0.6 }) { return "Take a jacket." }
        if ahead.contains(where: { $0.celsius >= 32 }) { return "Very hot today. Drink water." }
        if ahead.contains(where: { $0.celsius <= -10 }) { return "Very cold today. Wear your warm coat." }
        let isClear = ahead.allSatisfy { $0.air.cloud < 0.5 && $0.air.fog < 0.3 }
        return isClear ? "Clear all day." : "Dry all day."
    }
}
