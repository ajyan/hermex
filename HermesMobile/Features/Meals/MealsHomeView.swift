import SwiftUI

/// The Meals screen: tonight's meal on top, with Eating it and tomorrow's prep, then the week
/// Monday to Sunday. A day's menu adds or removes dishes, sets servings, moves the meal to another
/// day, or clears it. A dish opens its recipe at the night's servings, and the book button opens
/// the recipe book. Pushed from the drawer as `.meals` and opened by the Tonight widget.
struct MealsHomeView: View {
    @State private var viewModel: MealsHomeViewModel
    /// The day the dish picker adds to.
    @State private var pickingFor: PickerTarget?
    @State private var planning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let server: URL
    private let onAPIError: (Error) -> Void
    private let onOpen: (ShellPushDestination) -> Void
    private let ask: (String) -> Void

    init(server: URL, onAPIError: @escaping (Error) -> Void, onOpen: @escaping (ShellPushDestination) -> Void,
         ask: @escaping (String) -> Void) {
        self.server = server
        self.onAPIError = onAPIError
        self.onOpen = onOpen
        self.ask = ask
        let client = APIClientMealsScreenAdapter(apiClient: APIClient(baseURL: server))
        _viewModel = State(initialValue: MealsHomeViewModel(client: client, onAPIError: onAPIError, onHome: { home in
            MealsWidgetSync.update(server: server, home: home)
        }, cache: ModuleHomeCache.shared.slot(for: server)))
    }

    private var paper: HermexPaper { .meal }

