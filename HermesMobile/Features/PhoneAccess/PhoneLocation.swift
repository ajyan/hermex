import CoreLocation
import UIKit

/// Where the phone is, near enough for "what's close by": about a block, never a track.
struct PhonePlace: Equatable {
    let name: String?
    let latitude: Double
    let longitude: Double
    let accuracyMeters: Double
    var timeZoneID: String? = nil

    /// What leaves the phone: rounded to three decimals, about 100 m.
    var roundedLatitude: Double { (latitude * 1000).rounded() / 1000 }
    var roundedLongitude: Double { (longitude * 1000).rounded() / 1000 }

    var json: JSONValue {
        var fields: [String: JSONValue] = [
            "latitude": .number(roundedLatitude),
            "longitude": .number(roundedLongitude),
            "accuracy_meters": .number(max(100, accuracyMeters.rounded()))
        ]
        if let name { fields["place"] = .string(name) }
        return .object(fields)
    }

    /// "Mission District, San Francisco, CA": the neighborhood, never the street address.
    static func name(neighborhood: String?, city: String?, region: String?) -> String? {
        var parts: [String] = []
        for part in [neighborhood, city, region].compactMap({ $0 }) where !part.isEmpty && !parts.contains(part) {
            parts.append(part)
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// Where the iOS location permission stands.
enum PhonePermission {
    case notAsked, denied, allowed
}

@MainActor protocol PhoneLocating {
    /// Reading this shows no prompt.
    var permission: PhonePermission { get }
    /// The iOS permission, asked for the first time it's needed.
    func requestAccess() async throws
    /// One reading, now.
    func current() async throws -> PhonePlace
}

@MainActor
struct PhoneLocation: PhoneLocating {
    var permission: PhonePermission {
        switch CLLocationManager().authorizationStatus {
        case .notDetermined: .notAsked
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        default: .denied
        }
    }

    func requestAccess() async throws {
        let request = LocationRequest()
        try await request.authorize()
    }

    func current() async throws -> PhonePlace {
        guard UIApplication.shared.applicationState == .active else {
            throw PhoneAccessError("Location only works with Hermex open on the screen.")
        }
        let request = LocationRequest()
        try await request.authorize()
        let fix = try await request.fix()
        // The place name is a nicety: without it the coordinates still answer.
        let mark = try? await CLGeocoder().reverseGeocodeLocation(fix).first
        return PhonePlace(
            name: PhonePlace.name(neighborhood: mark?.subLocality, city: mark?.locality, region: mark?.administrativeArea),
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude,
            accuracyMeters: fix.horizontalAccuracy,
            timeZoneID: mark?.timeZone?.identifier
        )
    }
}

/// One permission question and one reading from Core Location, as async calls.
@MainActor
private final class LocationRequest: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var authorization: CheckedContinuation<Void, Never>?
    private var reading: CheckedContinuation<CLLocation, any Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func authorize() async throws {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorization = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else {
            throw PhoneAccessError("iOS isn't sharing the location. Turn it on in the iPhone's Settings → Privacy & Security → Location Services → Atlas.")
        }
    }

    /// `requestLocation` answers once, with a place or an error, and stops by itself.
    func fix() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            reading = continuation
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        authorization?.resume()
        authorization = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        reading?.resume(returning: last)
        reading = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        reading?.resume(throwing: PhoneAccessError("The phone couldn't get its location just now."))
        reading = nil
    }
}
