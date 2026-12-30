import UIKit

/// How the ground, the tree and the house look. Snow lies on the ground only in `winterSnow`.
enum BookLand: String, CaseIterable {
    case winterBare, winterSnow, spring, summer, autumn

    enum Hemisphere {
        case northern, southern
    }

    /// The land for a day, by whole months: December to February is winter in the north and summer in
    /// the south. Snow on the ground is always the snowy land, whatever the month.
    static func `for`(
        date: Date, hemisphere: Hemisphere, snowOnGround: Bool, calendar: Calendar = .current
    ) -> BookLand {
        if snowOnGround { return .winterSnow }
        let month = calendar.component(.month, from: date) + (hemisphere == .southern ? 6 : 0)
        switch month % 12 {
        case 3...5: return .spring
        case 6...8: return .summer
        case 9...11: return .autumn
        default: return .winterBare
        }
    }
}

/// Where the reader stands. `yard` is what her window looks out on: the same place without the house.
enum BookScene: String, CaseIterable {
    case wide, tree, door, yard
}

/// The book's painted pictures, and the places in them where the app draws light.
/// The sky is clear in every land, and the window is clear in the room. `scripts/book-art` makes them all.
enum BookArt {
    /// Every picture's size in points. All positions below use it.
    static let size = CGSize(width: 390, height: 560)

    /// The day and night pictures of a scene, decoded off the main thread. They are kept only while
    /// someone holds the result, so a page holds its own, and the next page's before it turns.
    @MainActor static func pictures(_ scene: BookScene, _ land: BookLand) async -> BookPictures? {
        await pictures(named: name(scene, land))
    }

    /// Her room, by day and night, held the same way.
    @MainActor static func roomPictures() async -> BookPictures? {
        await pictures(named: roomName)
    }

    /// The pictures of a scene if someone already holds them, so a prepared page draws whole at once.
    @MainActor static func heldPictures(_ scene: BookScene, _ land: BookLand) -> BookPictures? {
        held[name(scene, land)]?.pictures
    }

    static let lanternSpots: [CGPoint] = spots(in: .wide).lanterns
    static let treeLanternSpots: [CGPoint] = spots(in: .tree).lanterns

    static func spots(in scene: BookScene) -> Spots {
        layout?.scenes[scene.rawValue] ?? Spots(origin: .zero, zoom: 1, lanterns: [], windows: [], glows: [])
    }

    static var roomSpots: RoomSpots? { layout?.room }

    struct Spots: Decodable {
        /// The point of `wide` at this scene's top left corner.
        let origin: CGPoint
        /// How much closer the scene is than `wide`. Lanterns grow with it.
        let zoom: CGFloat
        /// Where each lantern's string meets the bough, in the order they light. Index n is the same
        /// lantern in every scene, so a close scene has some outside its frame.
        let lanterns: [CGPoint]
        /// The house's four window panes, then the pane in the door. Empty in `yard`.
        let windows: [CGRect]
        /// Light to add after dark: one for each of the four windows, then the lamp by the door.
        let glows: [Glow]
    }

    struct Glow: Decodable {
        let center: CGPoint
        let radius: CGFloat
    }

    struct RoomSpots: Decodable {
        /// The clear part of the room picture.
        let window: CGRect
        /// Where the whole `yard` scene goes, clipped to `window`.
        let yard: CGRect
        let lamp: Glow
    }

    private struct Layout: Decodable {
        let scenes: [String: Spots]
        let room: RoomSpots
    }

    private static let layout: Layout? = {
        guard let url = url("lanterns", "json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Layout.self, from: data)
    }()

    private static let roomName = "room"
    /// Pixels per point in every picture file.
    private static let scale: CGFloat = 3
    private struct Held {
        weak var pictures: BookPictures?
    }
    @MainActor private static var held: [String: Held] = [:]

    private static func name(_ scene: BookScene, _ land: BookLand) -> String {
        "\(scene.rawValue)-\(land.rawValue)"
    }

    @MainActor private static func pictures(named name: String) async -> BookPictures? {
        if let pictures = held[name]?.pictures { return pictures }
        async let day = decoded(name, "day")
        async let night = decoded(name, "night")
        guard let day = await day, let night = await night else { return nil }
        // Another page may have finished the same pictures while these decoded.
        if let pictures = held[name]?.pictures { return pictures }
        let pictures = BookPictures(day: day, night: night)
        held[name] = Held(pictures: pictures)
        return pictures
    }

    private static func decoded(_ name: String, _ time: String) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let url = url("\(name)-\(time)", "heic"), let data = try? Data(contentsOf: url) else { return nil }
            return UIImage(data: data, scale: scale)?.preparingForDisplay()
        }.value
    }

    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "BookArt")
    }
}

/// One scene painted twice, ready to draw. Night goes down whole and day over it at the hour's strength.
final class BookPictures {
    let day: UIImage
    let night: UIImage

    init(day: UIImage, night: UIImage) {
        self.day = day
        self.night = night
    }
}
