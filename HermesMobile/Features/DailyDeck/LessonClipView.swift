import SwiftUI
import WebKit

/// A clip in a lesson: its poster until he taps play, then YouTube's player from the clip's start to its end. Under
/// it, what to look for and the same moment in the YouTube app. Leaving the card stops it.
struct LessonClipView: View {
    let clip: LessonClip
    let palette: DeckPalette
    let isCurrent: Bool

    @State private var isPlaying = false
    @State private var failed = false
    @State private var showsSignIn = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.md) {
            player
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            if failed {
                HXFailedView(title: "Couldn't play the clip", message: "YouTube didn't load. Check your connection.", style: .inline) { play() }
            }
            if let watch = clip.watch {
                Label { Text(verbatim: watch).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "eye") }
                    .font(AppFont.body(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                    .accessibilityLabel(Text(verbatim: "Watch for: \(watch)"))
            }
            let source = [clip.channel, clip.title].compactMap { $0 }.joined(separator: " · ")
            if !source.isEmpty {
                Text(verbatim: source)
                    .font(AppFont.footnote())
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let url = clip.watchURL {
                Button {
                    isPlaying = false
                    openURL(url)
                } label: { Label("Open in YouTube", systemImage: "arrow.up.right") }
                    .buttonStyle(.hxSecondary(.large))
            }
            Button("Seeing ads? Sign in to YouTube") { showsSignIn = true }
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(palette.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact)
                .contentShape(Rectangle())
                .buttonStyle(.hxPress(.row))
        }
        .onChange(of: isCurrent) { _, current in if !current { isPlaying = false } }
        .sheet(isPresented: $showsSignIn) { YouTubeSignInSheet().presentationDragIndicator(.visible) }
        .onChange(of: showsSignIn) { _, shows in if shows { isPlaying = false } }
    }

    @ViewBuilder
    private var player: some View {
        if isPlaying, let url = clip.playerURL {
            YouTubeWebView(url: url) {
                isPlaying = false
                failed = true
            }
            .background(Color.black) // design-drift: allow a video's own letterbox
        } else {
            Button { play() } label: { poster }
                .buttonStyle(.hxPress(.card))
                .accessibilityLabel(Text(verbatim: "Play the clip, \(clip.length)"))
        }
    }

    private func play() {
        failed = false
        isPlaying = true
    }

    private var poster: some View {
        Color.black // design-drift: allow a video's own letterbox
            .overlay {
                AsyncImage(url: clip.posterURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Color.clear }
            }
            .clipped()
            .overlay {
                Image(systemName: "play.fill")
                    .font(AppFont.title2(weight: .semibold))
                    .foregroundStyle(palette.colors.onGlow)
                    .frame(width: 64, height: 64)
                    .background(palette.colors.glow, in: Circle())
            }
            .overlay(alignment: .bottomTrailing) {
                Text(verbatim: clip.length)
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(.white) // design-drift: allow on a video, as YouTube marks its lengths
                    .padding(.horizontal, HXSpace.sm)
                    .padding(.vertical, HXSpace.xs)
                    .background(.black.opacity(0.75), in: Capsule())
                    .padding(HXSpace.sm)
            }
    }
}

/// YouTube's own page in a web view that keeps its cookies, so a sign-in lasts between clips. The player is loaded
/// as the page itself, not in a frame, where those cookies would not reach it.
struct YouTubeWebView: UIViewRepresentable {
    let url: URL
    /// Whether links stay in this view (signing in) or open outside it (the player).
    var staysInside = false
    /// The page couldn't load.
    var onFailure: () -> Void = {}

    /// YouTube's player refuses a page that doesn't say where it is embedded.
    static let referer = "https://hermex.local/"

    func makeCoordinator() -> Coordinator { Coordinator(staysInside: staysInside, onFailure: onFailure) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        // He already tapped play on the poster.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = staysInside
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        var request = URLRequest(url: url)
        request.setValue(Self.referer, forHTTPHeaderField: "Referer")
        webView.load(request)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.pauseAllMediaPlayback()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let staysInside: Bool
        private let onFailure: () -> Void

        init(staysInside: Bool, onFailure: @escaping () -> Void = {}) {
            self.staysInside = staysInside
            self.onFailure = onFailure
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { report(error) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { report(error) }

        /// A page that was cancelled, or a link sent outside, isn't a failure.
        private func report(_ error: Error) {
            let error = error as NSError
            let isCancelled = error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
            let isSentOutside = error.domain == "WebKitErrorDomain" && error.code == 102
            if !isCancelled, !isSentOutside { onFailure() }
        }

        /// The player's page and what it loads stay; a link out of it opens in YouTube or the browser.
        static func opensOutside(_ url: URL, isMainFrame: Bool) -> Bool {
            isMainFrame && !(url.host() == "www.youtube.com" && url.path().hasPrefix("/embed/")) && url.scheme != "about"
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard !staysInside, let url = action.request.url,
                  Self.opensOutside(url, isMainFrame: action.targetFrame?.isMainFrame ?? true) else { return .allow }
            await Self.open(url)
            return .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let url = action.request.url else { return nil }
            if staysInside { webView.load(action.request) } else { Task { await Self.open(url) } }
            return nil
        }

        @MainActor
        private static func open(_ url: URL) async {
            guard url.scheme == "https" else { return }
            await UIApplication.shared.open(url)
        }
    }
}

/// Google's own sign-in page. He types into Google's page; Hermex reads nothing from it.
private struct YouTubeSignInSheet: View {
    @Environment(\.dismiss) private var dismiss

    static let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")

    var body: some View {
        NavigationStack {
            Group {
                if let url = Self.url { YouTubeWebView(url: url, staysInside: true).ignoresSafeArea(edges: .bottom) }
            }
            .hxNavigationTitle("YouTube")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
