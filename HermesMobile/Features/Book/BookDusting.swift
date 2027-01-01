import SwiftUI

/// The first of the snow, on a day when it falls and none lies yet: on the roofs, the step, the pines and the crests of
/// the hills. One clear picture over whichever season it is, as deep as it is snowing.
struct BookDusting: View {
    let scene: BookScene
    /// How far down the page the land stands (`BookFraming`).
    let lift: CGFloat
    let light: BookLight
    let air: BookAir

    @State private var loaded: Loaded?

    private struct Loaded {
        let scene: BookScene
        let picture: UIImage
    }

    var body: some View {
        Canvas { context, size in
            guard let picture = BookArt.heldDusting(on: scene) ?? (loaded?.scene == scene ? loaded?.picture : nil) else { return }
            context.scaleBy(x: size.width / BookArt.size.width, y: size.width / BookArt.size.width)
            context.translateBy(x: 0, y: lift)
            if scene == .tree || scene == .door {
                // Closer, it is the whole scene's through this one's camera.
                let camera = BookArt.spots(in: scene)
                context.scaleBy(x: camera.zoom, y: camera.zoom)
                context.translateBy(x: -camera.origin.x, y: -camera.origin.y)
            }
            context.opacity = Self.depth(air)
            context.addFilter(.colorMultiply(Self.tint(light, air).color()))
            context.draw(Image(uiImage: picture), in: CGRect(origin: .zero, size: BookArt.size))
        }
        .accessibilityHidden(true)
        .task(id: scene) {
            guard let picture = await BookArt.dusting(on: scene), !Task.isCancelled else { return }
            loaded = Loaded(scene: scene, picture: picture)
        }
    }

    /// A few flakes leave a little, and a real snowfall all of it.
    static func depth(_ air: BookAir) -> Double { BookLight.eased(air.snow / 0.5) }

    /// White by day, and by night what the snowy land's snow is.
    private static func tint(_ light: BookLight, _ air: BookAir) -> BookTint {
        BookTint(255, 255, 255).snowlit.mixed(with: BookTint(255, 255, 255), light.day)
            .mixed(with: BookTint(178, 186, 210), max(0, air.cloud - 0.4) * 0.5 * light.day)
    }
}