    var body: some View {
        content
            .hxLoadSwap(phase)
            .hxSensoryFeedback(.success, trigger: viewModel.landedLogs)
            .hxNavigationTitle("Meals", subtitle: MealsCopy.short(viewModel.today))
            .background(Color.hxCanvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { onOpen(.mealsBook) } label: {
                        Image(systemName: "book.closed").accessibilityLabel(Text(verbatim: "Recipes"))
                    }
                }
            }
            // Every appear refreshes, so a night logged from the widget shows on the way back.
            .task { await viewModel.load() }
            .sheet(item: $viewModel.logDraft) { draft in
                MealsLogSheet(draft: draft, viewModel: viewModel)
            }
            .sheet(isPresented: $planning, onDismiss: { Task { await viewModel.load() } }) {
                MealsPlanSheet(server: server, onAPIError: onAPIError, ask: ask)
            }
            .sheet(item: $pickingFor) { target in
                MealsDishPicker(viewModel: viewModel, dayLabel: MealsCopy.weekdayName(target.day)) { dish in
                    pickingFor = nil
                    Task { await viewModel.add(dish, to: target.day) }
                }
            }
    }

    /// Which branch shows, for `.hxLoadSwap`; never the week itself, so a refresh doesn't fade.
    private var phase: Int {
        switch viewModel.state {
        case .loading: 0
        case .loaded: 1
        case .unavailable: 2
        case .failed: 3
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            HXModuleHomePlaceholder(name: "Meals", paper: paper)
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: "No Meals on this server") } icon: { Image(systemName: "fork.knife") }
            } description: {
                Text(verbatim: "This server doesn't serve Meals. It needs the Meals API from your hermes-webui fork.")
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load Meals", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let home):
            ScrollView {
                VStack(alignment: .leading, spacing: HXSpace.lg) {
                    if viewModel.refreshFailed {
                        HXFailedView(title: "Couldn't refresh Meals", style: .inline) {
                            Task { await viewModel.load() }
                        }
                    }
                    if let error = viewModel.saveError {
                        Text(verbatim: error)
                            .font(AppFont.footnote())
                            .foregroundStyle(Color.hxDanger)
                    }
                    // The module home order (DESIGN.md § Module home): tonight, then the week
                    // and its planner, then what's coming up and what he ate a year ago.
                    tonightCard(home)
                    week(home)
                    // With nothing planned, planning the week is the screen's one action and leads on
                    // the Tonight card; otherwise it follows the week, quietly.
                    if !weekIsEmpty(home) { planButton.buttonStyle(.hxSecondary(.large)) }
                    if !home.occasions.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HXSectionHeader(title: "Coming up")
                            ForEach(home.occasions) { occasion in occasionCard(occasion, home: home) }
                        }
                    }
                    if !home.yearAgo.isEmpty { yearAgo(home.yearAgo) }
                }
                .padding(HXSpace.lg)
                .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
            }
            .refreshable { await viewModel.load() }
            // Holds taps during a save without dimming the whole home (pressable rows dim when disabled).
            .allowsHitTesting(!viewModel.isSaving)
        }
    }

    // MARK: Tonight

    private func tonightCard(_ home: MealsHome) -> some View {
        HXCard(.glow(paper), title: home.tonight?.main?.name ?? "Nothing planned tonight",
               titleStyle: home.tonight == nil ? .title3 : .title2, spacing: 10) {
            HStack {
                Text(verbatim: "Tonight · \(MealsCopy.weekdayName(home.day))")
                    .font(AppFont.caption(weight: .semibold))
                    .foregroundStyle(paper.glow)
                Spacer(minLength: 8)
                if let serves = home.tonight.flatMap({ MealsCopy.serves($0.servings) }) {
                    HXChip(paper: paper, label: serves)
                }
            }
        } content: {
            if let tonight = home.tonight {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(tonight.sides) { side in
                        Button { open(side, night: tonight) } label: {
                            Text(verbatim: side.name)
                                .font(AppFont.subheadline())
                                .foregroundStyle(Color.hxTextPrimary)
                                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.chatTactile(.card))
                        .accessibilityHint(Text(verbatim: "Opens the recipe"))
                    }
                }
                if let main = tonight.main {
                    Button { open(main, night: tonight) } label: {
                        Label { Text(verbatim: "Recipe") } icon: { Image(systemName: "book.closed") }
                            .font(AppFont.footnote(weight: .semibold))
                            .frame(minHeight: 32)
                    }
                    .tint(paper.glow)
                    .accessibilityLabel(Text(verbatim: "\(main.name) recipe"))
                }
                if !home.tomorrowPrep.isEmpty { tomorrowPrep(home.tomorrowPrep) }
            } else if !home.tomorrowPrep.isEmpty {
                tomorrowPrep(home.tomorrowPrep)
            }
        } footer: {
            tonightButtons(home)
                .padding(.top, 4)
        }
        // Eating it swaps the buttons for Logged as the server answers.
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: home.tonightLogged)
    }

    private func tomorrowPrep(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "For tomorrow")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(paper.glow)
            ForEach(lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(AppFont.footnote())
                    .foregroundStyle(paper.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glowSurface(paper, cornerRadius: HXRadius.md)
    }

    @ViewBuilder
    private func tonightButtons(_ home: MealsHome) -> some View {
        if home.tonight == nil {
            if weekIsEmpty(home) {
                planButton.buttonStyle(.hxPrimary(.large))
            }
            Button { pickingFor = PickerTarget(day: home.day) } label: {
                Label { Text(verbatim: "Add dinner") } icon: { Image(systemName: "plus") }
                    .font(AppFont.subheadline(weight: .semibold))
                    .frame(maxWidth: weekIsEmpty(home) ? .infinity : nil, minHeight: 44)
            }
            .tint(paper.glow)
        } else if home.tonightLogged {
            // Side by side when they fit; stacked at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { loggedRow(home) }
                VStack(alignment: .leading, spacing: 0) { loggedRow(home) }
            }
        } else {
            let others = home.days.filter { $0.day != home.day && $0.logged == nil }
            HStack(spacing: 10) {
                Button { Task { await eatTonight() } } label: {
                    Group {
                        if viewModel.isSaving { ProgressView().tint(paper.onGlow) } else { Text(verbatim: "Eating it") }
                    }
                    .bodyTapHeight()
                }
                .buttonStyle(ChatDecisionButtonStyle(emphasis: .primary))
                .environment(\.hxPaper, paper)
                .disabled(viewModel.isSaving)
                .accessibilityHint(Text(verbatim: "Logs tonight's dinner"))
                if !others.isEmpty {
                    Menu {
                        ForEach(others) { day in
                            Button(MealsCopy.swapLabel(day)) {
                                Task { await viewModel.move(from: home.day, to: day.day) }
                            }
                        }
                    } label: {
                        Text(verbatim: "Swap night")
                            .bodyTapHeight()
                    }
                    .menuStyle(.button)
                    .buttonStyle(ChatDecisionButtonStyle(emphasis: .secondary))
                    .environment(\.hxPaper, paper)
                    .accessibilityHint(Text(verbatim: "Trades tonight's meal with another night"))
                }
            }
        }
    }

    /// Eating it: the night's mark lands (its dot pops, Logged takes the buttons' place), and
    /// only then does the rating sheet rise. Under Reduce Motion nothing moves, so it rises at once.
    private func eatTonight() async {
        await viewModel.eatTonight { show, landed in
            withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { show() } completion: { landed() }
        }
    }

    /// Tonight once logged: Logged, then Not eaten (takes it back) and Rate and notes.
    @ViewBuilder
    private func loggedRow(_ home: MealsHome) -> some View {
        Label { Text(verbatim: "Logged") } icon: { Image(systemName: "checkmark.circle.fill") }
            .font(AppFont.subheadline(weight: .semibold))
            .foregroundStyle(paper.glow)
            .frame(maxWidth: .infinity, alignment: .leading)
        Button { Task { await viewModel.unlog(home.day) } } label: {
            Text(verbatim: "Not eaten")
                .font(AppFont.subheadline(weight: .semibold))
                .frame(minHeight: 44)
        }
        .tint(paper.glow)
        .accessibilityHint(Text(verbatim: "Takes back tonight's log"))
        Button { viewModel.rateTonight() } label: {
            Text(verbatim: "Rate and notes")
                .font(AppFont.subheadline(weight: .semibold))
                .frame(minHeight: 44)
        }
        .tint(paper.glow)
    }

    // MARK: Occasions and a year ago

    /// An occasion coming up that a dish is tagged for. On a night this week it offers to put the
    /// dish there; further out, the planner will suggest it.
    private func occasionCard(_ occasion: MealsOccasion, home: MealsHome) -> some View {
        let night = home.days.first { $0.day == occasion.date }
        let missing = occasion.dishes.first { dish in !(night?.night?.dishes.contains { $0.slug == dish.slug } ?? false) }
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: MealsCopy.occasionLine(occasion, today: home.day))
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(paper.glow)
            Text(verbatim: occasion.dishes.map(\.name).joined(separator: " · "))
                .font(AppFont.subheadline(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            if let night {
                if let missing {
                    Button {
                        Task { await viewModel.add(MealsDish(slug: missing.slug, name: missing.name), to: night.day) }
                    } label: {
                        Text(verbatim: "Put \(missing.name) on \(MealsCopy.weekdayName(night.day))")
                            .font(AppFont.subheadline(weight: .semibold))
                            .frame(minHeight: 44)
                    }
                } else {
                    Label { Text(verbatim: "On the plan") } icon: { Image(systemName: "checkmark") }
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(paper.glow)
                }
            } else {
                Text(verbatim: "The planner will suggest it that night.")
                    .font(AppFont.footnote())
                    .foregroundStyle(paper.secondaryInk)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glowSurface(paper, cornerRadius: HXRadius.lg)
    }

    /// What he ate this week a year ago; each opens its recipe.
    private func yearAgo(_ picks: [MealsSeasonPick]) -> some View {
        let past = HermexPaper.meal
        return VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "A year ago this week")
            FlowRow(spacing: 8) {
                ForEach(picks) { pick in
                    Button { onOpen(.mealsDish(MealsDishRoute(slug: pick.slug))) } label: {
                        HXChip(paper: past, label: pick.name)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.chatTactile(.capsule))
                }
            }
        }
    }

    // MARK: The week

    private func weekIsEmpty(_ home: MealsHome) -> Bool {
        home.days.allSatisfy { $0.night == nil && $0.logged == nil }
    }

    /// Opens the weekend planner: next week from Friday on, else the rest of this week.
    private var planButton: some View {
        Button { planning = true } label: {
            Label { Text(verbatim: MealsCopy.planTitle(Date())) } icon: { Image(systemName: "calendar.badge.plus") }
        }
        .accessibilityHint(Text(verbatim: "Review this week, what's left, fill the nights and send groceries"))
    }

    private func week(_ home: MealsHome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "This week")
            VStack(spacing: 0) {
                ForEach(Array(home.days.enumerated()), id: \.element.id) { index, day in
                    if index > 0 { Divider().padding(.leading, 58) }
                    dayRow(day, home: home)
                        .contextMenu { dayMenu(day, home: home) }
                }
            }
            .hxCard()
            // A dish added, moved or removed changes its nights in place as the server answers.
            .animation(HXMotion.swap(reduceMotion: reduceMotion), value: home.days)
        }
    }

    /// A day of the week. One with a main dish is a button that opens its recipe; an open night
    /// isn't one, since its plus is the row's only control.
    @ViewBuilder
    private func dayRow(_ day: MealsDay, home: MealsHome) -> some View {
        let row = MealsDayRow(day: day, today: home.day, paper: paper) {
            pickingFor = PickerTarget(day: day.day)
        }
        if let night = day.night, let main = night.main {
            Button { open(main, night: night) } label: { row }
                .buttonStyle(.hxPress(.row))
                .accessibilityHint(Text(verbatim: "Opens the recipe"))
        } else {
            row
        }
    }

    private func open(_ dish: MealsDish, night: MealsNight) {
        onOpen(.mealsDish(MealsDishRoute(slug: dish.slug, servings: night.servings, day: night.day)))
    }

    @ViewBuilder
    private func dayMenu(_ day: MealsDay, home: MealsHome) -> some View {
        Button { pickingFor = PickerTarget(day: day.day) } label: {
            Label { Text(verbatim: "Add a dish") } icon: { Image(systemName: "plus") }
        }
        if day.logged != nil {
            Button { Task { await viewModel.unlog(day.day) } } label: {
                Label { Text(verbatim: "Not eaten") } icon: { Image(systemName: "arrow.uturn.backward") }
            }
        }
        if let night = day.night {
            Menu {
                ForEach(night.dishes) { dish in
                    Button(dish.name) { open(dish, night: night) }
                }
            } label: {
                Label { Text(verbatim: "Recipes") } icon: { Image(systemName: "book.closed") }
            }
            Menu {
                ForEach(night.dishes) { dish in
                    Button(dish.name) { Task { await viewModel.remove(dish.slug, from: day.day) } }
                }
            } label: {
                Label { Text(verbatim: "Remove a dish") } icon: { Image(systemName: "minus.circle") }
            }
            Menu {
                Picker(selection: Binding(
                    get: { night.servings },
                    set: { servings in Task { await viewModel.setServings(servings, on: day.day) } }
                )) {
                    ForEach(MealsCopy.servingsChoices(including: night.servings), id: \.self) { n in
                        Text(verbatim: "\(n)").tag(n)
                    }
                } label: { EmptyView() }
            } label: {
                Label { Text(verbatim: "Servings: \(night.servings)") } icon: { Image(systemName: "person.2") }
            }
            Menu {
                ForEach(home.days.filter { $0.day != day.day }) { other in
                    Button(MealsCopy.moveLabel(other)) {
                        Task { await viewModel.move(from: day.day, to: other.day) }
                    }
                }
            } label: {
                Label { Text(verbatim: "Move to") } icon: { Image(systemName: "arrow.left.arrow.right") }
            }
            Button(role: .destructive) { Task { await viewModel.clear(day.day) } } label: {
                Label { Text(verbatim: "Clear the night") } icon: { Image(systemName: "trash") }
            }
        }
    }

    struct PickerTarget: Identifiable {
        let day: String
        var id: String { day }
    }
}

