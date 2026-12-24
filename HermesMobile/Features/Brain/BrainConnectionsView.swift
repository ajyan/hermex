import SwiftUI

/// The reader's connection decisions, kept out of the views so they can be tested.
enum BrainConnectionsLayout {
    /// The linked-page cards: the page's links without repeats or itself, in server order,
    /// and without what the page already shows elsewhere: its hub (the trail names it) and,
    /// on a hub, its own pages (In this hub lists them).
    static func linkCards(_ page: BrainPage) -> [BrainRef] {
        var seen: Set<String> = [page.item.id]
        if let hub = page.hub { seen.insert(hub.ref.id) }
        seen.formUnion(page.hubPages.map(\.id))
        return page.links.filter { seen.insert($0.id).inserted }
    }

    /// The hub's pages shown before "Show all N" on the hub itself.
    static let hubPreviewCount = 3

    /// A hub's own pages as its page lists them: without the hub it sits in itself, which
    /// the trail and the pager already name.
    static func hubPages(_ page: BrainPage) -> [BrainRef] {
        page.hubPages.filter { $0.id != page.hub?.ref.id && $0.id != page.item.id }
    }

    /// The pager shows only when the page sits in its hub's list and has a neighbour there.
    static func showsPager(_ hub: BrainHubContext?) -> Bool {
        guard let hub, hub.index != nil else { return false }
        return hub.prev != nil || hub.next != nil
    }

    /// The pager's second line: "4 of 14", or what went wrong with the last step.
    static func placeLine(_ hub: BrainHubContext, failed: Bool) -> String? {
        failed ? "Couldn't open it · tap to retry" : position(hub)
    }

    /// "4 of 14", the page's place among its hub's pages.
    static func position(_ hub: BrainHubContext) -> String? {
        guard let index = hub.index, hub.count > 0 else { return nil }
        return "\(index + 1) of \(hub.count)"
    }

