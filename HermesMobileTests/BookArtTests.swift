import XCTest
@testable import HermesMobile

final class BookArtTests: XCTestCase {
    func testEveryLandHasDayAndNight() throws {
        for night in [false, true] {
            for scene in BookScene.allCases {
                for land in BookLand.allCases {
                    let name = "\(scene.rawValue)-\(land.rawValue), night: \(night)"
                    let image = try XCTUnwrap(BookArt.land(scene, land, night: night), name)
                    assertFullSize(image, name)
                }
            }
            assertFullSize(try XCTUnwrap(BookArt.room(night: night)), "room, night: \(night)")
        }
    }

    func testSkyAndRoomWindowAreClear() throws {
        let sky = CGPoint(x: 370, y: 20)
        for night in [false, true] {
            let land = try XCTUnwrap(BookArt.land(.wide, .winterSnow, night: night))
            XCTAssertEqual(try alpha(of: land, at: sky), 0)
            XCTAssertEqual(try alpha(of: land, at: CGPoint(x: 195, y: 540)), 255)
            let room = try XCTUnwrap(BookArt.room(night: night))
            XCTAssertEqual(try alpha(of: room, at: CGPoint(x: 240, y: 150)), 0)
            XCTAssertEqual(try alpha(of: room, at: sky), 255)
        }
    }

    func testArtStaysUnder25MB() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "BookArt", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        XCTAssertEqual(files.filter { $0.pathExtension == "heic" }.count, 42)
        let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        XCTAssertLessThan(bytes, 25_000_000)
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

    private func assertFullSize(_ image: UIImage, _ name: String) {
        XCTAssertEqual(image.size.width * image.scale, 1170, name)
        XCTAssertEqual(image.size.height * image.scale, 1680, name)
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