/// One day of the week: its date, the meal (main, then sides), and its `DeckDot` (`MealsCopy.dayDot`),
/// drawn as the planner's review draws days. An open night offers a plus in its place.
private struct MealsDayRow: View {
    let day: MealsDay
    /// The phone's day, YYYY-MM-DD.
    let today: String
    let paper: HermexPaper
    let onAdd: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isToday: Bool { day.day == today }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(verbatim: MealsCopy.weekday(day.day))
                    .font(AppFont.caption2(weight: isToday ? .semibold : nil))
                Text(verbatim: MealsCopy.dayNumber(day.day))
                    .font(AppFont.display(style: .subheadline, weight: .semibold))
            }
            .foregroundStyle(isToday ? Color.hxTextPrimary : Color.hxTextSecondary)
            .frame(width: 34)
            meal
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, HXSpace.md)
        .padding(.vertical, isEmpty ? 0 : HXSpace.sm)
        .frame(maxWidth: .infinity, minHeight: isEmpty ? HXSpace.rowCompact : HXSpace.row, alignment: .leading)
        .contentShape(Rectangle())
        // A week edit fades the night's new words in where the old ones were.
        .contentTransition(.opacity)
        .accessibilityElement(children: .combine)
    }

    private var isEmpty: Bool { day.night == nil && day.logged == nil }

    @ViewBuilder
    private var meal: some View {
        if let logged = day.logged, day.night == nil || logged.out {
            Text(verbatim: logged.out ? "Ate out" : logged.dishes.map(\.name).joined(separator: " · "))
                .font(AppFont.subheadline())
                .foregroundStyle(Color.hxTextSecondary)
        } else if let night = day.night, let main = night.main {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: main.name)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(day.logged == nil ? Color.hxTextPrimary : Color.hxTextSecondary)
                if let sides = MealsCopy.sidesLine(night) {
                    Text(verbatim: sides)
                        .font(AppFont.caption())
                        .foregroundStyle(Color.hxTextSecondary)
                }
            }
        }
        // A night with nothing planned says so once, through the plus: seven
        // rows of "Nothing planned" say nothing.
    }

    @ViewBuilder
    private var trailing: some View {
        if let serves = day.night.flatMap({ MealsCopy.serves($0.servings) }), day.logged == nil {
            HXChip(paper: paper, label: serves)
        }
        if day.night == nil && day.logged == nil {
            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(AppFont.subheadline(weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.hxPress(.icon))
            .foregroundStyle(Color.accentColor)
            // Centers the 44 pt target on the 22 pt column the other days' dots use.
            .padding(.trailing, -11)
            .accessibilityLabel(Text(verbatim: "Plan \(MealsCopy.weekdayName(day.day))"))
        } else {
            let dot = MealsCopy.dayDot(day, today: today)
            DeckDot(state: dot, ink: paper.glow, column: 22, size: 22)
                // A night logged lands its dot on `pop`; DeckDot's done case animates inside this transaction.
                .animation(HXMotion.pop(reduceMotion: reduceMotion), value: dot)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: MealsCopy.dayDotLabel(day, today: today)))
        }
    }
}

