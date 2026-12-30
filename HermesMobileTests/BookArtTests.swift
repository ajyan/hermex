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

    func testSkyAndRoomWindowAreClear() async throws {
        let sky = CGPoint(x: 370, y: 20)
        let loadedLand = await BookArt.pictures(.wide, .winterSnow)
        let loadedRoom = await BookArt.roomPictures()
        let land = try XCTUnwrap(loadedLand), room = try XCTUnwrap(loadedRoom)
        for picture in [land.day, land.night] {
            XCTAssertEqual(try alpha(of: picture, at: sky), 0)
            XCTAssertEqual(try alpha(of: picture, at: CGPoint(x: 195, y: 540)), 255)
        }
        for picture in [room.day, room.night] {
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

    func testArtStaysUnder25MB() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "BookArt", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        XCTAssertEqual(files.filter { $0.pathExtension == "heic" }.count, 42)
        let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        XCTAssertLessThan(bytes, 25_000_000)
    }

    func testFirstLanternsNeverMove() {
        // A new order would move lanterns that are already lit.
        XCTAssertEqual(Array(BookArt.lanternSpots.prefix(3)), [
            CGPoint(x: 137.04, y: 276.31), CGPoint(x: 93.21, y: 276.37), CGPoint(x: 72.31, y: 233.77),
        ])
    }

    func testLanternsKeepTheirPlaceInEveryScene() throws {
        XCTAssertGreaterThanOrEqual(BookArt.lanternSpots.count, 365)
        XCTAssertEqual(BookArt.treeLanternSpots.count, BookArt.lanternSpots.count)
        for (wide, tree) in zip(BookArt.lanternSpots, BookArt.treeLanternSpots) {
            XCTAssertTrue(CGRect(origin: .zero, size: BookArt.size).contains(wide))
            // The tree scene is the same world from (-6, 172), 1.72 times closer.
            XCTAssertEqual(tree.x, (wide.x + 6) * 1.72, accuracy: 0.05)
            XCTAssertEqual(tree.y, (wide.y - 172) * 1.72, accuracy: 0.05)
        }
    }

    func testHouseLightsAreOnlyWhereTheHouseIs() {
        for scene in [BookScene.wide, .tree, .door] {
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
            XCTAssertEqual(picture.size, BookArt.size, name)
            XCTAssertEqual(picture.scale, 3, name)
        }
    }

    private func alpha(of image: UIImage, at point: CGPoint) throws -> UInt8 {
        let picture = try XCTUnwrap(image.cgImage)
        let scale = CGFloat(picture.width) / BookArt.size.width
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