    /// Where the mention sits in the snippet: the first case-insensitive match, or nil.
    static func mentionRange(in snippet: String, mention: String) -> Range<String.Index>? {
        let needle = mention.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return snippet.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// A mention longer than this (usually a page's full title) is marked in the glow only,
    /// without the wash, so it doesn't swamp the words around it.
    static let longMention = 30

    /// The snippet with the mention marked in the page's paper.
    static func highlighted(_ snippet: String, mention: String, paper: HermexPaper) -> AttributedString {
        var text = AttributedString(snippet)
        guard let range = mentionRange(in: snippet, mention: mention),
              let lower = AttributedString.Index(range.lowerBound, within: text),
              let upper = AttributedString.Index(range.upperBound, within: text)
        else { return text }
        text[lower..<upper].foregroundColor = paper.glow
        if mention.count <= longMention {
            text[lower..<upper].backgroundColor = paper.wash
        }
        text[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
        return text
    }

    /// "Showing 8 of 13" under a capped list; nil when every item is shown.
    static func cappedFooter(shown: Int, total: Int) -> String? {
        total > shown ? "Showing \(shown) of \(total)" : nil
    }
}

/// Where the page sits: "Brain", then its hub when it has one. Both are Nous blue, since they
/// navigate: "Brain" goes to the Brain home from any page, including one opened from chat.
struct BrainTrail: View {
    let hub: BrainRef?
    /// Whether the hub's name is where the hub opens from (`BrainZoomClaims`).
    var zoomsHub = false
    @Environment(\.openBrainRoute) private var openBrainRoute
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // First-baseline, so "Brain ›" lines up with a hub name that wraps.
        HStack(alignment: .firstTextBaseline, spacing: HXSpace.xs) {
            Button { openBrainRoute.openHome() } label: {
                Text(verbatim: "Brain")
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.hxPress(.row))
            // A taller hit area than the line draws, so the trail stays compact.
            .contentShape(.interaction, Rectangle().inset(by: -11))
            .disabled(openBrainRoute.homeHandler == nil)
            .accessibilityLabel(Text(verbatim: "Brain home"))
            if let hub {
                Image(systemName: "chevron.forward")
                    .font(AppFont.caption().weight(.semibold))
                    .foregroundStyle(Color.hxTextSecondary)
                    .accessibilityHidden(true)
                NavigationLink(value: ShellPushDestination.brainRoute(.page(hub.module, hub.id))) {
                    Text(verbatim: hub.title.isEmpty ? hub.id : hub.title)
                        .foregroundStyle(Color.accentColor)
                        // At accessibility sizes the hub's name wraps rather than cuts off.
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                        .truncationMode(.tail)
                        // A text link, so no corner radius: the zoom would clip the words.
                        .brainZoomSource(.page(hub.module, hub.id), owns: zoomsHub, cornerRadius: nil)
                }
                .buttonStyle(.hxPress(.row))
                .contentShape(.interaction, Rectangle().inset(by: -11))
                .accessibilityLabel(Text(verbatim: "Hub: \(hub.title.isEmpty ? hub.id : hub.title)"))
            }
        }
        .font(AppFont.subheadline())
        .frame(minHeight: HXSpace.rowCompact / 2, alignment: .leading)
    }
}

/// The pages this page links to, as a sideways row of small glow cards in each kind's paper.
/// The first time the row shows, the page's light reaches them (DESIGN.md § Light): one spark
/// crosses the row from its heading and the cards arrive in order behind it, then it is still.
struct BrainLinkCardsRow: View {
    let refs: [BrainRef]
    /// The paper of the page these links leave, for its spark; the first link's when not given.
    var paper: HermexPaper?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The page's light has reached the row. Set once, so coming back to the page replays nothing.
    @State private var isLit = false

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            HXSectionHeader(title: "Links to", count: refs.count)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: HXSpace.sm) {
                    ForEach(Array(refs.enumerated()), id: \.element.id) { position, ref in
                        NavigationLink(value: ShellPushDestination.brainRoute(.page(ref.module, ref.id))) {
                            BrainLinkCard(ref: ref)
                                .zoomSource(for: .brainRoute(.page(ref.module, ref.id)), cornerRadius: HXRadius.md)
                        }
                        .buttonStyle(.chatTactile(.card))
                        .opacity(isLit ? 1 : 0)
                        // Only the cards on screen take turns; the ones a scroll brings in are simply there.
                        .animation(HXMotion.reveal(reduceMotion: reduceMotion, delay: Double(min(position, 3)) * HXMotion.rowStagger),
                                   value: isLit)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
            .overlay {
                GeometryReader { proxy in
                    HXSparkFlight(progress: isLit ? 1 : 0, from: CGPoint(x: HXSpace.sm, y: 0),
                                  to: CGPoint(x: proxy.size.width - HXSpace.sm, y: 0),
                                  color: (paper ?? refs.first?.module.paper)?.glow ?? .hxTextSecondary)
                        .animation(HXMotion.spark(reduceMotion: reduceMotion), value: isLit)
                }
                .allowsHitTesting(false)
            }
        }
        // When the row is on screen, not when the page loads with it below the fold.
        .onScrollVisibilityChange(threshold: 0.5) { isVisible in
            if isVisible { isLit = true }
        }
    }
}

/// One linked page: its kind, title and opening line on a wash of its paper.
struct BrainLinkCard: View {
    let ref: BrainRef
    @ScaledMetric(relativeTo: .subheadline) private var width: CGFloat = 156
    /// One height for every card in the row: a two-line title and a two-line snippet.
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 118

