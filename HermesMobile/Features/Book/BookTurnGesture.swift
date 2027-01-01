import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// The finger that turns the pages. It takes hold only of a clearly sideways drag that nothing else owns
/// (`BookTurnRule.takes`), or of a page that is already moving. A button under it isn't pressed then.
struct BookTurnGesture: UIGestureRecognizerRepresentable {
    let turner: BookTurner

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Owner { Owner(turner: turner) }

    func makeUIGestureRecognizer(context: Context) -> BookTurnRecognizer {
        let recognizer = BookTurnRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        recognizer.canCatch = { [turner] in turner.canCatch }
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: BookTurnRecognizer, context: Context) {
        let moved = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began: turner.dragBegan(moved)
        case .changed: turner.dragMoved(moved)
        case .ended: turner.dragEnded(moved, speed: recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: turner.dragLost()
        default: break
        }
    }

    @MainActor
    final class Owner: NSObject, UIGestureRecognizerDelegate {
        let turner: BookTurner
        init(turner: BookTurner) { self.turner = turner }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let moved = pan.translation(in: view), at = pan.location(in: view)
            let start = CGPoint(x: at.x - moved.x, y: at.y - moved.y)
            if turner.canCatch { return BookTurnRule.catches(start: start.x) }
            return BookTurnRule.takes(
                start: start.x, moved: CGSize(width: moved.x, height: moved.y), isOwned: isOwned(at: view.convert(start, to: nil), view.window)
            )
        }

        /// The sun, the hours, a microphone that listens, and the field he types in keep their finger.
        private func isOwned(at point: CGPoint, _ window: UIWindow?) -> Bool {
            if turner.touch.isTaken || turner.touch.isSpeaking { return true }
            guard turner.touch.isTyping else { return false }
            return sequence(first: window?.hitTest(point, with: nil), next: { $0?.superview }).prefix { $0 != nil }.contains { $0?.isFirstResponder == true }
        }
    }
}

final class BookTurnRecognizer: UIPanGestureRecognizer {
    /// A page is moving, so the touch itself takes hold of it.
    var canCatch: () -> Bool = { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if state == .possible, canCatch(), let touch = touches.first, BookTurnRule.catches(start: touch.location(in: view).x) { state = .began }
    }

    /// The picture follows every touch from its first moment. That must not keep the page from turning.
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
