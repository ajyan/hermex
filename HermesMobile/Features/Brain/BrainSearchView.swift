import SwiftUI

/// Every search result in one module ("See all" from the Brain home). Pushed onto
/// the shell's stack as `.brainRoute(.searchAll(_:query:))`; owns no `NavigationStack`.
struct BrainSearchView: View {
    let module: BrainModuleID
    private let initialQuery: String
    @State private var viewModel: BrainSearchViewModel
    @State private var didStart = false

    init(module: BrainModuleID, query: String, server: URL, onAPIError: @escaping (Error) -> Void) {
        self.module = module
        self.initialQuery = query
        let client = APIClientBrainAdapter(apiClient: APIClient(baseURL: server))
        // Inert until `query` is set in `.task`, so a discarded init never searches.
        _viewModel = State(initialValue: BrainSearchViewModel(client: client, onAPIError: onAPIError))
    }

    var body: some View {
        List {
            BrainSearchResults(
                query: viewModel.query,
                result: viewModel.result,
                isSearching: viewModel.isSearching,
                didFail: viewModel.didFail,
                moduleTitles: [:],
                showsSeeAll: false,
                onRetry: { viewModel.resume() }
            )
        }
        .brainListStyle()
        .brainSearchMotion(viewModel)
        .hxNavigationTitle(module.defaultTitle)
        .searchable(
            text: $viewModel.query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text(verbatim: "Search \(module.defaultTitle.lowercased())")
        )
        .autocorrectionDisabled()
        .task {
            guard didStart else {
                didStart = true
                viewModel.moduleFilter = module
                viewModel.query = initialQuery
                return
            }
            viewModel.resume()
        }
        .onDisappear { viewModel.cancel() }
    }
}

/// Grouped search results as `List` sections: a header per module, one row per hit,
/// and "See all N" when the server holds more. Also shows the inline searching,
/// failed and no-results states. Renders nothing below the 2-character minimum.
struct BrainSearchResults: View {
    let query: String
    let result: BrainSearchResult?
    let isSearching: Bool
    let didFail: Bool
    /// Server-provided module titles; a missing one falls back to `defaultTitle`.
    let moduleTitles: [BrainModuleID: String]
    let showsSeeAll: Bool
    /// Runs the failed search again.
    let onRetry: () -> Void