    var body: some View {
        let paper = ref.module.paper
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            Text(verbatim: ref.module.kindName)
                .font(AppFont.caption2(weight: .semibold))
                .foregroundStyle(paper.glow)
            Text(verbatim: ref.title.isEmpty ? ref.id : ref.title)
                .font(AppFont.display(style: .subheadline, weight: .semibold))
                .foregroundStyle(paper.glow)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if !ref.snippet.isEmpty {
                Text(verbatim: ref.snippet)
                    .font(AppFont.caption())
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(width: width, height: height, alignment: .topLeading)
        .glowSurface(paper, cornerRadius: HXRadius.md)
        .contentShape(RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [ref.title, ref.module.kindName, ref.snippet]
            .filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityAddTraits(.isLink)
    }
}

/// Linked or unlinked mentions: each source, then the words around the mention with the
/// mention marked in the page's paper. Rows open the source.
struct BrainMentionSection: View {
    let title: String
    let count: Int
    let refs: [BrainRef]
    /// The page being read, whose paper marks the mention.
    let paper: HermexPaper
    var footer: String?
    var showAllTitle: String?
    var onShowAll: () -> Void = {}
    /// The page's zoom claims and this section's name in them; a row zooms only where it holds the claim.
    var zoom = BrainZoomClaims()
    var zoomSection = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            HXSectionHeader(title: title, count: count)
            VStack(spacing: 0) {
                // Rows never reorder ("Show all" only appends), so position is a stable id.
                ForEach(Array(refs.enumerated()), id: \.offset) { index, ref in
                    Group {
                        if index > 0 { separator }
                        NavigationLink(value: ShellPushDestination.brainRoute(.page(ref.module, ref.id))) {
                            BrainMentionRow(ref: ref, paper: paper)
                                .brainZoomSource(.page(ref.module, ref.id),
                                                 owns: zoom.owns(.page(ref.module, ref.id), section: zoomSection, row: index))
                        }
                        .buttonStyle(.hxPress(.card))
                    }
                    // "Show all" opens the rest in place (the caller's `disclosure` transaction).
                    .transition(HXMotion.disclosureTransition(reduceMotion: reduceMotion))
                }
                if let showAllTitle {
                    separator
                    Button(action: onShowAll) {
                        Text(verbatim: showAllTitle)
                            .font(AppFont.subheadline())
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.hxPress(.row))
                }
            }
            .padding(.horizontal, HXSpace.cardInset)
            .hxClippedCard()
            if let footer {
                Text(verbatim: footer)
                    .hxText(.meta)
            }
        }
    }

    private var separator: some View {
        Rectangle().fill(Color.hxSeparator).frame(height: 0.5).accessibilityHidden(true)
    }
}

/// The topics a page belongs to, drawn as its mentions are: each topic, then his line from this page (on a
/// person's, his newest line naming them; for something he saved, what the topic is about). A row opens the topic: his other lines on it, and what else belongs there.
struct BrainTopicsSection: View {
    let page: BrainPage
    /// The page's zoom claims, which name this section's rows.
    let zoom: BrainZoomClaims

    /// The claims of a page whose only rows are its topics (a book).
    static func claims(_ topics: [BrainRef]) -> BrainZoomClaims {
        var claims = BrainZoomClaims()
        for (row, ref) in topics.enumerated() {
            claims.claim(.page(ref.module, ref.id), section: BrainReaderPageLayout.ZoomSection.topics, row: row)
        }
        return claims
    }

    var body: some View {
        if !page.topics.isEmpty {
            BrainMentionSection(title: "Topics", count: page.topics.count, refs: page.topics,
                                paper: page.item.module.paper, zoom: zoom,
                                zoomSection: BrainReaderPageLayout.ZoomSection.topics)
        }
    }
}

