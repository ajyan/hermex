import SwiftData
import SwiftUI

/// A sectioned list's sections and zoom claims, kept for a list revision (`BrainListViewModel.revision`),
/// so a body pass that doesn't change the list (the page spinner coming and going, a query typed)
/// reuses them instead of walking every loaded item again.
@MainActor
final class BrainListSectionsMemo {
    private var revision: Int?
    private var kept = BrainListLayout.Sectioned()

    func sectioned(_ list: BrainList, module: BrainModuleID, revision: Int) -> BrainListLayout.Sectioned {
        if self.revision == revision { return kept }
        let sections = BrainListLayout.sections(list)
        kept = BrainListLayout.Sectioned(sections: sections, zoom: BrainListLayout.zoomClaims(sections, module: module))
        self.revision = revision
        return kept
    }
}

/// Pure list shaping shared by the module lists and highlights, kept out of the views
/// so it can be tested.
enum BrainListLayout {
    /// One titled run of items, from a server group (or the whole list when it has none).
    struct Section: Equatable {
        let title: String
        let items: [BrainItem]
        /// The group's size across the whole list; nil when the server doesn't say.
        var total: Int?

        /// What the header counts: the whole group, else the rows loaded.
        var count: Int { max(total ?? 0, items.count) }
    }

    /// How many tags the chip bar offers besides "All".
    static let chipLimit = 12

