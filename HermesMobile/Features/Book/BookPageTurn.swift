import SwiftUI

/// How a turning page bends, in shares of its width: thirteen strips that hold together, the outer edge leading. The
/// approved prototype's numbers.
struct BookCurl {
    struct Strip {
        /// Its inner edge: across the page, and toward the reader.
        let x, z: Double
        /// 0 is flat, -π turned over.
        let angle: Double
        /// How much the fold shades it at its inner and its outer edge, 0 to 1.
        let shade: (leading: Double, trailing: Double)
    }

    static let count = 13
    let strips: [Strip]
    /// The leaf's shadow on the page beneath it, 0 to 1.
    let cast: Double
    /// How far across the page the leaf reaches, as it is seen.
    let edge: Double
    /// How far away the eye is.
    static let eye = 1500 / Double(BookArt.size.width)

    /// How far the strips have turned for a share of the turn, so that the leaf's edge goes with the finger: at 30% of
    /// the turn it has crossed 30% of the page. It lifts gently at first, and the last of it leaves the screen at 96%: the
    /// page may take a moment to land, and no edge of paper waits there meanwhile.
    private static func bent(_ turned: Double) -> Double {
        (1 - exp(-turned / 0.08)) * (0.36 + 0.36 * turned + 0.1684 * pow(turned, 8))
    }

    /// - Parameters:
    ///   - turned: 0 lying flat, 1 just out of sight.
    ///   - widths: each strip's share of the width. All alike when nil.
    init(turned: Double, widths: [Double]? = nil) {
        let turned = min(1, max(0, turned)), lag = 0.42, last = Double(Self.count - 1)
        let bent = Self.bent(turned)
        let angles = (0..<Self.count).map { index in
            -Double.pi * BookLight.eased(bent * 0.76 * (1 + lag) - lag * (1 - Double(index) / last))
        }
        // Darkest where the paper stands upright.
        let lean = angles.map { sin(-$0) }
        var x = 0.0, z = 0.0
        strips = angles.indices.map { index in
            let before = lean[max(0, index - 1)], after = lean[min(angles.count - 1, index + 1)]
            let strip = Strip(
                x: x, z: z, angle: angles[index], shade: ((before + lean[index]) / 2, (lean[index] + after) / 2)
            )
            let width = widths?[index] ?? 1 / Double(Self.count)
            x += width * cos(angles[index])
            z -= width * sin(angles[index])
            return strip
        }
        cast = (1 - turned) * min(1, turned * 8)
        let points = strips.dropFirst().map { ($0.x, $0.z) } + [(x, z)]
        edge = points.map { 0.5 + ($0.0 - 0.5) / (1 - $0.1 / Self.eye) }.max() ?? 0
    }
}

/// The turning leaf over the page beneath it. Only this follows the finger, and it is empty at rest.
struct BookTurnLayer: View {
    let pager: BookPager

