import SwiftUI

/// How her room looks: its picture, and where things stand in it. There is one, a room made ready. For the room to
/// change as she grows, add a look here with its own picture and places. Nothing else knows what the room looks like.
enum BookRoomLook {
    case madeReady

    static let current = BookRoomLook.madeReady

    var spots: BookArt.RoomSpots? { BookArt.roomSpots }
    /// The wallpaper at the height of the phone's clock.
    static func wall(day: Double) -> BookTint { BookTint(97, 78, 130).mixed(with: BookTint(247, 222, 208), day) }

    @MainActor var heldPictures: BookPictures? { BookArt.heldRoomPictures }
    @MainActor func pictures() async -> BookPictures? { await BookArt.roomPictures() }
}

/// Where a finger finds each thing in the room, on a page `scale` times the picture's points.
struct BookRoomTargets {
    /// One for each of the look's places, then the box. None overlaps another.
    let all: [CGRect]

    init(spots: BookArt.RoomSpots, scale: CGFloat) {
        // The places are 46 points apart, and the shelves 50.
        let size = CGSize(width: 46, height: 49)
        let places = spots.places.map { CGRect(x: $0.x - size.width / 2, y: $0.y + 3 - size.height, width: size.width, height: size.height) }
        all = (places + [spots.box]).map { $0.applying(CGAffineTransform(scaleX: scale, y: scale)) }
    }
}

/// Her room, with what his letters left in it and the real yard in its window. It draws only when something in it
/// changes.
struct BookRoomPicture: View {
    let room: BookRoom
    let moment: BookMoment
    let lanterns: Int
    let isTodayLit: Bool
    let isStirring: Bool
    /// The letter whose object has just come, which makes an entrance once.
    var arriving: String?
    var arrived: () -> Void = {}
    /// Opens a letter, and the box. Nil where the room is only a picture.
    var open: ((BookToday.Kept) -> Void)?
    var openBox: () -> Void = {}

    private static let look = BookRoomLook.current
    @State private var pictures: BookPictures?
    /// Every picture in the room was there once. A new object then brings its own.
    @State private var isWhole = false
    @Environment(\.bookArrival) private var arrival
    @Environment(\.bookOutlook) private var outlook

    /// Snow falls on a land without any (`BookDusting`).
    private var isDusted: Bool { moment.words.land != .winterSnow && moment.air.snow > 0 }

    /// Everything the room shows is held, so it can be drawn whole.
    private var isHeld: Bool {
        Self.look.heldPictures != nil && BookArt.heldPictures(.yard, moment.words.land) != nil
            && (!isDusted || BookArt.heldDusting(on: .yard) != nil)
            && room.placed.allSatisfy { BookArt.heldPictures(of: BookKeepsake(of: $0.letter)) != nil }
    }

    var body: some View {
        let isShown = outlook.isKnown && (isWhole || isHeld)
        GeometryReader { proxy in
            if let spots = Self.look.spots, isShown {
                let scale = proxy.size.width / BookArt.size.width, light = moment.light
                ZStack(alignment: .topLeading) {
                    BookWorldView(
                        scene: .yard, land: moment.words.land, light: light.inHerWindow, air: moment.air, lanterns: lanterns,
                        isTodayLit: isTodayLit, isStirring: isStirring
                    )
                    .frame(width: spots.yard.width * scale, height: spots.yard.height * scale)
                    .offset(x: spots.yard.minX * scale, y: spots.yard.minY * scale)
                    .mask(alignment: .topLeading) {
                        Rectangle()
                            .frame(width: spots.window.width * scale, height: spots.window.height * scale)
                            .offset(x: spots.window.minX * scale, y: spots.window.minY * scale)
                    }
                    BookPainted(pictures: Self.look.heldPictures ?? pictures, day: light.day)
                    ForEach(room.placed) { placed in
                        if spots.places.indices.contains(placed.place) {
                            let side = Self.keepsakeSize * scale, foot = spots.places[placed.place]
                            BookKeepsakeView(
                                keepsake: BookKeepsake(of: placed.letter), day: light.day, foot: spots.keepsakeFoot,
                                isSecond: room.isSecond(placed.letter),
                                lamplight: spots.lamplight(at: CGPoint(x: foot.x, y: foot.y - Self.keepsakeSize / 2)), isArriving: arriving == placed.id, arrived: arrived
                            )
                            .frame(width: side, height: side)
                            .offset(x: foot.x * scale - side / 2, y: foot.y * scale - side * spots.keepsakeFoot)
                        }
                    }
                    BookMobile(day: light.day)
                    if light.day < 1 { lamp(spots.lamp, scale: scale, dark: 1 - light.day) }
                    if let open { targets(BookRoomTargets(spots: spots, scale: scale).all, open) }
                }
                .transition(.opacity)
            }
        }
        .animation(HXMotion.panel(reduceMotion: arrival.reduceMotion), value: isShown)
        .aspectRatio(BookArt.size, contentMode: .fit)
        .clipped()
        .task {
            pictures = await Self.look.pictures()
            // They are kept by what draws them, so here only until it does.
            let yard = await BookArt.pictures(.yard, moment.words.land)
            let snow = isDusted ? await BookArt.dusting(on: .yard) : nil
            var keepsakes: [BookPictures?] = []
            for keepsake in Set(room.placed.map { BookKeepsake(of: $0.letter) }) { keepsakes.append(await BookArt.pictures(of: keepsake)) }
            guard !Task.isCancelled else { return }
            withExtendedLifetime((yard, snow, keepsakes)) { isWhole = true }
        }
    }