    /// `items` minus repeated ids, first occurrence kept (pages can overlap).
    static func uniqueItems(_ items: [BrainItem]) -> [BrainItem] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    /// Resolves a group's ids into items, in the group's order, skipping ids that are
    /// missing from `items` and ids already resolved.
    static func resolve(_ ids: [String], in items: [BrainItem]) -> [BrainItem] {
        let index = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return index[id]
        }
    }

    /// The list's groups as sections, dropping empty ones. A list without groups is
    /// one untitled section of all its items.
    static func sections(_ list: BrainList) -> [Section] {
        guard !list.groups.isEmpty else {
            return [Section(title: "", items: uniqueItems(list.items))]
        }
        return list.groups.compactMap { group in
            let items = resolve(group.ids, in: list.items)
            return items.isEmpty ? nil : Section(title: group.title, items: items, total: group.total)
        }
    }

    /// Highlights split into books (`kind == "book"`) and videos (the `YouTube` group,
    /// or every non-book item when the server sends no such group).
    static func splitHighlights(_ list: BrainList) -> (books: [BrainItem], videos: [BrainItem]) {
        let items = uniqueItems(list.items)
        let books = items.filter { $0.kind == "book" }
        let videos: [BrainItem]
        if let group = list.groups.first(where: { $0.title.caseInsensitiveCompare("YouTube") == .orderedSame }) {
            videos = resolve(group.ids, in: items).filter { $0.kind != "book" }
        } else {
            videos = items.filter { $0.kind != "book" }
        }
        return (books, videos)
    }

    /// The chip bar's tags: the `limit` most used (ties keep server order), without
    /// blanks or repeats, plus the selected tag if it fell outside them.
    static func topTags(_ tags: [BrainTagCount], selected: String? = nil, limit: Int = chipLimit) -> [String] {
        var seen = Set<String>()
        let ranked = tags.enumerated()
            .filter { !$0.element.tag.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .map(\.element.tag)
            .filter { seen.insert($0).inserted }
        var top = Array(ranked.prefix(limit))
        if let selected, !selected.isEmpty, !top.contains(selected) {
            top.append(selected)
        }
        return top
    }

    /// Wiki pages whose title or gist has a word starting with each typed word, ignoring
    /// case and accents, without repeats ("Recently updated" repeats pages): title matches
    /// first, then gist matches, each in list order.
    static func wikiMatches(_ items: [BrainItem], query: String) -> [BrainItem] {
        let typed = searchWords(query)
        guard !typed.isEmpty else { return [] }
        func matches(_ text: String) -> Bool {
            let words = searchWords(text)
            return typed.allSatisfy { word in words.contains { $0.hasPrefix(word) } }
        }
        let unique = uniqueItems(items)
        let byTitle = unique.filter { matches($0.title) }
        let titled = Set(byTitle.map(\.id))
        return byTitle + unique.filter { !titled.contains($0.id) && matches($0.title + " " + $0.preview) }
    }

    private static func searchWords(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    /// How long ago an ISO day was, as the People list says it ("today", "6d", "3 wk",
    /// "4 mo"); nil when the date is missing or not an ISO day.
    static func age(_ iso: String, today: Date = Date(), calendar: Calendar = .current) -> String? {
        BrainPersonLayout.DayMath(today: today, calendar: calendar).daysAgo(iso).map(BrainPeopleLayout.elapsed)
    }

    /// Which row of a sectioned list each page zooms out of: the first section that shows it.
    static func zoomClaims(_ sections: [Section], module: BrainModuleID) -> BrainZoomClaims {
        var claims = BrainZoomClaims()
        for section in sections {
            for item in section.items { claims.claim(.page(module, item.id), section: section.title) }
        }
        return claims
    }

    /// A sectioned list's sections and zoom claims, as `BrainListSectionsMemo` keeps them.
    struct Sectioned: Equatable {
        var sections: [Section] = []
        var zoom = BrainZoomClaims()
    }

    /// The same for the People sections above Everyone, which may share a person (due and seen lately).
    static func zoomClaims(_ sections: [BrainPeopleLayout.Section]) -> BrainZoomClaims {
        var claims = BrainZoomClaims()
        for section in sections {
            for row in section.rows { claims.claim(.page(.people, row.id), section: section.id) }
        }
        return claims
    }

    /// One grid row of cards, identified by its first item's id.
    struct Chunk: Equatable {
        let id: String
        let items: [BrainItem]
    }

    /// Splits `items` into rows of `size` cards, in order; the last row may be short.
    static func chunks(_ items: [BrainItem], size: Int) -> [Chunk] {
        let size = max(size, 1)
        return stride(from: 0, to: items.count, by: size).map { start in
            let row = Array(items[start..<min(start + size, items.count)])
            return Chunk(id: row[0].id, items: row)
        }
    }

    /// Cards per grid row, dropping to one at accessibility text sizes so cards never squeeze.
    static func columnCount(_ count: Int, dynamicType: DynamicTypeSize) -> Int {
        dynamicType.isAccessibilitySize ? 1 : max(count, 1)
    }
}

/// Name lookup for the People list: each typed word must start some word of the name,
/// ignoring case and accents. People whose first name matches come first; otherwise the
/// list keeps its order.
enum BrainPeopleSearch {
    static func matches(_ people: [BrainItem], query: String) -> [BrainItem] {
        let typed = words(query)
        guard !typed.isEmpty else { return people }
        var firstNameHits: [BrainItem] = []
        var otherHits: [BrainItem] = []
        for person in people {
            let name = words(person.title)
            guard typed.allSatisfy({ word in name.contains { $0.hasPrefix(word) } }) else { continue }
            if name.first?.hasPrefix(typed[0]) == true {
                firstNameHits.append(person)
            } else {
                otherHits.append(person)
            }
        }
        return firstNameHits + otherHits
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }
}

/// One module's browsable list (people, wiki, articles, journal), shaped per spec §2.
/// Every module screen is one `List` in the shared Brain style; grids are chunked
/// rows of cards. Pushed as `.brainRoute(.module(_:))`; owns no `NavigationStack`.
/// Every cell pushes `.brainRoute(.page(module, id))`.
struct BrainModuleListView: View {
    let module: BrainModuleID
    /// Pushes onto the shell's stack; grid cards push through this, not `NavigationLink`.
    private let push: (BrainRoute) -> Void
    @State private var viewModel: BrainListViewModel
    /// People only: the sections above Everyone.
    @State private var peopleHome: BrainPeopleHomeViewModel
    @State private var didLoad = false
    /// The chip bar, frozen from the unfiltered list so filtering never reshuffles it.
    @State private var chipTags: [String] = []
    /// People only: the name being looked up.
    @State private var peopleQuery = ""
    @State private var wikiQuery = ""
    /// People only: Everyone narrowed to one `relationship_type`.
    @State private var relationship: String?
    /// People only: the rows for the current list, search and relationship.
    @State private var peopleRows = BrainPeopleRowsMemo()
    /// Wiki and Letters: the list's sections and the row each page zooms out of, for the current list.
    @State private var listSections = BrainListSectionsMemo()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    init(
        module: BrainModuleID,
        tag: String? = nil,
        server: URL,
        modelContext: ModelContext,
        onAPIError: @escaping (Error) -> Void,
        push: @escaping (BrainRoute) -> Void
    ) {
        self.module = module
        self.push = push
        let client = APIClientBrainAdapter(apiClient: APIClient(baseURL: server))
        let cache = BrainCacheHandle(server: server, context: modelContext)
        _viewModel = State(initialValue: BrainListViewModel(
            module: module, tag: tag, client: client, cache: cache, onAPIError: onAPIError))
        _peopleHome = State(initialValue: BrainPeopleHomeViewModel(client: client, cache: cache))
    }

    private var hasChipBar: Bool { module == .wiki || module == .articles }

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if module == .people { peopleSearchField }
                if module == .wiki { wikiSearchField }
            }
            .hxNavigationTitle(module.defaultTitle)
            .background(Color.hxCanvas.ignoresSafeArea())
            // The saved copy before the first frame, so the zoom into the list lands on it.
            .onAppear { viewModel.showSavedCopy() }
            .task {
                // Load once; a pop back from a page keeps the pages already scrolled.
                // Re-run a first load that was cancelled before it answered, saved copy or not.
                guard !didLoad || !viewModel.hasFetched else { return }
                didLoad = true
                await reload()
            }
            .onChange(of: scenePhase) { _, phase in
                // Back from the background (often the next day): "6d" and "Birthdays soon" move on.
                if phase == .active, module == .people { Task { await peopleHome.load() } }
            }
            .onChange(of: viewModel.list) { _, list in
                // Frozen from the unfiltered list; a list opened on a tag builds it once, with that
                // tag in it, so "All" is there to clear it.
                guard hasChipBar, viewModel.selectedTag == nil || chipTags.isEmpty, let list, !list.tags.isEmpty
                else { return }
                chipTags = BrainListLayout.topTags(list.tags, selected: viewModel.selectedTag)
            }
    }

    @ViewBuilder
    private var content: some View {
        if module == .journal {
            BrainListStateView(viewModel: viewModel) { list in
                BrainJournalCalendarView(
                    index: viewModel.journal,
                    isLoadingOlder: list.nextCursor != nil && !viewModel.loadMoreFailed && !viewModel.isShowingCachedCopy,
                    loadOlderFailed: viewModel.loadMoreFailed,
                    isShowingCachedCopy: viewModel.isShowingCachedCopy,
                    // Keyed by the load too: a refresh drops the page in flight and lands on the same cursor, so
                    // paging starts again from there.
                    pageKey: "\(list.nextCursor ?? -1)-\(viewModel.loads)",
                    onRetry: { loadMore() },
                    loadOlder: { await viewModel.loadMore() }
                )
                .refreshable { await viewModel.load() }
            }
        } else if hasChipBar, !chipTags.isEmpty {
            // The chip bar stays put while a tag reloads; the state shows beneath it.
            List {
                Section {
                    BrainTagChipBar(tags: chipTags, selected: $viewModel.selectedTag)
                        .brainListClearRow(edgeToEdge: true)
                }
                BrainListStateView(viewModel: viewModel, inline: true) { list in
                    loadedSections(list)
                }
            }
            .brainListStyle()
            .hxLoadSwap(viewModel.state.phase)
            .refreshable { await viewModel.load() }
        } else {
            BrainListStateView(viewModel: viewModel) { list in
                List { loadedSections(list) }
                    .brainListStyle()
                    .refreshable { await reload() }
            }
        }
    }

    @ViewBuilder
    private func loadedSections(_ list: BrainList) -> some View {
        switch module {
        case .people: peopleSection(list)
        // The journal is a calendar (`BrainJournalCalendarView`), never these sections.
        case .journal: EmptyView()
        case .wiki: wikiSections(list)
        // Highlights routes to `BrainHighlightsView`; it shares the article grid only to
        // keep the switch exhaustive.
        case .articles, .highlights: articleSection(list)
        // Stories aren't in Browse (the Memories shelf lists them); a list of them reads like the letters.
        case .letters, .memories, .us: letterSections(list)
        }
        // A clear row, not a section footer: a plain list paints footers in the system background.
        Section {
            BrainListFooter(viewModel: viewModel)
                .brainListClearRow()
        }
    }

    /// The list, plus the People sections beside it.
    private func reload() async {
        guard module == .people else { return await viewModel.load() }
        async let home: Void = peopleHome.load()
        await viewModel.load()
        await home
    }

    private func link(_ id: String) -> ShellPushDestination {
        .brainRoute(.page(module, id))
    }

    private func sectioned(_ list: BrainList) -> (sections: [BrainListLayout.Section], zoom: BrainZoomClaims) {
        let kept = listSections.sectioned(list, module: module, revision: viewModel.revision)
        return (kept.sections, kept.zoom)
    }

    // MARK: People

    @ViewBuilder
    private func peopleSection(_ list: BrainList) -> some View {
        let query = peopleQuery.trimmingCharacters(in: .whitespaces)
        let items = peopleRows.rows(for: viewModel, query: query, relationship: relationship)
        let relationships = viewModel.peopleRelationships
        let lastID = items.last?.id
        // A person can sit in a section and again in Everyone; the first row that shows them is their zoom source.
        let zoom = query.isEmpty ? BrainListLayout.zoomClaims(peopleHome.sections) : BrainZoomClaims()
        // A search covers everyone, so the sections step aside while there's a query.
        if query.isEmpty {
            ForEach(peopleHome.sections) { section in
                Section {
                    ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                        NavigationLink(value: link(row.id)) {
                            BrainPeopleSectionRow(row: row)
                                .brainZoomSource(.page(.people, row.id),
                                                 owns: zoom.owns(.page(.people, row.id), section: section.id))
                        }
                        .hxListCardRow(HXListCardPosition(index, of: section.rows.count))
                    }
                } header: {
                    HXSectionHeader(title: section.title).hxListSectionHeader()
                }
            }
        }
        Section {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                NavigationLink(value: link(item.id)) {
                    BrainPeopleRow(item: item)
                        .brainZoomSource(.page(.people, item.id), owns: zoom.isFree(.page(.people, item.id)))
                }
                .hxListCardRow(HXListCardPosition(index, of: items.count))
                .onAppear { if item.id == lastID { loadMore() } }
            }
            if items.isEmpty, !query.isEmpty {
                Text("No one named \u{201C}\(query)\u{201D}")
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hxListCardRow(.only)
            } else if items.isEmpty, let relationship, list.nextCursor == nil {
                // Every page is in and no one has this relationship (any more): say so, with the way back.
                let label = BrainPeopleLayout.relationshipLabel(relationship, in: relationships)
                HStack {
                    Text(verbatim: "No one marked \(label)")
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextSecondary)
                    Spacer(minLength: HXSpace.sm)
                    Button { self.relationship = nil } label: {
                        Text(verbatim: "Show everyone").font(AppFont.subheadline(weight: .medium))
                    }
                    .frame(minHeight: HXSpace.rowCompact)
                }
                .hxListCardRow(.only)
            }
        } header: {
            if query.isEmpty {
                BrainPeopleEveryoneHeader(
                    count: items.count,
                    relationships: relationships,
                    selected: $relationship
                )
                .hxListSectionHeader()
            }
        }
        // A search or a relationship covers everyone, so pages past the first load while one is set.
        .task(id: query.isEmpty && relationship == nil ? nil : list.nextCursor) {
            if !query.isEmpty || relationship != nil, list.nextCursor != nil { await viewModel.loadMore() }
        }
    }


    /// Pinned above the People list. Return opens the top match.
    private var peopleSearchField: some View {
        listSearchField(prompt: "Search people", text: $peopleQuery) {
            let query = peopleQuery.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty, let top = peopleRows.rows(for: viewModel, query: query, relationship: relationship).first
            else { return }
            push(.page(.people, top.id))
        }
    }

    /// A search field pinned above a list, with a clear button; Return runs `onSubmit`.
    private func listSearchField(prompt: String, text: Binding<String>, onSubmit: @escaping () -> Void) -> some View {
        HXSearchField(prompt: prompt, text: text, submitLabel: .go, onSubmit: onSubmit)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.hxCanvas)
    }

    // MARK: Wiki

    @ViewBuilder
    private func wikiSections(_ list: BrainList) -> some View {
        let query = wikiQuery.trimmingCharacters(in: .whitespaces)
        if query.isEmpty {
            wikiGroups(list)
        } else {
            wikiMatches(list, query: query)
        }
    }

    /// The pages whose title or gist match, then a row that searches their text too.
    private func wikiMatches(_ list: BrainList, query: String) -> some View {
        let matches = BrainListLayout.wikiMatches(list.items, query: query)
        return Section {
            ForEach(Array(matches.enumerated()), id: \.element.id) { index, item in
                NavigationLink(value: link(item.id)) {
                    BrainWikiRow(item: item)
                        .brainZoomSource(.page(.wiki, item.id))
                }
                .hxListCardRow(HXListCardPosition(index, of: matches.count, hasMore: true))
            }
            NavigationLink(value: ShellPushDestination.brainRoute(.searchAll(.wiki, query: query))) {
                HXRow(leading: { BrainModuleIcon(systemName: "text.magnifyingglass") },
                         title: "Search inside pages for \u{201C}\(query)\u{201D}")
                    .brainZoomSource(.searchAll(.wiki, query: query))
            }
            .hxListCardRow(HXListCardPosition(isFirst: matches.isEmpty))
        } header: {
            HXSectionHeader(title: matches.isEmpty ? "No pages match" : "Pages", count: matches.isEmpty ? nil : matches.count)
                .hxListSectionHeader()
        }
    }

    private func wikiGroups(_ list: BrainList) -> some View {
        // "Recently updated" repeats pages; the first row that shows a page is its zoom source.
        let (sections, zoom) = sectioned(list)
        let lastID = sections.last?.items.last?.id
        return ForEach(sections, id: \.title) { section in
            Section {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: link(item.id)) {
                        BrainWikiRow(item: item)
                            .brainZoomSource(.page(module, item.id),
                                             owns: zoom.owns(.page(module, item.id), section: section.title))
                    }
                    .hxListCardRow(HXListCardPosition(index, of: section.items.count))
                    .onAppear { if item.id == lastID { loadMore() } }
                }
            } header: {
                if !section.title.isEmpty {
                    HXSectionHeader(title: section.title, count: section.count).hxListSectionHeader()
                }
            }
        }
    }

    /// Pinned above the Wiki list: narrows it to pages whose title or gist match. Return
    /// opens the top match.
    private var wikiSearchField: some View {
        // A selected tag narrows the search too, so the prompt names it.
        listSearchField(prompt: viewModel.selectedTag.map { "Search #\($0)" } ?? "Search the wiki", text: $wikiQuery) {
            let query = wikiQuery.trimmingCharacters(in: .whitespaces)
            guard let list = viewModel.list, !query.isEmpty else { return }
            if let top = BrainListLayout.wikiMatches(list.items, query: query).first {
                push(.page(.wiki, top.id))
            } else {
                // Nothing by title or gist: Return looks inside the pages instead.
                push(.searchAll(.wiki, query: query))
            }
        }
    }

    // MARK: Letters

    /// Letters to her by month, newest first: the day, and the prompt he answered.
    private func letterSections(_ list: BrainList) -> some View {
        let (sections, zoom) = sectioned(list)
        let lastID = sections.last?.items.last?.id
        return ForEach(sections, id: \.title) { section in
            Section {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: link(item.id)) {
                        HXRow(
                            leading: { BrainModuleIcon(systemName: module.symbolName, paper: module.paper) },
                            title: item.title,
                            subtitle: item.preview
                        )
                        .brainZoomSource(.page(module, item.id),
                                         owns: zoom.owns(.page(module, item.id), section: section.title))
                    }
                    .hxListCardRow(HXListCardPosition(index, of: section.items.count))
                    .onAppear { if item.id == lastID { loadMore() } }
                }
            } header: {
                if !section.title.isEmpty {
                    HXSectionHeader(title: section.title, count: section.items.count).hxListSectionHeader()
                }
            }
        }
    }

    // MARK: Articles

    private func articleSection(_ list: BrainList) -> some View {
        let items = BrainListLayout.uniqueItems(list.items)
        return Section {
            cardRows(items, columns: 2, lastID: items.last?.id)
        }
    }

    private func cardRows(_ items: [BrainItem], columns: Int, lastID: String?) -> some View {
        BrainCardRows(
            items: items,
            columns: BrainListLayout.columnCount(columns, dynamicType: dynamicTypeSize),
            destination: link,
            open: { push(.page(module, $0)) },
            onLastAppear: { if items.last?.id == lastID { loadMore() } }
        )
    }

    private func loadMore() {
        Task { await viewModel.loadMore() }
    }
}

