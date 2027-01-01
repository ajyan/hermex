import XCTest
@testable import HermesMobile

@MainActor
final class BookArtTests: XCTestCase {
    func testEveryLandHasDayAndNight() async throws {
        for scene in BookScene.allCases {
            for land in BookLand.allCases {
                let name = "\(scene.rawValue)-\(land.rawValue)"
                let loaded = await BookArt.pictures(scene, land)
                assertFullSize(try XCTUnwrap(loaded, name), name)
            }
        }
        let room = await BookArt.roomPictures()
        assertFullSize(try XCTUnwrap(room), "room")
    }

    /// Her room asks for all its pictures at once, on two pages. Decoded side by side, they once locked each other out.
    @MainActor func testEveryPictureLoadsWhenAllAreAskedForAtOnce() async {
        let keepsakes: [BookKeepsake] = [.star, .book, .flower, .globe, .heart, .moon]
        let loads = (0..<4).flatMap { _ in
            keepsakes.map { keepsake in Task { @MainActor in await BookArt.pictures(of: keepsake) } }
                + BookScene.allCases.map { scene in Task { @MainActor in await BookArt.pictures(scene, .winterSnow) } }
        }
        var pictures: [BookPictures?] = []
        for load in loads { pictures.append(await load.value) }
        XCTAssertFalse(pictures.contains { $0 == nil })
        XCTAssertEqual(Set(pictures.compactMap { $0 }.map(ObjectIdentifier.init)).count, keepsakes.count + BookScene.allCases.count)
    }

