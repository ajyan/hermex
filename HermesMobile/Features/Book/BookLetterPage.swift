import SwiftUI

/// The letter to her, in her room: the prompt, his words, then when she may open it. Each letter leaves an object in
/// the room, by its topic.
///
/// These words are private (`BookPageKind.isPrivate`). They go to their own card and nowhere else, so the page offers
/// no chat.
struct BookLetterPage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void

    @State private var showsRoom = false
    @State private var isReading = false
    @State private var asksToPause = false
    @State private var pens = BookPens()
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = model.words(on: .letter), room = model.room
        BookNowPage(
            weather: weather, showsTemperature: false,
            top: .init(isIndoors: true, more: AnyView(more)), least: BookFraming.windowRoom,
            microphone: { moment in
                model.letterRest == .none ? model.draft(on: .letter).map { BookMicrophone(pen: pens.pen(for: $0), palette: moment.palette) } : nil
            },
            time: time, openMenu: openMenu,
            // The whole picture leads into the room.
            tapPicture: { showsRoom = true }
        ) { moment, isStirring in
            BookRoomPicture(
                room: room, moment: moment, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, isStirring: isStirring,
                arriving: model.arrivingLetter, arrived: model.letterArrived
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Her room")
            .accessibilityHint("Opens her room, where each letter has its place")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showsRoom = true }
        } words: { moment in
            let palette = moment.palette
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if model.letterRest != .none {
                    // On a hard day the letter can wait. Once he has let it be, the page says nothing of it.
                    BookPlainLine(text: model.letterRest == .offered ? "Her letter can wait." : "That’s all on this page.", palette: palette)
                        .bookFirst(model.letterRest == .offered)
                } else if let draft = model.draft(on: .letter) {
                    ask(draft, palette)
                } else {
                    if words.isBlank {
                        BookPlainLine(text: "That’s all on this page.", palette: palette)
                    } else {
                        kept(words, palette)
                    }
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                    BookUnsentNote(saving: model.saving, palette: palette)
                }
            }
            .bookCovered(on: .letter)
            .sheet(isPresented: $isReading) { BookLetterSheet(model: model, date: model.date, palette: palette) }
        } main: { _ in
            // On a hard day letting it be is the page's main button, and writing is under it. It asks him nothing until he
            // taps that.
            if model.letterRest == .offered {
                Button("Not today") {
                    model.restLetter()
                    turn()
                }
                .buttonStyle(.hxPrimary(.large))
            } else if model.letterRest == .none, let draft = model.draft(on: .letter) {
                BookWritingMain(pen: pens.pen(for: draft), turn: turn) { Task { await model.finish(draft) } }
            } else {
                Button("Turn the page", action: turn).buttonStyle(.hxPrimary(.large))
            }
        } choices: { moment in
            BookQuietRow {
                if model.letterRest != .none {
                    BookQuietButton(name: "Write to her", palette: moment.palette, action: model.openLetter)
                } else if let draft = model.draft(on: .letter), draft.date != model.date || draft.original != "" {
                    BookCancel(pen: pens.pen(for: draft), palette: moment.palette) { model.stopWriting(on: .letter) }
                }
            }
        }
        #if DEBUG
        .task { if BookSample.launch?.opensRoom == true { showsRoom = true } }
        #endif
        .fullScreenCover(isPresented: $showsRoom) { BookRoomView(model: model, weather: weather, time: time) }
        .confirmationDialog("Pause pages about her?", isPresented: $asksToPause, titleVisibility: .visible) {
            Button("Pause") { Task { await model.pauseHer(true) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(BookSettings.pauseWords) The switch is in Settings, under Book.")
        }
    }

    private var more: some View {
        Menu {
            Button("Her room", systemImage: "door.left.hand.open") { showsRoom = true }
            Button("Pause pages about her", systemImage: "pause.circle") { asksToPause = true }
        } label: {
            BookPillSymbol(name: "ellipsis")
        }
        .buttonStyle(.hxPress(.icon))
        .accessibilityLabel("More for this page")
    }

    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.md) {
            BookAsk(question: model.letterQuestion ?? "", palette: palette)
            BookWriting(
                pen: pens.pen(for: draft), placeholder: "Dear you", palette: palette, from: draft.label(on: model.date),
                couldNotKeep: model.couldNotKeep
            )
            .id(ObjectIdentifier(draft))
        }
    }

    /// The first lines of the letter, so that the room stays in sight, and the way to the whole of it.
    @ViewBuilder
    private func kept(_ words: String, _ palette: BookPalette) -> some View {
        BookKeptWords(
            text: words, name: "letter", isFirst: true, palette: palette, lines: typeSize.isAccessibilitySize ? 5 : 3, read: { isReading = true },
            leftAsItIs: model.leftAsItIs("letter"), edit: { model.write(on: .letter) }, delete: { Task { await model.takeBack(.letter) } },
            // One day's letters are one object, and this phone may not know of the others.
            deleting: { "It goes from your Mac too, unless you changed it there. What it left in her room goes with the day’s last letter." }
        )
        BookOpeningChoice(opening: model.opening(ofLetterOf: model.date), palette: palette) { opening in
            Task { await model.choose(opening, forLetterOf: model.date) }
        }
    }
}

