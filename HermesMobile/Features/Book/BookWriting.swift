import SwiftUI

/// The microphone and the state of one field, which the words' place and the page's foot share: the field is above, Done is
/// the foot's capsule.
@MainActor @Observable
final class BookPen {
    let draft: BookModel.Draft
    let dictation = DictationModel()
    /// He asked for the field, where there was only a microphone.
    var isTyping = false
    private(set) var isFinishing = false

    init(_ draft: BookModel.Draft) { self.draft = draft }

    var text: Binding<String> { Binding { self.draft.text } set: { self.draft.text = $0 } }

    /// Where dictation is tidied. The Mac keeps a log of what it tidies, so private words stay on the phone.
    func server(_ mac: URL?) -> URL? { draft.page.isPrivate ? nil : mac }

    func controls(_ startsAsMicrophone: Bool) -> [BookWriting.Control] {
        BookWriting.controls(
            startsAsMicrophone: startsAsMicrophone, hasWords: !draft.text.isBlank, isTyping: isTyping, isListening: dictation.isBusy
        )
    }

    /// - Parameter done: called once the last words are heard and tidied.
    func finish(_ done: @escaping () -> Void) {
        guard !isFinishing else { return }
        isFinishing = true
        Task {
            await dictation.finish()
            isFinishing = false
            done()
        }
    }
}

/// A page's pen, a new one for each draft. Nothing watches it, so a page may ask while it is drawn.
@MainActor
final class BookPens {
    private var pen: BookPen?

    func pen(for draft: BookModel.Draft) -> BookPen {
        if let pen, pen.draft === draft { return pen }
        let pen = BookPen(draft)
        self.pen = pen
        return pen
    }
}

/// The page's capsule beside a field: Done once it has words, and the way on until then. It is one button throughout, so
/// that it changes in place.
struct BookWritingMain: View {
    /// Nil while the page has no field. The way on is then the main thing to do.
    let pen: BookPen?
    /// Nil on a page that leads nowhere else. Done waits there.
    let turn: (() -> Void)?
    let done: () -> Void

    enum Slot { case turn, waiting, done }

    static func slot(hasWords: Bool, canTurn: Bool) -> Slot { hasWords ? .done : canTurn ? .turn : .waiting }

    var body: some View {
        let slot = Self.slot(hasWords: pen?.draft.text.isBlank == false, canTurn: turn != nil)
        let isFinishing = slot == .done && pen?.isFinishing == true
        Button(slot == .turn ? "Turn the page" : isFinishing ? "Tidying your words" : "Done") {
            if slot == .done { pen?.finish(done) } else { turn?() }
        }
        .buttonStyle(slot == .done || pen == nil ? .hxPrimary(.large) : .hxSecondary(.large))
        .disabled(slot == .waiting)
        .allowsHitTesting(!isFinishing)
    }
}

/// Leaves a field, and the words as they were. It asks before it lets any go.
struct BookCancel: View {
    let pen: BookPen
    let palette: BookPalette
    let cancel: () -> Void
    @State private var asksToDiscard = false

    var body: some View {
        if !pen.isFinishing {
            BookQuietButton(name: "Cancel", palette: palette) {
                if pen.draft.hasChanges { asksToDiscard = true } else { cancel() }
            }
            .confirmationDialog("Discard what you wrote?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { cancel() }
                Button("Keep writing", role: .cancel) {}
            }
        }
    }
}

/// Where he types his words, and where what he says is written as it is heard, so nothing here is lost with the app. The
/// microphone (`BookMicrophone`) and Done (`BookWritingMain`) are at the page's foot.
struct BookWriting: View {
    @Bindable var pen: BookPen
    let placeholder: String
    let palette: BookPalette
    /// The page is only a microphone until he speaks, or asks to type.
    var startsAsMicrophone = false
    /// How tall the empty field is.
    var leastLines = 2
    /// The day the words are from, on a later day's page.
    var from: String?
    /// The phone couldn't write the words down.
    let couldNotKeep: Bool

    @Environment(\.dictationServer) private var macServer
    @Environment(\.bookTouch) private var touch
    @Environment(\.bookArrival) private var arrival
    @FocusState private var isFocused: Bool

    private var dictation: DictationModel { pen.dictation }

