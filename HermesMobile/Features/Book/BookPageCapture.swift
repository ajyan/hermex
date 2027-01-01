import SwiftUI

/// Takes the picture a page bends with. Pictures stay in memory and are never taken while the app isn't in front,
/// because a page may hold private words.
@MainActor
final class BookPageCapture {
    /// Lies behind the pages, as large as they are.
    fileprivate(set) weak var anchor: UIView?
    /// What the pages find in their environment.
    fileprivate(set) var environment = EnvironmentValues()
    /// What the pages keep clear of: the clock, and the home bar.
    var safeArea = EdgeInsets()

    /// Where the pages are, while all of them is on screen. With the menu half open there is no picture to take.
    private var place: (window: UIWindow, frame: CGRect)? {
        guard UIApplication.shared.applicationState == .active, let anchor, let window = anchor.window else { return nil }
        let frame = anchor.convert(anchor.bounds, to: window)
        return frame.width > 0 && window.bounds.insetBy(dx: -1, dy: -1).contains(frame) ? (window, frame) : nil
    }

    /// Something is presented over the book: a sheet, a menu, a question.
    var isCovered: Bool { Self.isCovered(anchor?.window) }
    static func isCovered(_ window: UIWindow?) -> Bool { window?.rootViewController?.presentedViewController != nil }

    /// The page on screen, as it is, without what may lie over the screen it is in.
    func pageOnScreen() -> UIImage? {
        guard let (_, frame) = place, let anchor else { return nil }
        let owner = sequence(first: anchor as UIResponder, next: \.next).first { $0 is UIViewController } as? UIViewController
        guard let screen = owner?.view else { return nil }
        let at = anchor.convert(anchor.bounds.origin, to: screen)
        return image(of: screen, in: CGRect(origin: CGPoint(x: -at.x, y: -at.y), size: screen.bounds.size), size: frame.size, isNew: false)
    }

    /// A page that isn't on screen, laid out behind everything for the one picture.
    func picture(of page: some View) -> UIImage? {
        guard let (window, frame) = place else { return nil }
        let host = UIHostingController(rootView: page.environment(\.self, environment))
        host.view.frame = frame
        window.insertSubview(host.view, at: 0)
        defer { host.view.removeFromSuperview() }
        let there = host.view.safeAreaInsets
        host.additionalSafeAreaInsets = UIEdgeInsets(
            top: safeArea.top - there.top, left: 0, bottom: safeArea.bottom - there.bottom, right: 0
        )
        host.view.layoutIfNeeded()
        return image(of: host.view, in: host.view.bounds, size: frame.size, isNew: true)
    }

    private func image(of view: UIView, in rect: CGRect, size: CGSize, isNew: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque, format.preferredRange) = (view.traitCollection.displayScale, true, .standard)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            view.drawHierarchy(in: rect, afterScreenUpdates: isNew)
        }
    }
}

/// Tells a capture where the pages are.
struct BookPageAnchor: UIViewRepresentable {
    let capture: BookPageCapture

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { (capture.anchor, capture.environment) = (view, context.environment) }
}
