@preconcurrency import LinkPresentation
import SwiftUI
import UIKit

struct TranscriptLinkPreviewView: View {
    let url: URL

    @Environment(\.openURL) private var openURL
    @Environment(\.transcriptServerOrigin) private var serverOrigin

    @State private var snapshot: TranscriptLinkPreviewSnapshot?
    @State private var previewImage: UIImage?
    @State private var didFail = false
    @State private var isLoading = false
    @State private var admittedURL: URL?
    /// A link off the server's origin fetches its preview only once tapped.
    @State private var isFetchApproved = false

    var body: some View {
        HStack(spacing: 0) {
            Button {
                openURL(url)
            } label: {
                compactCard
            }
            .buttonStyle(.chatTactile(.card))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Opens the web page")

            if showsLoadButton {
                Button {
                    isFetchApproved = true
                } label: {
                    Text("Preview")
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 12)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loadButtonAccessibilityLabel)
                .accessibilityHint("Fetches the page's title and image from that site")
            }
        }
        .frame(minHeight: 84)
        .hxCard(cornerRadius: HXRadius.md)
        .clipShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .accessibilityElement(children: .contain)
        .loadsOnceVisible(id: url) { admittedURL = $0 }
        .task(id: LoadKey(admitted: admittedURL == url, mayFetch: mayFetch)) {
            guard admittedURL == url else { return }
            await loadMetadataIfNeeded(mayFetch: mayFetch)
        }
    }

    private struct LoadKey: Hashable {
        let admitted: Bool
        let mayFetch: Bool
    }

    /// The server's own pages load by themselves; any other site waits for the Preview tap.
    private var mayFetch: Bool {
        isFetchApproved || TranscriptRemoteFetchPolicy.loadsAutomatically(url, serverOrigin: serverOrigin)
    }

    private var showsLoadButton: Bool {
        !mayFetch && snapshot == nil
    }

    /// Shows a preview already in memory either way; goes to the network only when `mayFetch`.
    @MainActor
    private func loadMetadataIfNeeded(mayFetch: Bool) async {
        guard snapshot == nil, !didFail, !isLoading else { return }

        if let cachedSnapshot = await TranscriptLinkPreviewCache.shared.snapshot(for: url) {
            apply(cachedSnapshot)
            return
        }
        guard mayFetch else { return }

        isLoading = true
        let provider = LPMetadataProvider()
        defer {
            isLoading = false
        }

        do {
            let loadedMetadata = try await fetchMetadata(for: url, provider: provider)
            loadedMetadata.originalURL = loadedMetadata.originalURL ?? url
            try Task.checkCancellation()

            let imageData = await loadPreviewImageData(from: loadedMetadata)
            try Task.checkCancellation()

            let loadedSnapshot = TranscriptLinkPreviewSnapshot(
                title: loadedMetadata.title,
                displayURL: loadedMetadata.originalURL ?? loadedMetadata.url ?? url,
                imageData: imageData
            )

            apply(loadedSnapshot)
            await TranscriptLinkPreviewCache.shared.store(loadedSnapshot, for: url)
        } catch {
            if !isCancellation(error) {
                didFail = true
            }
        }
    }

    @MainActor
    private func apply(_ snapshot: TranscriptLinkPreviewSnapshot) {
        self.snapshot = snapshot
        previewImage = snapshot.imageData.flatMap(UIImage.init(data:))
    }

    @MainActor
    private func fetchMetadata(
        for url: URL,
        provider: LPMetadataProvider
    ) async throws -> LPLinkMetadata {
        try Task.checkCancellation()
        let cancellableProvider = TranscriptLinkPreviewMetadataProviderCancellation(provider: provider)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                provider.startFetchingMetadata(for: url) { metadata, error in
                    if let metadata {
                        continuation.resume(returning: metadata)
                    } else {
                        continuation.resume(throwing: error ?? URLError(.cannotParseResponse))
                    }
                }
            }
        } onCancel: {
            cancellableProvider.cancel()
        }
    }

    private func loadPreviewImageData(from metadata: LPLinkMetadata) async -> Data? {
        guard !Task.isCancelled else { return nil }
        guard let itemProvider = metadata.imageProvider ?? metadata.iconProvider else {
            return nil
        }

        if itemProvider.hasItemConformingToTypeIdentifier("public.image") {
            let imageData = await withCheckedContinuation { continuation in
                itemProvider.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in
                    continuation.resume(returning: data)
                }
            }

            if let image = imageData.flatMap(UIImage.init(data:)) {
                return await thumbnailData(from: image)
            }
        }

        guard !Task.isCancelled else { return nil }

        if itemProvider.canLoadObject(ofClass: UIImage.self) {
            let image = await withCheckedContinuation { continuation in
                itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    continuation.resume(returning: object as? UIImage)
                }
            }

            if let image {
                return await thumbnailData(from: image)
            }
        }

        return nil
    }

    private func thumbnailData(from image: UIImage) async -> Data? {
        guard !Task.isCancelled else { return nil }

        return await withTaskGroup(of: Data?.self) { group in
            group.addTask(priority: .utility) {
                guard !Task.isCancelled else { return nil }
                return TranscriptLinkPreviewThumbnailRenderer.thumbnailData(from: image)
            }

            guard let thumbnailData = await group.next() else {
                return nil
            }
            group.cancelAll()
            guard !Task.isCancelled else { return nil }
            return thumbnailData
        }
    }
}

