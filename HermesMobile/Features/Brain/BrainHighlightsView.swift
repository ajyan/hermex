import SwiftData
import SwiftUI

/// Highlights: a Books / YouTube switch over the one `highlights` list. Books are a
/// three-column grid of title tiles; videos are cover rows with the channel. Pushed
/// as `.brainRoute(.module(.highlights))`; owns no `NavigationStack`.
struct BrainHighlightsView: View {
    enum Segment: Hashable, CaseIterable {
        case books, videos

        var title: String {
            switch self {
            case .books: "Books"
            case .videos: "YouTube"
            }
        }
    }

    /// Pushes onto the shell's stack; book tiles push through this, not `NavigationLink`.
    private let push: (BrainRoute) -> Void
    @State private var viewModel: BrainListViewModel
    @State private var segment: Segment = .books
    @State private var didLoad = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        server: URL,
        modelContext: ModelContext,
        onAPIError: @escaping (Error) -> Void,
        push: @escaping (BrainRoute) -> Void
    ) {
        self.push = push
        let client = APIClientBrainAdapter(apiClient: APIClient(baseURL: server))
        let cache = BrainCacheHandle(server: server, context: modelContext)
        _viewModel = State(initialValue: BrainListViewModel(
            module: .highlights, client: client, cache: cache, onAPIError: onAPIError))
    }

    var body: some View {
        List {
            Section {
                Picker(selection: $segment) {
                    ForEach(Segment.allCases, id: \.self) { segment in
                        Text(verbatim: segment.title).tag(segment)
                    }
                } label: {
                    Text(verbatim: "Highlights")
                }
                .pickerStyle(.segmented)
                .brainListClearRow()
            }
            BrainListStateView(viewModel: viewModel, inline: true) { list in
                segmentSection(list)
                Section {
                    EmptyView()
                } footer: {
                    // An empty segment shows the page spinner in its own row instead.
                    BrainListFooter(viewModel: viewModel, showsPageSpinner: !segmentItems(list).isEmpty)
                }
            }
        }
        .brainListStyle()
        .hxLoadSwap(viewModel.state.phase)
        .refreshable { await viewModel.load() }
        .hxNavigationTitle(BrainModuleID.highlights.defaultTitle)
        .background(Color.hxCanvas.ignoresSafeArea())
        // The saved copy before the first frame, so the list opens on it.
        .onAppear { viewModel.showSavedCopy() }
        .task {
            // Load once; a pop back from a book keeps the pages already scrolled.
            // Re-run a first load that was cancelled before it answered, saved copy or not.
            guard !didLoad || !viewModel.hasFetched else { return }
            didLoad = true
            await viewModel.load()
        }
    }

    private func segmentSection(_ list: BrainList) -> some View {
        let items = segmentItems(list)
        let lastID = items.last?.id
        return Section {
            if items.isEmpty {
                emptySegment
                    // This segment may only start on a later page: page on each time the
                    // list grows, until it fills or the cursor runs out. A failed page
                    // stops here and offers a retry.
                    .task(id: list.items.count) {
                        if list.nextCursor != nil { await viewModel.loadMore() }
                    }
            } else if segment == .books {
                BrainCardRows(
                    items: items,
                    columns: BrainListLayout.columnCount(3, dynamicType: dynamicTypeSize),
                    style: .tile,
                    destination: { .brainRoute(.page(.highlights, $0)) },
                    open: { push(.page(.highlights, $0)) },
                    onLastAppear: loadMore
                )
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: ShellPushDestination.brainRoute(.page(.highlights, item.id))) {
                        BrainCoverRow(item: item)
                            .brainZoomSource(.page(.highlights, item.id))
                    }
                    .hxListCardRow(HXListCardPosition(index, of: items.count))
                    .onAppear { if item.id == lastID { loadMore() } }
                }
            }
        }
    }

    private func segmentItems(_ list: BrainList) -> [BrainItem] {
        let split = BrainListLayout.splitHighlights(list)
        return segment == .books ? split.books : split.videos
    }

    /// An empty segment: the page spinner while a page loads, a retry when the last
    /// page failed, otherwise the empty copy.
    private var emptySegment: some View {
        Group {
            if viewModel.isLoadingMore {
                ProgressView()
            } else if viewModel.loadMoreFailed {
                HXFailedView(title: "Couldn't load more", style: .inline, retry: loadMore)
            } else if viewModel.isShowingCachedCopy, viewModel.list?.nextCursor != nil {
                // The saved copy is only the first page; this segment may start on a later one.
                Text(verbatim: "Offline. More are on the server.")
                    .hxText(.rowSubtitle)
            } else {
                Text(verbatim: segment == .books ? "No book highlights yet" : "No videos yet")
                    .hxText(.rowSubtitle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, HXSpace.xl)
        .brainListClearRow()
    }

    private func loadMore() {
        Task { await viewModel.loadMore() }
    }
}

/// One book's highlights as quote cards in the serif `quote` voice, each with its
/// note in `meta`. Long-press copies a highlight. Pushed as
/// `.brainRoute(.page(.highlights, "book:…"))`; owns no `NavigationStack`.
struct BrainHighlightsBookView: View {
    @State private var viewModel: BrainPageViewModel
    @State private var didLoad = false

    /// Whether a highlights page id names a book (and so gets this view).
    static func isBook(module: BrainModuleID, id: String) -> Bool {
        module == .highlights && id.hasPrefix("book:")
    }

    init(id: String, server: URL, modelContext: ModelContext, onAPIError: @escaping (Error) -> Void) {
        let client = APIClientBrainAdapter(apiClient: APIClient(baseURL: server))
        let cache = BrainCacheHandle(server: server, context: modelContext)
        _viewModel = State(initialValue: BrainPageViewModel(
            module: .highlights, id: id, client: client, cache: cache, onAPIError: onAPIError))
    }

    var body: some View {
        content
            .hxLoadSwap(viewModel.state.phase)
            .hxNavigationTitle(viewModel.page?.item.title ?? "")
            .background(Color.hxCanvas.ignoresSafeArea())
            // The saved copy before the first frame, so the zoom into the book lands on it.
            .onAppear { viewModel.showSavedCopy() }
            .task {
                // Re-run a first load that was cancelled before it answered, saved copy or not.
                guard !didLoad || !viewModel.hasFetched else { return }
                didLoad = true
                await viewModel.load()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            BrainPagePlaceholder(label: "Loading book")
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: "No Brain on this server") } icon: { Image(systemName: "brain") }
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load this book", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let page):
            BrainHighlightsBookContent(page: page, isShowingCachedCopy: viewModel.isShowingCachedCopy)
                .refreshable { await viewModel.load() }
        }
    }
}