/// When she can open a letter. One tap chooses, and he can change it any time.
struct BookOpeningChoice: View {
    let opening: BookOpening?
    let palette: BookPalette
    let choose: (BookOpening?) -> Void

    /// The age last chosen, so that going to a moment and back keeps it.
    @State private var lastAge = BookOpening.firstAge
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            Text("When can she open it?")
                .font(AppFont.display(style: .body, weight: .medium))
                .foregroundStyle(palette.text.color())
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            // Larger words fill their 44 pt, so their rows need a space of their own.
            FlowRow(spacing: HXSpace.sm, rowSpacing: typeSize >= .xxLarge ? HXSpace.sm : 0) {
                choice("Decide later", isChosen: opening == nil) { choose(nil) }
                choice(BookOpening.age(age).words, isChosen: isAge) { choose(.age(age)) }
                    .overlay(alignment: .trailing) { if isAge { stepper } }
                ForEach(BookOpening.Moment.allCases, id: \.self) { moment in
                    choice(BookOpening.moment(moment).words, isChosen: opening == .moment(moment)) { choose(.moment(moment)) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { if case .age(let age) = opening { lastAge = age } }
    }

    private var isAge: Bool { if case .age = opening { true } else { false } }
    private var age: Int { if case .age(let age) = opening { age } else { lastAge } }

    private var stepper: some View {
        HStack(spacing: 0) {
            step("minus", by: -1)
            step("plus", by: 1)
        }
        // The chosen age beside it says the number, and takes VoiceOver's up and down.
        .accessibilityHidden(true)
    }

    private func step(_ symbol: String, by years: Int) -> some View {
        Button { change(age: years) } label: {
            Image(systemName: symbol)
                .font(AppFont.body(weight: .semibold))
                // The target is a fixed size, so its mark stops growing with it.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(palette.question.color())
                .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.icon))
        .buttonRepeatBehavior(.enabled)
        .disabled(!BookOpening.ages.contains(age + years))
    }

    private func change(age years: Int) {
        let next = age + years
        guard BookOpening.ages.contains(next) else { return }
        lastAge = next
        choose(.age(next))
    }

    private func choice(_ words: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: HXRadius.lg, style: .continuous), holdsStepper = isChosen && isAge
        return Button(action: action) {
            Text(words)
                .font(AppFont.display(style: .subheadline))
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .foregroundStyle(palette.text.color())
                .padding(.leading, HXSpace.md)
                // The chosen age has its minus and plus inside the same outline.
                .padding(.trailing, holdsStepper ? HXSpace.rowCompact * 2 : HXSpace.md)
                .padding(.vertical, HXSpace.sm)
                .background(palette.field.color(), in: shape)
                // Quieter than the page's button: an outline, not a fill.
                .overlay { if isChosen { shape.strokeBorder(palette.question.color(), lineWidth: 2) } }
                .frame(minHeight: HXSpace.rowCompact)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.capsule))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .modifier(BookAgeAdjusting(isOn: holdsStepper) { change(age: $0) })
    }
}

/// VoiceOver changes the chosen age by swiping up and down.
private struct BookAgeAdjusting: ViewModifier {
    let isOn: Bool
    let change: (Int) -> Void

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: change(1)
                case .decrement: change(-1)
                @unknown default: break
                }
            }
        } else {
            content
        }
    }
}