    var body: some View {
        ZStack {
            // Always there, unlike the leaf: a view that is empty never appears.
            Color.clear
                .onAppear { pager.isOnScreen = true }
                .onDisappear { pager.isOnScreen = false }
                .onChange(of: pager.turnCount) { pager.turnIsDrawn() }
            BookTurningLeaf(turn: pager.turn, progress: pager.progress) { pager.drew($0) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BookTurningLeaf: View, Animatable {
    let turn: BookTurn?
    var progress: Double
    let drawn: (Double) -> Void

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if let turn, let leaf = turn.leaf {
            let _ = drawn(progress)
            BookPageTurn(leaf: leaf, progress: turn.turned(at: progress))
        }
    }
}

/// A leaf of paper at one moment of its turn: 0 lies flat, 1 is turned out of sight.
struct BookPageTurn: UIViewRepresentable {
    let leaf: BookLeaf
    let progress: Double

    func makeUIView(context: Context) -> BookLeafView { BookLeafView() }
    func updateUIView(_ view: BookLeafView, context: Context) { view.show(leaf, turned: progress) }
    static func dismantleUIView(_ view: BookLeafView, coordinator: ()) { view.clear() }
}

/// Thirteen strips of one picture. Each has the page on its front, plain paper on its back, and the fold's shade on both.
final class BookLeafView: UIView {
    private(set) var fronts: [CALayer] = []
    private(set) var backs: [CALayer] = []
    private var frontShades: [CAGradientLayer] = []
    private var backShades: [CAGradientLayer] = []
    /// The leaf's shadow on the page beneath: a little over all of it, and most beside the leaf's edge.
    private let cast = CALayer()
    let fall = CAGradientLayer()
    /// Holds the strips, and the eye that looks at them.
    private let stage = CALayer()
    private var leaf: BookLeaf?
    private var turned = 0.0
    private var widths: [Double] = []

    /// The dark of every shade here (`#05071A`).
    private static let shadow = BookTint(5, 7, 26)
    /// How dark the shadow is over the whole page, and how dark at the leaf's edge. It is gone a quarter of the page on.
    private static let ambient = 0.05, beside = 0.35, reach = 0.25
    /// How far a strip reaches under the next, so no light comes through between them.
    private static let overlap: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        cast.backgroundColor = UIColor(Self.shadow.color()).cgColor
        stage.anchorPoint = CGPoint(x: 0.5, y: 0.45)
        (fall.startPoint, fall.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
        // It fades as light does, quickly and then slowly.
        fall.locations = [0, 0.2, 0.45, 0.7, 1]
        fall.colors = [1, 0.62, 0.28, 0.08, 0].map { Self.shade($0 * Self.beside) }
        layer.addSublayer(cast)
        layer.addSublayer(fall)
        layer.addSublayer(stage)
        for _ in 0..<BookCurl.count {
            for isFront in [true, false] {
                let face = CALayer(), shade = CAGradientLayer()
                (shade.startPoint, shade.endPoint) = (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5))
                for layer in [face, shade] {
                    layer.isDoubleSided = false
                    layer.edgeAntialiasingMask = []
                }
                // Turned about its inner edge. The back is the same strip seen from behind.
                face.anchorPoint = CGPoint(x: 0, y: 0.5)
                face.masksToBounds = true
                face.addSublayer(shade)
                stage.addSublayer(face)
                if isFront { (fronts, frontShades) = (fronts + [face], frontShades + [shade]) }
                else { (backs, backShades) = (backs + [face], backShades + [shade]) }
            }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not from a file") }

    func show(_ leaf: BookLeaf, turned: Double) {
        let isNew = leaf !== self.leaf
        (self.leaf, self.turned) = (leaf, turned)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isNew {
            let paper = UIColor(leaf.back.color()).cgColor
            fronts.forEach { $0.contents = leaf.picture.cgImage }
            backs.forEach { $0.backgroundColor = paper }
        }
        bend()
        CATransaction.commit()
    }

    /// Lets the picture go.
    func clear() {
        leaf = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fronts.forEach { $0.contents = nil }
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cast.frame = bounds
        stage.bounds = bounds
        stage.position = CGPoint(x: bounds.width * 0.5, y: bounds.height * 0.45)
        var eye = CATransform3DIdentity
        eye.m34 = -1 / (BookCurl.eye * bounds.width)
        stage.sublayerTransform = eye
        // Strips begin on whole pixels, so a page lying flat is the page itself, to the pixel.
        let scale = max(1, traitCollection.displayScale), count = CGFloat(BookCurl.count)
        let edges = (0...BookCurl.count).map { (CGFloat($0) * bounds.width / count * scale).rounded() / scale }
        widths = zip(edges, edges.dropFirst()).map { Double(($1 - $0) / bounds.width) }
        for index in fronts.indices {
            let width = edges[index + 1] - edges[index], reach = index == fronts.count - 1 ? width : width + Self.overlap
            fronts[index].bounds = CGRect(x: 0, y: 0, width: reach, height: bounds.height)
            fronts[index].contentsRect = CGRect(x: edges[index] / bounds.width, y: 0, width: reach / bounds.width, height: 1)
            backs[index].bounds = fronts[index].bounds
            frontShades[index].frame = CGRect(x: 0, y: 0, width: reach, height: bounds.height)
            backShades[index].frame = frontShades[index].frame
        }
        bend()
        CATransaction.commit()
    }

    private func bend() {
        guard !widths.isEmpty else { return }
        let curl = BookCurl(turned: turned, widths: widths), width = bounds.width
        cast.opacity = Float(Self.ambient * curl.cast)
        fall.opacity = Float(curl.cast)
        fall.frame = CGRect(x: curl.edge * width, y: 0, width: Self.reach * width, height: bounds.height)
        for (index, strip) in curl.strips.enumerated() {
            let place = CATransform3DRotate(
                CATransform3DMakeTranslation(strip.x * width, 0, strip.z * width), strip.angle, 0, 1, 0
            )
            for face in [fronts[index], backs[index]] { face.position = CGPoint(x: 0, y: bounds.midY) }
            fronts[index].transform = place
            backs[index].transform = CATransform3DRotate(CATransform3DTranslate(place, backs[index].bounds.width, 0, 0), .pi, 0, 1, 0)
            frontShades[index].colors = [strip.shade.leading, strip.shade.trailing].map { Self.shade($0 * 0.42) }
            backShades[index].colors = [strip.shade.trailing, strip.shade.leading].map { Self.shade(0.04 + $0 * 0.36) }
        }
    }

    private static func shade(_ strength: Double) -> CGColor {
        CGColor(srgbRed: shadow.red / 255, green: shadow.green / 255, blue: shadow.blue / 255, alpha: strength)
    }
}