    /// Half of a keepsake's own picture.
    private static let keepsakeSize: CGFloat = 60

    /// The lamp's light falls on everything in the room, the keepsakes too.
    private func lamp(_ glow: BookArt.Glow, scale: CGFloat, dark: Double) -> some View {
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            context.fillGlow(at: glow.center, radius: glow.radius, BookTint(255, 186, 104), 0.95 * dark)
        }
        .blendMode(.screen)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func targets(_ targets: [CGRect], _ open: @escaping (BookToday.Kept) -> Void) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(room.placed) { placed in
                if targets.indices.contains(placed.place) {
                    target(targets[placed.place], placed.letter.spoken()) { open(placed.letter) }
                }
            }
            if let box = targets.last, !room.box.isEmpty {
                target(box, "The box, with older letters", action: openBox)
            }
        }
    }

    private func target(_ frame: CGRect, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(BookThingStyle())
            .accessibilityLabel(name)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}

/// A light on the thing under his finger, the moment it lands.
private struct BookThingStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(
            BookPalette.onPill.color(configuration.isPressed ? 0.28 : 0), in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
        )
    }
}

/// A picture painted for day and for night, at the hour between them.
private struct BookPainted: View {
    let pictures: BookPictures?
    let day: Double
    /// Taken from the night's picture, where the lamp hardly reaches.
    var shade = BookTint(255, 255, 255)

    var body: some View {
        if let pictures {
            ZStack {
                if day < 1, let night = pictures.night { Image(uiImage: night).resizable().colorMultiply(shade.color()) }
                if day > 0, let painted = pictures.day { Image(uiImage: painted).resizable().opacity(day) }
            }
            .accessibilityHidden(true)
        }
    }
}

/// What one letter left. A new one comes down onto its place once; under Reduce Motion it is just there.
struct BookKeepsakeView: View {
    let keepsake: BookKeepsake
    let day: Double
    /// Its foot, as a share of the picture's height.
    let foot: CGFloat
    /// In its second color (`BookRoom.isSecond`).
    var isSecond = false
    /// The lamp's light where it stands, 0 to 1. Its night picture is painted beside the lamp.
    var lamplight = 1.0
    var isArriving = false
    var arrived: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var hasLessMotion
    @Environment(\.bookArrival) private var arrival
    @State private var pictures: BookPictures?
    @State private var hasLanded = false

    /// On a hard morning too it is simply there.
    private var reduceMotion: Bool { hasLessMotion || arrival.isQuiet }

    var body: some View {
        let isThere = !isArriving || hasLanded || reduceMotion
        GeometryReader { proxy in
            let painted = BookArt.heldPictures(of: keepsake) ?? pictures
            BookPainted(pictures: isSecond ? painted?.twin ?? painted : painted, day: day, shade: Self.shade(lamplight))
                .scaleEffect(isThere ? 1 : 0.7, anchor: UnitPoint(x: 0.5, y: foot))
                .offset(y: isThere ? 0 : -proxy.size.height * 0.3)
                .opacity(isThere ? 1 : 0)
        }
        .task(id: Entrance(keepsake: keepsake, isArriving: isArriving, isSeen: arrival.isSeen)) {
            pictures = await BookArt.pictures(of: keepsake)
            guard isArriving, arrival.isSeen, !hasLanded, (try? await Task.sleep(for: .seconds(HXMotion.settle))) != nil else { return }
            withAnimation(HXMotion.pop(reduceMotion: reduceMotion)) { hasLanded = true } completion: { arrived() }
        }
        // One he never saw comes in when he is next here.
        .onDisappear { if isArriving, hasLanded { arrived() } }
    }

    /// What is left of a night picture's colors where that much of the lamp reaches: less of the warm ones.
    private static func shade(_ lamplight: Double) -> BookTint {
        BookTint(158, 148, 206).mixed(with: BookTint(255, 255, 255), min(1, lamplight * 1.25))
    }

    private struct Entrance: Hashable {
        let keepsake: BookKeepsake
        let isArriving, isSeen: Bool
    }
}
