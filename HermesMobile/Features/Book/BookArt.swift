import UIKit

/// How the ground, the tree and the house look. Snow lies on the ground only in `winterSnow`.
enum BookLand: String, CaseIterable {
    case winterBare, winterSnow, spring, summer, autumn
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

    /// Reads from the bundle each time and caches nothing, so hold on to the picture while it is on screen.
    static func land(_ scene: BookScene, _ land: BookLand, night: Bool) -> UIImage? {
        picture("\(scene.rawValue)-\(land.rawValue)", night: night)
    }

    /// Her room, uncached like `land`.
    static func room(night: Bool) -> UIImage? {
        picture("room", night: night)
    }

    static let lanternSpots: [CGPoint] = spots(in: .wide).lanterns
    static let treeLanternSpots: [CGPoint] = spots(in: .tree).lanterns

    static func spots(in scene: BookScene) -> Spots {
        layout?.scenes[scene.rawValue] ?? Spots(zoom: 1, lanterns: [], windows: [], glows: [])
    }

    static var roomSpots: RoomSpots? { layout?.room }

    struct Spots: Decodable {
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

    private static func picture(_ name: String, night: Bool) -> UIImage? {
        url("\(name)-\(night ? "night" : "day")", "heic").flatMap { UIImage(contentsOfFile: $0.path) }
    }

    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "BookArt")
    }
}