@MainActor
private final class TranscriptLinkPreviewMetadataProviderCancellation: @unchecked Sendable {
    private let provider: LPMetadataProvider

    init(provider: LPMetadataProvider) {
        self.provider = provider
    }

    nonisolated func cancel() {
        Task { @MainActor [weak self] in
            // LPMetadataProvider is non-Sendable. The provider is created and
            // started on MainActor, so cancellation re-enters MainActor before
            // touching the provider from Swift's synchronous cancellation hook.
            self?.provider.cancel()
        }
    }
}

private enum TranscriptLinkPreviewThumbnailRenderer {
    static func thumbnailData(from image: UIImage) -> Data? {
        guard !Task.isCancelled else { return nil }
        guard image.size.width > 0, image.size.height > 0 else { return nil }

        let targetSize = CGSize(width: 164, height: 164)
        let sourceSize = image.size
        let scale = max(
            targetSize.width / sourceSize.width,
            targetSize.height / sourceSize.height
        )
        let scaledSize = CGSize(
            width: sourceSize.width * scale,
            height: sourceSize.height * scale
        )
        let origin = CGPoint(
            x: (targetSize.width - scaledSize.width) / 2,
            y: (targetSize.height - scaledSize.height) / 2
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let thumbnail = renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: scaledSize))
        }

        return thumbnail.jpegData(compressionQuality: 0.8) ?? thumbnail.pngData()
    }
}

private extension TranscriptLinkPreviewView {
    private func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError || Task.isCancelled {
            return true
        }

        if let urlError = error as? URLError {
            return urlError.code == .cancelled
        }

        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    private var accessibilityLabel: String {
        if let host = url.host, !host.isEmpty {
            return String(localized: "Link preview for \(host)")
        }

        return String(localized: "Link preview")
    }

    private var loadButtonAccessibilityLabel: String {
        if let host = url.host, !host.isEmpty {
            return String(localized: "Load preview from \(host)")
        }

        return String(localized: "Load preview")
    }

    private var compactCard: some View {
        HStack(spacing: 10) {
            thumbnail

            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(2)

                Text(displaySubtitle)
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 10)
        }
        .frame(minHeight: 84, alignment: .center)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let previewImage {
            Image(uiImage: previewImage)
                .resizable()
                .scaledToFill()
                .frame(width: 84, height: 84)
                .clipped()
        } else {
            Image(systemName: "link")
                .font(.system(size: 18, weight: .semibold)) // design-drift: allow (SF Symbol in a fixed-size control)
                .foregroundStyle(Color.accentColor)
                .frame(width: 84, height: 84)
                .background(Color.accentColor.opacity(0.12))
        }
    }

    private var displayTitle: String {
        if let title = snapshot?.title {
            return title
        }

        if let host = url.host, !host.isEmpty {
            return host
        }

        return String(localized: "Link")
    }

    /// The whole address until a preview loads, so an unloaded card shows where a tap goes.
    private var displaySubtitle: String {
        guard snapshot != nil else { return url.absoluteString }
        if let host = displayURL?.host, !host.isEmpty {
            return host
        }

        return url.absoluteString
    }

    private var displayURL: URL? {
        snapshot?.displayURL ?? url
    }
}

