import UIKit

/// How the ground, the tree and the house look. Snow lies on the ground only in `winterSnow`.
enum BookLand: String, CaseIterable {
    case winterBare, winterSnow, spring, summer, autumn

    /// The tree has its leaves, or its blossom.
    var isInLeaf: Bool { self != .winterBare && self != .winterSnow }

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
    case wide, far, tree, door, yard
}

/// How a page shows the tree in the room above its words, in the picture's points: close, or from further back where
/// that would cut it off.
struct BookFraming: Equatable {
    var scene: BookScene
    /// How far down the page the land stands. The sky stays.
    var lift: CGFloat

    /// The least room for the close tree: all of it, from a crown that starts under the clock to its foot at 331, and some
    /// ground above the words.
    static let closeRoom: CGFloat = 359

    init(scene: BookScene, lift: CGFloat) { (self.scene, self.lift) = (scene, lift) }

    init(room: CGFloat) {
        // From far back the tree's foot is at 112 with the crown at the page's top. With more room either stands lower, the
        // close one until its crown is clear of the date as well.
        self = room >= Self.closeRoom
            ? .init(scene: .tree, lift: min(room - Self.closeRoom, 44))
            : .init(scene: .far, lift: min(max(0, room - 38 - 112), 140))
    }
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

    /// One of her keepsakes, by day and night: 120 points square, on its own contact shadow. Held the same way, with the
    /// same thing in its second color as its `twin`.
    @MainActor static func pictures(of keepsake: BookKeepsake) async -> BookPictures? {
        await pictures(named: "keepsake-\(keepsake.rawValue)", hasTwin: true)
    }

    /// A light snow to lay over a land without any, which the door shares with the whole scene. The tree has its own, because it looks past the whole one's edge.
    @MainActor static func dusting(on scene: BookScene) async -> UIImage? {
        let name = dustingName(scene)
        if let picture = dustings[name]?.picture { return picture }
        let picture = await decoded(name)
        dustings[name] = Dusting(picture: picture)
        return picture
    }

    @MainActor static func heldDusting(on scene: BookScene) -> UIImage? { dustings[dustingName(scene)]?.picture }

    private struct Dusting {
        weak var picture: UIImage?
    }
    @MainActor private static var dustings: [String: Dusting] = [:]

    private static func dustingName(_ scene: BookScene) -> String {
        switch scene {
        case .wide, .door: "dusting-wide"
        case .tree, .far, .yard: "dusting-\(scene.rawValue)"
        }
    }

    @MainActor static func heldPictures(of keepsake: BookKeepsake) -> BookPictures? {
        held["keepsake-\(keepsake.rawValue)"]?.pictures
    }

    @MainActor static var heldRoomPictures: BookPictures? { held[roomName]?.pictures }

    /// The pictures of a scene if someone already holds them, so a prepared page draws whole at once.
    @MainActor static func heldPictures(_ scene: BookScene, _ land: BookLand) -> BookPictures? {
        held[name(scene, land)]?.pictures
    }

    static let lanternSpots: [CGPoint] = spots(in: .wide).lanterns
    static let treeLanternSpots: [CGPoint] = spots(in: .tree).lanterns

    /// Spots where a lantern hangs clear of the leaves in some season, on bare wood or below the crown's edge.
    static let clearLanternSpots = Set(layout?.clear ?? [])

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
        /// How far from the lamp half its light is left. The furniture is painted by it.
        let lampHalf: CGFloat
        /// The foot of each place a keepsake stands, in the order they fill.
        let places: [CGPoint]
        /// The box by the crib, painted into the room.
        let box: CGRect
        /// How far down its picture a keepsake's foot is, as a share of the height.
        let keepsakeFoot: CGFloat

        /// The lamp's light that reaches a point, 0 to 1.
        func lamplight(at point: CGPoint) -> Double {
            1 / (1 + pow(hypot(point.x - lamp.center.x, point.y - lamp.center.y) / lampHalf, 2))
        }
    }

    private struct Layout: Decodable {
        let scenes: [String: Spots]
        let clear: [Int]?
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

    /// Loads under way, so everyone who asks for the same pictures meanwhile gets the same ones.
    @MainActor private static var loading: [String: Task<BookPictures?, Never>] = [:]

    @MainActor private static func pictures(named name: String, hasTwin: Bool = false) async -> BookPictures? {
        if let pictures = held[name]?.pictures { return pictures }
        if let load = loading[name] { return await load.value }
        let load = Task { @MainActor () -> BookPictures? in
            defer { loading[name] = nil }
            guard let day = await decoded("\(name)-day"), let night = await decoded("\(name)-night") else { return nil }
            var twin: BookPictures?
            if hasTwin, let day = await decoded("\(name)2-day"), let night = await decoded("\(name)2-night") {
                twin = BookPictures(day: day, night: night)
            }
            let pictures = BookPictures(day: day, night: night, twin: twin)
            held[name] = Held(pictures: pictures)
            return pictures
        }
        loading[name] = load
        return await load.value
    }

    /// One picture decodes at a time, off Swift's own threads. A HEIC decode blocks its thread until the system's
    /// decoder finds threads of its own, so a room's worth at once would leave none, and nothing would ever load.
    private static let decoder = DispatchQueue(label: "BookArt.decoder", qos: .userInitiated)

    private static func decoded(_ name: String) async -> UIImage? {
        await withCheckedContinuation { continuation in
            decoder.async {
                let data = url(name, "heic").flatMap { try? Data(contentsOf: $0) }
                continuation.resume(returning: data.flatMap { UIImage(data: $0, scale: scale)?.preparingForDisplay() })
            }
        }
    }

    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "BookArt")
    }
}

/// One scene painted twice, ready to draw, by day and by night. The hours between are some of each.
final class BookPictures: Sendable {
    let day: UIImage
    let night: UIImage
    /// The same thing in another color.
    let twin: BookPictures?

    init(day: UIImage, night: UIImage, twin: BookPictures? = nil) {
        self.day = day
        self.night = night
        self.twin = twin
    }
}