extension MealsCopy {
    /// A week row's `DeckDot` state, as the planner's review draws days (`reviewDot`): done once
    /// logged, a heavy ring tonight and for a past night planned but never logged (it needs a look),
    /// dashed ahead, and the small off mark with nothing planned.
    static func dayDot(_ day: MealsDay, today: String) -> String {
        if day.logged != nil { return "done" }
        guard day.night != nil else { return "off" }
        return day.day > today ? "ahead" : "today"
    }

    static func dayDotLabel(_ day: MealsDay, today: String) -> String {
        switch dayDot(day, today: today) {
        case "done": "Logged"
        case "today": day.day == today ? "Tonight" : "Needs a look"
        case "ahead": "Planned"
        default: "Nothing planned"
        }
    }

    /// "Wed · Kabocha with pork riblets", or "Sun · nothing planned".
    static func swapLabel(_ day: MealsDay) -> String {
        "\(weekday(day.day)) · \(day.night?.main?.name ?? "nothing planned")"
    }

    /// "Wed (swaps with Kabocha with pork riblets)", or "Sun".
    static func moveLabel(_ day: MealsDay) -> String {
        guard let main = day.night?.main?.name else { return weekdayName(day.day) }
        return "\(weekdayName(day.day)) (swaps with \(main))"
    }

    static func servingsChoices(including current: Int) -> [Int] {
        Array(Set(servingsChoices + [current])).sorted()
    }
}