/// A Brain page a reply cites with a Markdown link: `[Title](brain://wiki/id)`.
struct BrainCitation: Equatable, Identifiable {
    let title: String
    let url: URL
    let module: BrainModuleID

    var id: String { url.absoluteString }

    /// The Brain page the chip opens, which zooms out of the chip.
    var destination: ShellPushDestination {
        guard let (module, id) = BrainLink.ref(from: url) else { return .brainRoute(.module(module)) }
        return .brainRoute(.page(module, id))
    }

    /// Most cards a reply shows; the rest stay inline links.
    static let limit = 3

    private static let pattern = try? NSRegularExpression(pattern: #"\[([^\]\n]+)\]\((brain://[^)\s]+)\)"#)

    /// The distinct Brain pages `markdown` links to, in order, up to `limit`.
    static func citations(in markdown: String) -> [BrainCitation] {
        guard markdown.contains("brain://"), let pattern else { return [] }
        var seen: Set<String> = []
        var result: [BrainCitation] = []
        let range = NSRange(markdown.startIndex..., in: markdown)
        for match in pattern.matches(in: markdown, range: range) {
            guard let titleRange = Range(match.range(at: 1), in: markdown),
                  let urlRange = Range(match.range(at: 2), in: markdown),
                  let url = URL(string: String(markdown[urlRange])),
                  let (module, _) = BrainLink.ref(from: url),
                  seen.insert(url.absoluteString).inserted
            else { continue }
            let title = markdown[titleRange].trimmingCharacters(in: .whitespaces)
            result.append(BrainCitation(title: title.isEmpty ? module.defaultTitle : title, url: url, module: module))
            if result.count == limit { break }
        }
        return result
    }
}

extension BrainCitation {
    /// `markdown` without its last paragraph when that paragraph only lists Brain links that
    /// `citations` already draws as chips (a reply ending in a list of its sources), so the
    /// links don't show twice. Anything else in the paragraph keeps it.
    static func withoutChippedLinkLine(_ markdown: String, citations: [BrainCitation]) -> String {
        guard !citations.isEmpty, let pattern else { return markdown }
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = trimmed.range(of: "\n\n", options: .backwards)?.upperBound ?? trimmed.startIndex
        let paragraph = String(trimmed[start...])
        let range = NSRange(paragraph.startIndex..., in: paragraph)
        let matches = pattern.matches(in: paragraph, range: range)
        let chipped = Set(citations.map(\.url.absoluteString))
        guard !matches.isEmpty, matches.allSatisfy({ match in
            Range(match.range(at: 2), in: paragraph).map { chipped.contains(String(paragraph[$0])) } ?? false
        }) else { return markdown }
        let rest = pattern.stringByReplacingMatches(in: paragraph, range: range, withTemplate: "")
        guard rest.allSatisfy({ $0.isWhitespace || "·•|,;-–—*".contains($0) }) else { return markdown }
        return String(trimmed[..<start]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The Brain pages a reply cites, as one row of knowledge chips under it (DESIGN.md
/// § Components). Tapping one opens it through the transcript's link router, like the
/// inline link.
struct BrainCitationChips: View {
    let citations: [BrainCitation]

    @Environment(\.openURL) private var openURL

    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(citations) { citation in
                Button {
                    openURL(citation.url)
                } label: {
                    // A taller hit area than the chip draws, so a dense row still gets
                    // near-44 pt targets.
                    HXChip(paper: .knowledge, symbol: "leaf", label: citation.title)
                        .zoomSource(for: citation.destination)
                        .contentShape(.interaction, Capsule().inset(by: -7))
                }
                .buttonStyle(.hxPress(.capsule))
                .accessibilityLabel(Text(verbatim: "\(citation.title), \(citation.module.defaultTitle)"))
                .accessibilityHint(Text("Opens the Brain page"))
            }
        }
    }
}