// MARK: - Shared pieces

/// The load-state switch every module list shares: a placeholder shaped like the list, the
/// unavailable and failed states, an empty state, or the loaded list. `inline` lays the states out
/// for a slot inside a `List` (under the chip bar) instead of filling the screen; that `List`
/// carries the `.hxLoadSwap`, since a crossfade on its rows wouldn't reach the list's own diff.
struct BrainListStateView<Loaded: View>: View {
    let viewModel: BrainListViewModel
    var inline = false
    @ViewBuilder let loaded: (BrainList) -> Loaded

    var body: some View {
        if inline {
            states
        } else {
            states.hxLoadSwap(viewModel.state.phase)
        }
    }

    @ViewBuilder
    private var states: some View {
        if case .loaded(let list) = viewModel.state, !list.items.isEmpty {
            loaded(list)
        } else if inline {
            placeholder.brainListClearRow()
        } else {
            placeholder
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch viewModel.state {
        case .loading:
            BrainListPlaceholder(module: viewModel.module, inline: inline)
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: "No Brain on this server") } icon: { Image(systemName: "brain") }
            } description: {
                Text(verbatim: "This server doesn't serve the Second Brain. It needs the Brain API from your hermes-webui fork.")
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load this list", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded:
            ContentUnavailableView {
                Label { Text(verbatim: emptyTitle) } icon: { Image(systemName: viewModel.module.symbolName) }
            } description: {
                Text(verbatim: emptyDescription)
            }
        }
    }

    private var emptyTitle: String {
        viewModel.selectedTag == nil ? "Nothing here yet" : "Nothing with this tag"
    }

    private var emptyDescription: String {
        viewModel.selectedTag == nil
            ? "Items appear here once the server has notes to show."
            : "Pick another tag, or All to see everything."
    }
}

