import SwiftUI

/// The zoom a card or chip opens its screen with: the stack's namespace, and the modifiers that
/// mark a source and a destination. Which screens zoom is `ShellPushDestination.zoomsFromSource`.

private struct ShellZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// The namespace the shell's stack matches zoom sources in; nil outside the stack.
    var shellZoomNamespace: Namespace.ID? {
        get { self[ShellZoomNamespaceKey.self] }
        set { self[ShellZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    /// Marks this card or chip as where `destination` opens from: pushing it zooms out of
    /// this view, and going back shrinks the screen into it. A card passes its `cornerRadius`;
    /// a chip passes none, because the zoom's clip takes the radius literally (no clamping to a
    /// capsule) and an oversized one clips the chip away entirely. Does nothing outside the
    /// shell's stack.
    func zoomSource(for destination: ShellPushDestination, cornerRadius: CGFloat? = nil) -> some View {
        modifier(ZoomSourceModifier(destination: destination, cornerRadius: cornerRadius))
    }

    /// Opens a pushed screen with a zoom out of its source, for destinations that have one.
    func zoomDestination(_ destination: ShellPushDestination, in namespace: Namespace.ID) -> some View {
        modifier(ZoomDestinationModifier(destination: destination, namespace: namespace))
    }
}

private struct ZoomSourceModifier: ViewModifier {
    let destination: ShellPushDestination
    let cornerRadius: CGFloat?
    @Environment(\.shellZoomNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace, let cornerRadius {
            content.matchedTransitionSource(id: destination, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
        } else if let namespace {
            content.matchedTransitionSource(id: destination, in: namespace)
        } else {
            content
        }
    }
}

private struct ZoomDestinationModifier: ViewModifier {
    let destination: ShellPushDestination
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if destination.zoomsFromSource {
            content.navigationTransition(.zoom(sourceID: destination, in: namespace))
        } else {
            content
        }
    }
}
