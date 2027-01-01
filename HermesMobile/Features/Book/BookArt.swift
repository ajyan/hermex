import Observation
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

/// How a page shows the tree in the room above its words, in the picture's points: as it likes to, or from further back
/// where that would cut it off.
struct BookFraming: Equatable {
    var scene: BookScene
    /// How far down the page the land stands. The sky stays.
    var lift: CGFloat

    /// The least room for the close tree: all of it, from a crown that starts under the clock to its foot at 331, and some
    /// ground above the words.
    static let closeRoom: CGFloat = 359
    /// The least room for the whole scene: the tree, and the house down to its step, clear of the fade above the words.
    static let wideRoom: CGFloat = 450
    /// The least of a picture from far back: the crown under the phone's clock and its island, the foot, and some ground. No
    /// page's words go higher.
    static let farRoom: CGFloat = 190
    /// And over the largest words, where the date is larger too. There the picture scrolls away with the words.
    static let largeTypeRoom: CGFloat = 240
    /// The least at the door: the house from its peak to the step, and what stands there.
    static let doorRoom: CGFloat = 300
    /// And her room: the window and what is on its sill.
    static let windowRoom: CGFloat = 345

    init(scene: BookScene, lift: CGFloat) { (self.scene, self.lift) = (scene, lift) }

    /// Close on the tree, where there is room.
    init(room: CGFloat) {
        // From far back the tree's foot is at 112 with the crown at the page's top. With more room either stands lower, the
        // close one until its crown is clear of the date as well.
        self = room >= Self.closeRoom ? .init(scene: .tree, lift: min(room - Self.closeRoom, 44)) : .far(room: room)
    }

    /// The whole scene, where there is room.
    init(wideRoom room: CGFloat) { self = room >= Self.wideRoom ? .init(scene: .wide, lift: 0) : .far(room: room) }

    static func far(room: CGFloat) -> BookFraming { .init(scene: .far, lift: min(max(farRoom, room) - 28 - 112, 140)) }
}

/// The book's painted pictures, and the places in them where the app draws light.
/// The sky is clear in every land, and the window is clear in the room. `scripts/book-art` makes them all.
enum BookArt {
    /// Every picture's size in points. All positions below use it.
    static let size = CGSize(width: 390, height: 560)

    /// The pictures of a scene, decoded off the main thread: both, or only the one that an hour shows. They are kept only
    /// while someone holds the result, so a page holds its own, and the next page's before it turns. Nil when one
    /// can't be had now. A later ask tries again.
    @MainActor static func pictures(_ scene: BookScene, _ land: BookLand, _ halves: BookHalves = .both) async -> BookPictures? {
        await pictures(named: name(scene, land), halves)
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
        let picture = await image(name)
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
        heldPictures(named: "keepsake-\(keepsake.rawValue)", .both)
    }

    @MainActor static var heldRoomPictures: BookPictures? { heldPictures(named: roomName, .both) }

    /// The pictures of a scene if someone already holds them, so a prepared page draws whole at once.
    @MainActor static func heldPictures(_ scene: BookScene, _ land: BookLand, _ halves: BookHalves = .both) -> BookPictures? {
        heldPictures(named: name(scene, land), halves)
    }

    @MainActor private static func heldPictures(named name: String, _ halves: BookHalves) -> BookPictures? {
        held[name]?.pictures.flatMap { $0.has(halves) ? $0 : nil }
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

    @MainActor private static func pictures(named name: String, _ halves: BookHalves = .both, hasTwin: Bool = false) async -> BookPictures? {
        // Everyone who asks meanwhile fills the same ones.
        let pictures = held[name]?.pictures ?? BookPictures()
        held[name] = Held(pictures: pictures)
        // First, so that whoever finds both halves finds the twin too.
        if hasTwin, pictures.twin == nil, let day = await image("\(name)2-day"), let night = await image("\(name)2-night") {
            pictures.twin = pictures.twin ?? BookPictures(day: day, night: night)
        }
        if halves != .night, pictures.day == nil, let day = await image("\(name)-day") { pictures.day = day }
        if halves != .day, pictures.night == nil, let night = await image("\(name)-night") { pictures.night = night }
        return pictures.has(halves) ? pictures : nil
    }

    /// Loads under way, so that everyone who asks for a picture meanwhile gets the same one.
    @MainActor private static var loading: [String: Task<UIImage?, Never>] = [:]

    /// How many pictures have been decoded since launch.
    @MainActor private(set) static var decodes = 0

    @MainActor private static func image(_ name: String) async -> UIImage? {
        let load = load(name), picture = await load.value
        if loading[name] == load { loading[name] = nil }
        return picture
    }

    /// Starts at once, also while the main thread is busy making the first page.
    @discardableResult @MainActor private static func load(_ name: String) -> Task<UIImage?, Never> {
        if let load = loading[name] { return load }
        decodes += 1
        let load = Task.detached(priority: .userInitiated) { await decoded(name) }
        loading[name] = load
        return load
    }

    /// Starts on the pictures that `pictures` and `dusting` will be asked for.
    @MainActor static func start(on scene: BookScene, _ land: BookLand, _ halves: BookHalves, isDusted: Bool) {
        guard heldPictures(scene, land, halves) == nil else { return }
        if halves != .night { load("\(name(scene, land))-day") }
        if halves != .day { load("\(name(scene, land))-night") }
        if isDusted { load(dustingName(scene)) }
    }

    /// One picture decodes at a time, off Swift's own threads. A HEIC decode blocks its thread until the system's
    /// decoder finds threads of its own, so a room's worth at once would leave none, and nothing would ever load.
    private static let decoder = DispatchQueue(label: "BookArt.decoder", qos: .userInitiated)

    private static func decoded(_ name: String) async -> UIImage? {
        await withCheckedContinuation { continuation in
            decoder.async {
                let data = url(name, "heic").flatMap { try? Data(contentsOf: $0) }
                let image = data.flatMap { UIImage(data: $0, scale: scale) }
                // One that can't be made ready now is decoded as it is drawn: late, but there.
                continuation.resume(returning: image?.preparingForDisplay() ?? image)
            }
        }
    }

    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "BookArt")
    }
}

/// Which of a scene's two paintings an hour needs: dusk and dawn show some of each.
enum BookHalves: Hashable {
    case day, night, both

    /// - Parameter day: `BookLight.day`.
    init(day: Double) { self = day <= 0 ? .night : day >= 1 ? .day : .both }
}

/// One scene painted twice, ready to draw, by day and by night. The hours between are some of each. The half that the
/// hour needs may come first.
@MainActor @Observable
final class BookPictures {
    fileprivate(set) var day: UIImage?
    fileprivate(set) var night: UIImage?
    /// The same thing in another color.
    @ObservationIgnored fileprivate(set) var twin: BookPictures?

    init(day: UIImage? = nil, night: UIImage? = nil) {
        self.day = day
        self.night = night
    }

    func has(_ halves: BookHalves) -> Bool { (halves == .night || day != nil) && (halves == .day || night != nil) }
}