/// A cover grid as `List` rows: each row is an `HStack` of up to `columns` cards with
/// equal widths (a short last row keeps its cards at grid width). Each card is its own
/// borderless `Button` calling `open`: a `List` row fires every `NavigationLink` it
/// holds on one tap, so links here would push the whole row.
struct BrainCardRows: View {
    let items: [BrainItem]
    let columns: Int
    var style: BrainCard.Style = .standard
    /// The screen a card's item id opens, so the screen zooms out of the card.
    var destination: ((String) -> ShellPushDestination)?
    /// Opens one card's item id.
    let open: (String) -> Void
    /// Called when the last row appears, for pagination.
    let onLastAppear: () -> Void

    var body: some View {
        // De-duped like every other list, so a repeated id never repeats a chunk or card id.
        let chunks = BrainListLayout.chunks(BrainListLayout.uniqueItems(items), size: columns)
        let lastChunkID = chunks.last?.id
        ForEach(chunks, id: \.id) { chunk in
            HStack(alignment: .top, spacing: HXSpace.md) {
                ForEach(chunk.items, id: \.id) { item in
                    Button { open(item.id) } label: {
                        if let destination {
                            BrainCard(item: item, style: style)
                                .zoomSource(for: destination(item.id), cornerRadius: HXRadius.lg)
                        } else {
                            BrainCard(item: item, style: style)
                        }
                    }
                    .buttonStyle(.borderless)
                    .tint(.primary)
                    .frame(maxWidth: .infinity)
                }
                ForEach(chunk.items.count..<columns, id: \.self) { _ in
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: 0)
                        .accessibilityHidden(true)
                }
            }
            // Half the card spacing above and below, so rows sit one card gap apart.
            .listRowInsets(EdgeInsets(top: HXSpace.md / 2, leading: HXSpace.lg,
                                      bottom: HXSpace.md / 2, trailing: HXSpace.lg))
            .brainListClearRow()
            .onAppear { if chunk.id == lastChunkID { onLastAppear() } }
        }
    }
}