    /// The query the view model actually searches for.
    static func trimmed(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when a query is long enough to search (the view model's minimum).
    static func isActive(_ query: String) -> Bool {
        trimmed(query).count >= 2
    }

    /// What the list holds for a query: its rows, decided apart from the view so they can be tested.
    enum Content: Equatable {
        /// A query too short to search, or nothing asked yet.
        case none
        case failed
        /// The spinner row: a search with no results on screen to keep.
        case searching
        case noMatches
        /// The matching groups. While the next search runs they hold still and `searchingIn` names the
        /// group whose header carries the searching mark (the first); there is no spinner row, which
        /// would push every result down a line on each keystroke.
        case groups([BrainSearchGroup], searchingIn: BrainModuleID?)
    }

    static func content(query: String, result: BrainSearchResult?, isSearching: Bool, didFail: Bool) -> Content {
        guard isActive(query) else { return .none }
        if didFail { return .failed }
        guard let result else { return isSearching ? .searching : .none }
        let groups = result.groups.filter { !$0.items.isEmpty }
        if groups.isEmpty { return isSearching ? .searching : .noMatches }
        return .groups(groups, searchingIn: isSearching ? groups.first?.module : nil)
    }

    var body: some View {
        switch Self.content(query: query, result: result, isSearching: isSearching, didFail: didFail) {
        case .none:
            EmptyView()
        case .failed:
            HXFailedView(title: "Couldn't search", message: "Check your connection.", style: .inline, retry: onRetry)
                .hxListCardRow(.only)
        case .searching:
            progressRow
        case .noMatches:
            ContentUnavailableView.search(text: Self.trimmed(query))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        case .groups(let groups, let searchingIn):
            ForEach(groups, id: \.module) { group in
                section(for: group, showsProgress: group.module == searchingIn)
            }
        }
    }

    /// A small inline spinner; search never takes over the screen.
    private var progressRow: some View {
        ProgressView()
            .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact)
            .accessibilityLabel(Text(verbatim: "Searching"))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func section(for group: BrainSearchGroup, showsProgress: Bool) -> some View {
        Section {
            // The server sends each page once per module, so a hit's route is its row's alone.
            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, ref in
                NavigationLink(value: ShellPushDestination.brainRoute(.page(ref.module, ref.id))) {
                    BrainSearchResultRow(ref: ref)
                        .brainZoomSource(.page(ref.module, ref.id))
                }
                .hxListCardRow(HXListCardPosition(index, of: group.items.count,
                                                  hasMore: showsSeeAll && group.total > group.items.count))
            }
            if showsSeeAll, group.total > group.items.count {
                NavigationLink(
                    value: ShellPushDestination.brainRoute(.searchAll(group.module, query: Self.trimmed(query)))
                ) {
                    Text(verbatim: "See all \(group.total)")
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.accentColor)
                        .frame(minHeight: HXSpace.rowCompact)
                        .brainZoomSource(.searchAll(group.module, query: Self.trimmed(query)))
                }
                .hxListCardRow(HXListCardPosition(isFirst: group.items.isEmpty))
            }
        } header: {
            HXSectionHeader(
                title: moduleTitles[group.module] ?? group.module.defaultTitle,
                count: group.total
            )
            // An overlay, so the mark coming and going never changes the header's height.
            .overlay(alignment: .trailing) {
                if showsProgress {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text(verbatim: "Searching"))
                        .transition(.opacity)
                }
            }
            .hxListSectionHeader()
        }
    }
}

extension View {
    /// A search list's motion: one `swap` for the whole result set as a search lands (rows added and
    /// removed), and `quickState` for the searching mark coming and going. Rows never stagger while he
    /// types. Put it on the `List` that holds `BrainSearchResults`, since a list animates its own row changes.
    func brainSearchMotion(_ viewModel: BrainSearchViewModel) -> some View {
        modifier(BrainSearchMotion(result: viewModel.result, isSearching: viewModel.isSearching))
    }
}

private struct BrainSearchMotion: ViewModifier {
    let result: BrainSearchResult?
    let isSearching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .animation(HXMotion.swap(reduceMotion: reduceMotion), value: result)
            .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: isSearching)
    }
}

/// One reference row (search hits, the reader's Linked from and Further reading): a
/// monogram for people, the kind's icon tile for everything else, the title, and a subtitle
/// (the matching snippet unless the caller passes another).
struct BrainSearchResultRow: View {
    let ref: BrainRef
    private let subtitle: String?
    @ScaledMetric(relativeTo: .body) private var side = BrainStyle.searchThumbnailSize
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Off when the row's section shows one kind only.
    private let showsLeading: Bool

    init(ref: BrainRef, subtitle: String? = nil, showsLeading: Bool = true) {
        self.ref = ref
        self.subtitle = subtitle ?? ref.snippet
        self.showsLeading = showsLeading
    }

    var body: some View {
        HXRow(
            leading: { leading },
            title: ref.title.isEmpty ? ref.id : ref.title,
            subtitle: subtitle,
            // At accessibility sizes the title wraps in full; two lines would cut most of it.
            titleLineLimit: dynamicTypeSize.isAccessibilitySize ? nil : 2
        )
    }

    @ViewBuilder
    private var leading: some View {
        if !showsLeading {
            EmptyView()
        } else if ref.module == .people {
            BrainMonogram(name: ref.title, size: side)
        } else {
            BrainModuleIcon(systemName: ref.module.symbolName, paper: ref.module.paper)
        }
    }
}