/// The loaded book: a header (title, author, count) and the topics it belongs to, over its quote cards.
struct BrainHighlightsBookContent: View {
    let page: BrainPage
    var isShowingCachedCopy = false

    static func countLabel(_ count: Int) -> String {
        count == 1 ? "1 highlight" : "\(count) highlights"
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: HXSpace.md) {
                header
                    .padding(.bottom, HXSpace.sm)
                // Before the quotes: a book can hold hundreds, and nothing after them would be found.
                if !page.topics.isEmpty {
                    BrainTopicsSection(page: page, zoom: BrainTopicsSection.claims(page.topics))
                        .padding(.bottom, HXSpace.sm)
                }
                if page.highlights.isEmpty {
                    Text(verbatim: "No highlights in this book yet")
                        .hxText(.rowSubtitle)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, HXSpace.xl)
                }
                // A page's highlights never reorder, so their position is a stable id.
                ForEach(Array(page.highlights.enumerated()), id: \.offset) { _, highlight in
                    BrainQuoteCard(highlight: highlight)
                }
                if isShowingCachedCopy {
                    Text(verbatim: "Offline, showing saved copy")
                        .hxText(.meta)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, HXSpace.sm)
                }
            }
            .padding(HXSpace.lg)
        }
        .adaptiveReadableScrollContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            Text(verbatim: page.item.title)
                .hxText(.readerTitle)
                .accessibilityAddTraits(.isHeader)
            if !page.item.subtitle.isEmpty {
                Text(verbatim: page.item.subtitle)
                    .hxText(.rowSubtitle)
            }
            Text(verbatim: Self.countLabel(page.highlights.count))
                .hxText(.meta)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One highlight: the quote in the serif voice on a surface card, the note below in
/// `meta`. Long-press offers Copy.
struct BrainQuoteCard: View {
    let highlight: BrainHighlight

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            Text(verbatim: highlight.text)
                .hxText(.quote)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note = highlight.note, !note.isEmpty {
                Text(verbatim: note)
                    .hxText(.meta)
            }
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, HXSpace.cardInset)
        .hxClippedCard()
        .contentShape(.contextMenuPreview, BrainStyle.cardShape())
        .contextMenu {
            Button(action: copy) {
                Label { Text(verbatim: "Copy") } icon: { Image(systemName: "doc.on.doc") }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text(verbatim: "Copy"), copy)
    }

    private func copy() {
        UIPasteboard.general.string = highlight.text
    }
}