/// Below a list: a spinner while the next page loads, and the offline note when the
/// list is a saved copy.
struct BrainListFooter: View {
    let viewModel: BrainListViewModel
    /// Off when another row already shows the page spinner.
    var showsPageSpinner = true

    var body: some View {
        VStack(spacing: HXSpace.sm) {
            if showsPageSpinner, viewModel.isLoadingMore {
                ProgressView()
            }
            if viewModel.isShowingCachedCopy {
                Text(verbatim: "Offline, showing saved copy")
                    .hxText(.meta)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, HXSpace.sm)
    }
}

/// "All" plus the top tags, as a horizontal row of chips. The selected chip takes
/// the accent; tapping sets the list's tag filter.
struct BrainTagChipBar: View {
    let tags: [String]
    @Binding var selected: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: HXSpace.sm) {
                    chip(title: "All", tag: nil)
                    ForEach(tags, id: \.self) { tag in
                        chip(title: tag, tag: tag)
                            .id(tag)
                    }
                }
                .padding(.horizontal, HXSpace.lg)
            }
            // A list opened on a tag (a page's #tag) may have it past the edge: bring it in view.
            .onAppear {
                if let selected { proxy.scrollTo(selected, anchor: .center) }
            }
        }
    }

    private func chip(title: String, tag: String?) -> some View {
        Button {
            selected = tag
        } label: {
            HXFilterChip(tag: title, selected: selected == tag)
                .frame(minHeight: HXSpace.rowCompact)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
    }
}