    /// The controls there are for a state of the field, top to bottom.
    enum Control { case field, microphone, typeInstead }

    static func controls(startsAsMicrophone: Bool, hasWords: Bool, isTyping: Bool, isListening: Bool) -> [Control] {
        let showsField = !startsAsMicrophone || hasWords || isTyping
        return (showsField ? [.field] : []) + [.microphone] + (showsField || isListening ? [] : [.typeInstead])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.md) {
            if let from {
                Text(from)
                    .font(AppFont.display(style: .footnote))
                    .foregroundStyle(palette.quiet.color())
            }
            if pen.controls(startsAsMicrophone).contains(.field) { field }
            if couldNotKeep { BookCouldNotKeep(palette: palette) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Something is always there, so that it always appears.
        .background { Color.clear.frame(height: 1) }
        .tint(palette.question.color())
        .onAppear { dictation.opened(pen.text, server: pen.server(macServer)) }
        .onChange(of: isFocused) { inHand(isTyping: isFocused, isSpeaking: dictation.isBusy) }
        .onChange(of: dictation.isBusy) { inHand(isTyping: isFocused, isSpeaking: dictation.isBusy) }
        .onDisappear { inHand(isTyping: false, isSpeaking: false) }
        .hxOwnsKeyboardDone()
    }

    private func inHand(isTyping: Bool, isSpeaking: Bool) {
        // A page that only comes to have its picture taken holds nothing.
        guard arrival.isUp || pen.draft.isInHand else { return }
        touch?.isTyping = isTyping
        touch?.isSpeaking = isSpeaking
        pen.draft.isInHand = isTyping || isSpeaking
    }

    private var field: some View {
        TextField("", text: pen.text, prompt: Text(placeholder).foregroundStyle(palette.quiet.color()), axis: .vertical)
            .bookHisWords()
            .foregroundStyle(palette.text.color())
            .lineLimit(leastLines...8)
            .focused($isFocused)
            .padding(.horizontal, HXSpace.lg)
            .padding(.vertical, HXSpace.md)
            .background(palette.field.color(), in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            // It came because he asked to type.
            .onAppear { if pen.isTyping, startsAsMicrophone { isFocused = true } }
            .accessibilityLabel(placeholder)
            .bookWholeOrHidden(!isFocused)
    }
}

/// The microphone, the largest control on a page with a field, in the page's foot: whole whatever the words above it do.
struct BookMicrophone: View {
    let pen: BookPen
    let palette: BookPalette
    /// As `BookWriting` has it.
    var startsAsMicrophone = false

    @Environment(\.dictationServer) private var macServer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Room for what the microphone says under it, kept while it says nothing.
    @ScaledMetric(relativeTo: .footnote) private var statusHeight: CGFloat = 24

    /// Larger where it is the only control.
    private static let large: CGFloat = 88
    private var dictation: DictationModel { pen.dictation }

    var body: some View {
        let controls = pen.controls(startsAsMicrophone), hasField = controls.contains(.field)
        VStack(spacing: 0) {
            DictationMicButton(
                text: pen.text, model: dictation, prominentOnTint: palette.onAction.color(),
                prominentDiameter: startsAsMicrophone ? Self.large : DictationMicButton.prominentSize
            )
            .tint(palette.action.color())
            // The circle keeps its size, so its symbol stops growing before it reaches the edge.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            // Room for the ring while it listens.
            .padding(.vertical, HXSpace.sm)
            .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: dictation.isListening)
            if controls.contains(.typeInstead) {
                BookQuietButton(name: "Type instead", palette: palette) { pen.isTyping = true }
            } else {
                status(hasField).frame(height: hasField ? statusHeight : max(statusHeight, HXSpace.rowCompact))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, HXSpace.md)
        .tint(palette.question.color())
        .environment(\.dictationServer, pen.server(macServer))
        // Another draft is another recording: the last one stops as its button goes.
        .id(ObjectIdentifier(pen))
    }

    /// What the microphone is doing, or the way back to the words as he said them. Nothing while it waits for him: its own
    /// label, for VoiceOver, says what it is.
    @ViewBuilder
    private func status(_ hasField: Bool) -> some View {
        if hasField, dictation.canUndoTidy {
            DictationOriginalButton(dictation: dictation).fixedSize()
        } else if dictation.isBusy {
            Text(DeckWritingSheet.status(dictation))
                .font(AppFont.display(style: .footnote))
                .foregroundStyle(palette.quiet.color())
                .fixedSize()
                .accessibilityHidden(true)
        } else {
            Color.clear
        }
    }
}

/// Something he saved today, in his words, with what he can still do with it.
struct BookKeptWords: View {
    let text: String
    /// When he added it, for a quick line.
    var time: String?
    /// What to call it.
    var name = "line"
    /// They are what the page is about now (`bookFirst`).
    var isFirst = false
    let palette: BookPalette
    /// Only this many lines, with "Read it" for the rest.
    var lines: Int?
    var read: (() -> Void)?
    /// What to say when the Mac left the line as he had changed it there (`BookByHand.swift`).
    var leftAsItIs: String?
    /// Takes it to a chat, where the page offers that.
    var talk: (() -> Void)?
    /// Brings back the question after it, which he let be.
    var again: (() -> Void)?
    let edit: () -> Void
    let delete: () -> Void
    /// What deleting it does, when that is more than usual. Asked for as he taps Delete.
    var deleting: () -> String? = { nil }

    @State private var asksToDelete = false
    @State private var warning: String?
    /// The words as they show, and all of them.
    @State private var shownHeight: CGFloat = 0
    @State private var wholeHeight: CGFloat = 0
    private var isCut: Bool { wholeHeight > shownHeight + 1 }

    /// Only measured.
    private var whole: some View {
        Text(text)
            .bookHisWords()
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wholeHeight = $0 }
            .hidden()
            .accessibilityHidden(true)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: HXSpace.xxs) {
                if let time {
                    Text(time)
                        .font(AppFont.display(style: .footnote))
                        .foregroundStyle(palette.quiet.color())
                }
                Text(text)
                    .bookHisWords()
                    .foregroundStyle(palette.text.color())
                    .lineLimit(lines)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                    .background(alignment: .top) { if read != nil { whole } }
                    .contentShape(Rectangle())
                    .onTapGesture { read?() }
                if let leftAsItIs { BookByHandNote(text: leftAsItIs, palette: palette) }
                if let read, isCut { BookQuietButton(name: "Read it", palette: palette, action: read) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, HXSpace.sm)
            .padding(.bottom, read != nil && isCut ? 0 : HXSpace.sm)
            .accessibilityElement(children: read == nil ? .combine : .contain)
            .bookFirst(isFirst)
            Menu {
                if let talk { Button("Talk it through", systemImage: "bubble.left", action: talk) }
                if let again { Button("Answer the next question", systemImage: "text.bubble", action: again) }
                Button("Edit", systemImage: "pencil", action: edit)
                Button("Delete", systemImage: "trash", role: .destructive) {
                    warning = deleting()
                    asksToDelete = true
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(AppFont.body(weight: .semibold))
                    .foregroundStyle(palette.question.color())
                    // Its dots end at the margin, like the words.
                    .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.icon))
            .accessibilityLabel("More for this \(name)")
        }
        .confirmationDialog("Delete this \(name)?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(warning ?? "It goes from your journal too, unless you changed it on your Mac.")
        }
    }
}

/// The phone itself couldn't write something down.
struct BookCouldNotKeep: View {
    let palette: BookPalette

    var body: some View {
        Text("This couldn’t be saved on this phone. Your words are still here.")
            .font(AppFont.display(style: .subheadline))
            .foregroundStyle(palette.text.color())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Where his words are, plainly. Nil when there is nothing to say.
enum BookSavingWords {
    /// - Parameter showsLantern: today's lantern hangs in the picture above, so the line may point to it.
    static func line(_ saving: BookModel.Saving, showsLantern: Bool = false) -> String? {
        switch saving {
        case .nothing: nil
        case .sending: "Saved on your phone. Sending it to your Mac now."
        case .waiting: "Saved on your phone. It will reach your Mac when it’s back."
        case .refused: "Saved on your phone. Your Mac couldn’t file it yet; it will try again."
        case .saved: showsLantern ? "Your lantern is lit." : "Saved."
        }
    }
}