/// One mention: a kind dot and the source's title, then the snippet with the mention marked.
struct BrainMentionRow: View {
    let ref: BrainRef
    let paper: HermexPaper
    @ScaledMetric(relativeTo: .subheadline) private var dot: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            HStack(spacing: HXSpace.sm) {
                Circle()
                    .fill(ref.module.paper.glow)
                    .frame(width: dot, height: dot)
                    .accessibilityHidden(true)
                Text(verbatim: ref.title.isEmpty ? ref.id : ref.title)
                    .font(AppFont.subheadline().weight(.semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(AppFont.caption().weight(.semibold))
                    .foregroundStyle(Color.hxTextSecondary)
                    .accessibilityHidden(true)
            }
            if !ref.snippet.isEmpty {
                Text(BrainConnectionsLayout.highlighted(ref.snippet, mention: ref.mention, paper: paper))
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextSecondary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, HXSpace.md)
        .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A glass bar over the page's foot: previous and next in the hub, and where you are.
/// Tapping where you are lists the hub's pages.
struct BrainHubPager: View {
    let hub: BrainHubContext
    let onStep: (Int) -> Void
    var onShowPages: (() -> Void)?
    /// The step being loaded (-1 or +1); its arrow shows a spinner meanwhile.
    var pendingStep: Int?
    /// The last step couldn't load; the place line says so, and tapping it tries again.
    var stepFailed = false
    var onRetry: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            stepButton(-1, ref: hub.prev, symbol: "chevron.backward", label: "Previous")
            Button {
                if stepFailed, let onRetry { onRetry() } else { onShowPages?() }
            } label: {
                VStack(spacing: 1) {
                    Text(verbatim: hub.ref.title)
                        .font(AppFont.caption(weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .multilineTextAlignment(.center)
                    if let place = BrainConnectionsLayout.placeLine(hub, failed: stepFailed) {
                        Text(verbatim: place)
                            .font(AppFont.caption2())
                            .foregroundStyle(stepFailed ? Color.hxWarning : Color.hxTextSecondary)
                            .monospacedDigit()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .disabled(!stepFailed && (onShowPages == nil || hub.pages.isEmpty))
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: stepFailed ? "Tries the page again" : "Lists the pages in this hub"))
            stepButton(1, ref: hub.next, symbol: "chevron.forward", label: "Next")
        }
        .padding(.horizontal, HXSpace.xs)
        // Opaque under the glass, so body text scrolling beneath never shows through the labels.
        .background(Color.hxSurface, in: Capsule())
        .adaptiveGlass(isInteractive: true, tint: Color.hxSurface, in: Capsule())
        .hxShadow(.float)
    }

    private func stepButton(_ step: Int, ref: BrainRef?, symbol: String, label: String) -> some View {
        Button { onStep(step) } label: {
            Group {
                if pendingStep == step {
                    ProgressView()
                } else {
                    Image(systemName: symbol)
                        .font(AppFont.body(weight: .semibold))
                }
            }
            .frame(minWidth: HXSpace.rowCompact, minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .foregroundStyle(ref == nil ? Color.hxTextSecondary.opacity(0.4) : Color.accentColor)
        .disabled(ref == nil)
        .accessibilityLabel(Text(verbatim: ref.map { "\(label): \($0.title)" } ?? label))
    }
}

/// A hub's pages, in pager order, the current one checked. Picking another closes the sheet
/// and the reader moves to it, as a pager step would.
struct BrainHubPagesSheet: View {
    let hub: BrainHubContext
    let currentID: String
    let onPick: (BrainRef) -> Void
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var numberWidth = BrainStyle.searchThumbnailSize

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(hub.pages.enumerated()), id: \.element.id) { index, ref in
                    let isCurrent = ref.id == currentID
                    Button {
                        dismiss()
                        if !isCurrent { onPick(ref) }
                    } label: {
                        HStack(spacing: HXSpace.md) {
                            Text(verbatim: "\(index + 1)")
                                .hxText(.meta)
                                .monospacedDigit()
                                .frame(width: numberWidth, alignment: .trailing)
                            HXRow(title: ref.title.isEmpty ? ref.id : ref.title, subtitle: ref.snippet)
                            if isCurrent {
                                Image(systemName: "checkmark")
                                    .font(AppFont.subheadline().weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .buttonStyle(.hxPress(.row))
                    .listRowBackground(Color.hxSurface)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle(hub.ref.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Done") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

#if DEBUG
#Preview("Connections") {
    let refs = [
        BrainRef(module: .wiki, id: "wiki/openai.md", title: "OpenAI", snippet: "The lab behind GPT and Codex."),
        BrainRef(module: .people, id: "crm/contacts/sam.md", title: "Sam Rivera"),
        BrainRef(module: .journal, id: "journal/2026-09-01.md", title: "Monday 1 September")
    ]
    let mentions = [
        BrainRef(module: .wiki, id: "wiki/openai.md", title: "OpenAI",
                 snippet: "Anthropic is the safety-first counterpart; the two define the frontier.", mention: "Anthropic")
    ]
    let hub = BrainHubContext(ref: BrainRef(module: .wiki, id: "wiki/career.md", title: "Software Engineer Career"),
                              index: 3, count: 14, prev: refs[0], next: refs[0])
    return NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: HXSpace.xl) {
                BrainTrail(hub: hub.ref)
                BrainLinkCardsRow(refs: refs)
                BrainMentionSection(title: "Linked mentions", count: 1, refs: mentions, paper: .wiki)
            }
            .padding(HXSpace.lg)
        }
        .safeAreaInset(edge: .bottom) { BrainHubPager(hub: hub) { _ in }.padding(.horizontal, HXSpace.lg) }
        .background(Color.hxCanvas)
    }
}
#endif