/// A person: monogram, the relationship as the subtitle, and the badge (an upcoming
/// birthday) as an accent capsule.
struct BrainPeopleRow: View {
    let item: BrainItem
    @ScaledMetric(relativeTo: .body) private var side = BrainStyle.thumbnailSize

    var body: some View {
        HXRow(
            leading: { BrainMonogram(name: item.title, size: side) },
            title: item.title,
            subtitle: item.subtitle,
            badge: item.badge,
            badgePaper: BrainModuleID.people.paper
        )
    }
}

/// A wiki page in its list: the title, what it's about (the server's gist), and how long
/// since it was updated. No thumbnail: every row is the same kind of thing.
struct BrainWikiRow: View {
    let item: BrainItem
    /// Built once per row, never in `body`.
    private let age: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(item: BrainItem, today: Date = Date()) {
        self.item = item
        self.age = BrainListLayout.age(item.date, today: today)
    }

    var body: some View {
        // At accessibility sizes the title wraps in full; two lines would cut most of it.
        HXRow(title: item.title, subtitle: item.preview, trailing: age,
                 titleLineLimit: dynamicTypeSize.isAccessibilitySize ? nil : 2)
    }
}

/// A row led by a square cover thumbnail, its spec built once per row.
struct BrainCoverRow: View {
    let item: BrainItem
    private let cover: BrainCoverSpec
    private let baseSide: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    init(item: BrainItem, side: CGFloat = BrainStyle.thumbnailSize) {
        self.item = item
        self.baseSide = side
        self.cover = BrainCoverSpec.make(id: item.id, tag: item.tags.first)
    }

    var body: some View {
        HXRow(
            leading: {
                BrainCoverView(spec: cover)
                    .frame(width: baseSide * scale, height: baseSide * scale)
                    .clipShape(RoundedRectangle(cornerRadius: HXRadius.xs, style: .continuous))
                    .drawingGroup()
            },
            title: item.title,
            subtitle: item.subtitle
        )
    }
}