    func testEveryKeepsakeStandsInDayAndNight() async throws {
        for keepsake in BookKeepsake.allCases {
            let loaded = await BookArt.pictures(of: keepsake)
            let pictures = try XCTUnwrap(loaded, keepsake.rawValue)
            for picture in [try XCTUnwrap(pictures.day), try XCTUnwrap(pictures.night)] {
                XCTAssertEqual(picture.size, CGSize(width: 120, height: 120))
                XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: 2, y: 2), width: 120), 0, "nothing round it")
                XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: 56, y: 90), width: 120), 255, keepsake.rawValue)
            }
        }
    }

    func testEveryKeepsakeHasASecondColor() async throws {
        for keepsake in BookKeepsake.allCases {
            let loaded = await BookArt.pictures(of: keepsake)
            let twin = try XCTUnwrap(loaded?.twin, keepsake.rawValue)
            XCTAssertEqual(twin.day?.size, CGSize(width: 120, height: 120))
            XCTAssertNotEqual(twin.day?.pngData(), loaded?.day?.pngData(), keepsake.rawValue)
        }
    }

    /// A light snow for a land without any lies on the hills and leaves the sky and the path clear.
    func testEverySceneHasALightSnow() async throws {
        for scene in BookScene.allCases {
            let loaded = await BookArt.dusting(on: scene), snow = try XCTUnwrap(loaded, scene.rawValue)
            XCTAssertEqual(snow.size, BookArt.size)
            XCTAssertEqual(try alpha(of: snow, at: CGPoint(x: 370, y: 4)), 0, scene.rawValue)
        }
        let loaded = await BookArt.dusting(on: .wide), snow = try XCTUnwrap(loaded)
        XCTAssertEqual(try alpha(of: snow, at: CGPoint(x: 240, y: 482)), 0, "the path")
        XCTAssertGreaterThan(try alpha(of: snow, at: CGPoint(x: 330, y: 472)), 100, "the near rise")
    }

    /// The last glow is the porch lamp's, in the wall between the door and the corner.
    func testThePorchLampHangsOnTheWall() throws {
        let lamp = try XCTUnwrap(BookArt.spots(in: .wide).glows.last), door = try XCTUnwrap(BookArt.spots(in: .wide).windows.last)
        XCTAssertGreaterThan(lamp.center.x, door.maxX + 4)
        XCTAssertLessThan(lamp.center.x, 262)
        XCTAssertTrue((door.minY...door.maxY + 4).contains(lamp.center.y))
    }

    func testSkyAndRoomWindowAreClear() async throws {
        let sky = CGPoint(x: 370, y: 20)
        let loadedLand = await BookArt.pictures(.wide, .winterSnow)
        let loadedRoom = await BookArt.roomPictures()
        let land = try XCTUnwrap(loadedLand), room = try XCTUnwrap(loadedRoom)
        for picture in [try XCTUnwrap(land.day), try XCTUnwrap(land.night)] {
            XCTAssertEqual(try alpha(of: picture, at: sky), 0)
            XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: 195, y: 540)), 255)
        }
        for picture in [try XCTUnwrap(room.day), try XCTUnwrap(room.night)] {
            XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: 240, y: 150)), 0)
            XCTAssertEqual(try alpha(of: picture, at: sky), 255)
        }
    }

    func testPicturesAreKeptOnlyWhileSomeoneHoldsThem() async throws {
        var held = await BookArt.pictures(.door, .autumn)
        XCTAssertNotNil(held)
        let again = await BookArt.pictures(.door, .autumn)
        XCTAssertTrue(again === held)
        XCTAssertTrue(BookArt.heldPictures(.door, .autumn) === held)
        _ = consume again
        held = nil
        XCTAssertNil(BookArt.heldPictures(.door, .autumn))
    }

    func testTheHalfAnHourNeedsComesAlone() async throws {
        XCTAssertEqual([0, 0.3, 1].map { BookHalves(day: $0) }, [.night, .both, .day])
        let before = BookArt.decodes
        let loaded = await BookArt.pictures(.far, .spring, .night), night = try XCTUnwrap(loaded)
        XCTAssertEqual(BookArt.decodes, before + 1)
        XCTAssertNil(night.day)
        XCTAssertTrue(BookArt.heldPictures(.far, .spring, .night) === night)
        XCTAssertNil(BookArt.heldPictures(.far, .spring), "not whole")
        let whole = await BookArt.pictures(.far, .spring)
        XCTAssertEqual(BookArt.decodes, before + 2, "only the other")
        XCTAssertTrue(whole === night, "the scene that shows it stays")
        XCTAssertNotNil(night.day)
    }

    func testTwoWhoAskForTheSameSnowShareIt() async {
        let before = BookArt.decodes
        async let first = BookArt.dusting(on: .yard)
        async let second = BookArt.dusting(on: .yard)
        let both = await [first, second]
        XCTAssertNotNil(both[0])
        XCTAssertTrue(both[0] === both[1])
        XCTAssertEqual(BookArt.decodes, before + 1)
    }

    func testNothingIsDecodedAtLaunchUnlessTheBookOpens() async throws {
        let server = try XCTUnwrap(URL(string: "https://launch.test")), before = BookArt.decodes
        BookStart.launch(for: server, opensOnBook: false)
        await Task.yield()
        XCTAssertEqual(BookArt.decodes, before)
    }

    func testArtStaysUnder25MB() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "BookArt", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        XCTAssertEqual(files.filter { $0.pathExtension == "heic" }.count, 80)
        let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        XCTAssertLessThan(bytes, 25_000_000)
    }

    func testFirstLanternsNeverMove() {
        // A new order would move lanterns that are already lit.
        XCTAssertEqual(Array(BookArt.lanternSpots.prefix(3)), [
            CGPoint(x: 110.53, y: 273.53), CGPoint(x: 29.06, y: 346.66), CGPoint(x: 88.69, y: 194.99),
        ])
    }

    /// A month's lantern is half as large again as a day's, so it needs more room about it.
    func testTheFirstYearsMonthsHangClearOfEverything() {
        let spots = BookArt.lanternSpots
        for month in 60..<72 {
            for other in 0..<72 where other != month {
                XCTAssertGreaterThan(hypot(spots[month].x - spots[other].x, spots[month].y - spots[other].y), 9, "\(month) \(other)")
            }
        }
    }

    func testLanternsKeepTheirPlaceInEveryScene() throws {
        XCTAssertGreaterThanOrEqual(BookArt.lanternSpots.count, 365)
        XCTAssertEqual(BookArt.treeLanternSpots.count, BookArt.lanternSpots.count)
        for (wide, tree) in zip(BookArt.lanternSpots, BookArt.treeLanternSpots) {
            XCTAssertTrue(CGRect(origin: .zero, size: BookArt.size).contains(wide))
            // The tree scene is the same world from (-18, 128.5), 1.17 times closer.
            XCTAssertEqual(tree.x, (wide.x + 18) * 1.17, accuracy: 0.05)
            XCTAssertEqual(tree.y, (wide.y - 128.5) * 1.17, accuracy: 0.05)
        }
    }

    // MARK: How far back a page stands from the tree

    func testAPageWithRoomForTheTreeStandsClose() {
        XCTAssertEqual(BookFraming(room: 560), BookFraming(scene: .tree, lift: 44))
        XCTAssertEqual(BookFraming(room: BookFraming.closeRoom), BookFraming(scene: .tree, lift: 0), "exactly enough")
        XCTAssertEqual(BookFraming(room: BookFraming.closeRoom - 0.5).scene, .far, "a little less")
    }

    /// Its crown starts under the clock, and its foot and some ground are clear of the words.
    func testTheCloseTreeIsWholeAndClearOfTheClock() {
        let tree = BookArt.spots(in: .tree)
        for room in stride(from: BookFraming.closeRoom, through: 560, by: 4) {
            let lift = BookFraming(room: room).lift
            XCTAssertGreaterThanOrEqual((175 - tree.origin.y) * tree.zoom + lift, 54, "\(room)")
            XCTAssertLessThanOrEqual((412 - tree.origin.y) * tree.zoom + lift, room - 27, "\(room)")
        }
    }

    /// An ordinary question page, three lines of his and two of the question, on an iPhone 15 Pro (393 x 852).
    func testTheOrdinaryQuestionShowsTheWholeCloseTree() {
        let asking = 160.4, scale = 393 / BookArt.size.width, room = (852 - BookTreePicture.underQuestion - asking) / scale
        let framing = BookFraming(room: room), tree = BookArt.spots(in: .tree)
        XCTAssertEqual(framing.scene, .tree)
        let foot = (412 - tree.origin.y) * tree.zoom + framing.lift
        XCTAssertLessThanOrEqual(foot, room - BookQuestionPage.wordsFade * 0.7, "the fade over the words hardly reaches it")
    }

    /// The crown, the trunk and some ground under it, and the whole house.
    func testAPageWithLessRoomShowsTheWholeTreeAndHouse() {
        let far = BookArt.spots(in: .far), page = CGRect(origin: .zero, size: BookArt.size)
        for room in stride(from: BookFraming.farRoom, to: BookFraming.closeRoom, by: 5) {
            let framing = BookFraming(room: room)
            XCTAssertEqual(framing.scene, .far)
            let foot = (412 - far.origin.y) * far.zoom + framing.lift, top = (172 - far.origin.y) * far.zoom + framing.lift
            XCTAssertGreaterThanOrEqual(top, 51, "under the phone’s island, \(room)")
            XCTAssertLessThanOrEqual(foot, room - 27, "clear of the fade over the words, \(room)")
            for spot in far.lanterns.map({ CGRect(origin: $0, size: .zero) }) + far.windows {
                XCTAssertTrue(page.contains(spot.offsetBy(dx: 0, dy: framing.lift)), "\(room)")
            }
        }
    }

    /// A short question after a long one leaves much of the land in view. It is painted to the picture's foot.
    func testTheLandFromFarBackReachesThePicturesFoot() async throws {
        for land in BookLand.allCases {
            let loaded = await BookArt.pictures(.far, land), pictures = try XCTUnwrap(loaded)
            for picture in [try XCTUnwrap(pictures.day), try XCTUnwrap(pictures.night)] {
                for x in [1.0, 195, 388] {
                    for y in [180.0, 300, 420, 558] {
                        XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: x, y: y)), 255, "\(land) \(x) \(y)")
                    }
                }
            }
        }
    }

    func testAPageWithNoRoomKeepsTheTreeWhole() {
        for room in [0.0, 60, 140] { XCTAssertEqual(BookFraming(room: room), BookFraming(room: BookFraming.farRoom)) }
    }

    /// The last page and the one-line page show the whole house down to its step, or all of it from further back.
    func testAPageWithMuchOfHisStandsBackFromTheHouse() {
        XCTAssertEqual(BookFraming(wideRoom: 560), BookFraming(scene: .wide, lift: 0))
        XCTAssertEqual(BookFraming(wideRoom: BookFraming.wideRoom), BookFraming(scene: .wide, lift: 0))
        let less = BookFraming(wideRoom: BookFraming.wideRoom - 1)
        XCTAssertEqual(less.scene, .far)
        XCTAssertEqual(less, BookFraming.far(room: BookFraming.wideRoom - 1))
    }

    /// The gable's window is clear of the date, so the roof's peak over it is clear of the island, and the door is above the words.
    func testTheHouseAtTheDoorStandsUnderTheIsland() {
        let door = BookArt.spots(in: .door), windows = door.windows.map(\.minY)
        XCTAssertGreaterThan(windows.min() ?? 0, 92, "the gable window is under the date as well")
        XCTAssertLessThan(door.windows.map(\.maxY).max() ?? 560, BookFraming.doorRoom)
    }

    func testHouseLightsAreOnlyWhereTheHouseIs() {
        for scene in [BookScene.wide, .far, .tree, .door] {
            XCTAssertEqual(BookArt.spots(in: scene).windows.count, 5)
            XCTAssertEqual(BookArt.spots(in: scene).glows.count, 5)
        }
        XCTAssertTrue(BookArt.spots(in: .yard).windows.isEmpty)
        XCTAssertTrue(BookArt.spots(in: .yard).glows.isEmpty)
        XCTAssertFalse(BookArt.spots(in: .yard).lanterns.isEmpty)
        XCTAssertEqual(BookArt.roomSpots?.window, CGRect(x: 98, y: 104, width: 194, height: 214))
    }

    private func assertFullSize(_ pictures: BookPictures, _ name: String) {
        for picture in [pictures.day, pictures.night] {
            XCTAssertEqual(picture?.size, BookArt.size, name)
            XCTAssertEqual(picture?.scale, 3, name)
        }
    }

    private func alpha(of image: UIImage, at point: CGPoint, width: CGFloat = BookArt.size.width) throws -> UInt8 {
        let picture = try XCTUnwrap(image.cgImage)
        let scale = CGFloat(picture.width) / width
        let pixel = try XCTUnwrap(picture.cropping(to: CGRect(x: point.x * scale, y: point.y * scale, width: 1, height: 1)))
        var rgba = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &rgba, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return rgba[3]
    }
}
