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

/// Where he says or types his words: the field, and the microphone as the largest control. What he says is written into the
/// draft as it is heard, so nothing here is lost with the app. Done is `BookWritingMain`, at the page's foot.
struct BookWriting: View {
    @Bindable var pen: BookPen
    let placeholder: String
    let palette: BookPalette
    /// The page is only a microphone until he speaks, or asks to type.
    var startsAsMicrophone = false
    /// The day the words are from, on a later day's page.
    var from: String?
    /// The phone couldn't write the words down.
    let couldNotKeep: Bool

    @Environment(\.dictationServer) private var macServer
    @Environment(\.bookTouch) private var touch
    @Environment(\.bookArrival) private var arrival
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    /// Room for what the microphone says under it, kept while it says nothing.
    @ScaledMetric(relativeTo: .footnote) private var statusHeight: CGFloat = 24

    private var dictation: DictationModel { pen.dictation }
    private var text: Binding<String> {
        let draft = pen.draft
        return Binding { draft.text } set: { draft.text = $0 }
    }

    /// The controls there are for a state of the field, top to bottom.
    enum Control { case field, microphone, typeInstead }

    static func controls(startsAsMicrophone: Bool, hasWords: Bool, isTyping: Bool, isListening: Bool) -> [Control] {
        let showsField = !startsAsMicrophone || hasWords || isTyping
        return (showsField ? [.field] : []) + [.microphone] + (showsField || isListening ? [] : [.typeInstead])
    }

    /// Where dictation is tidied. The Mac keeps a log of what it tidies, so private words stay on the phone.
    private var server: URL? { pen.draft.page.isPrivate ? nil : macServer }

    private var controls: [Control] {
        Self.controls(
            startsAsMicrophone: startsAsMicrophone, hasWords: !pen.draft.text.isBlank, isTyping: pen.isTyping, isListening: dictation.isBusy
        )
    }

    /// Larger where it is the only control.
    private static let largeMicrophone: CGFloat = 88

    var body: some View {
        let controls = controls
        VStack(spacing: HXSpace.md) {
            if let from {
                Text(from)
                    .font(AppFont.display(style: .footnote))
                    .foregroundStyle(palette.quiet.color())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if controls.contains(.field) { field }
            VStack(spacing: 0) {
                microphone
                if controls.contains(.typeInstead) {
                    BookQuietButton(name: "Type instead", palette: palette) {
                        pen.isTyping = true
                        isFocused = true
                    }
                } else {
                    status.frame(height: controls.contains(.field) ? statusHeight : max(statusHeight, HXSpace.rowCompact))
                }
            }
            if couldNotKeep { BookCouldNotKeep(palette: palette) }
        }
        .frame(maxWidth: .infinity)
        .tint(palette.question.color())
        .environment(\.dictationServer, server)
        .onAppear { dictation.opened(text, server: server) }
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
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(palette.quiet.color()), axis: .vertical)
            .bookHisWords()
            .foregroundStyle(palette.text.color())
            .lineLimit(2...8)
            .focused($isFocused)
            .padding(.horizontal, HXSpace.lg)
            .padding(.vertical, HXSpace.md)
            .background(palette.field.color(), in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
            .accessibilityLabel(placeholder)
    }

    private var microphone: some View {
        DictationMicButton(
            text: text, model: dictation, prominentOnTint: palette.onAction.color(),
            prominentDiameter: startsAsMicrophone ? Self.largeMicrophone : DictationMicButton.prominentSize
        )
        .tint(palette.action.color())
        // The circle keeps its size, so its symbol stops growing before it reaches the edge.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // Room for the ring while it listens.
        .padding(.vertical, HXSpace.sm)
        // Its touches win over the words under it.
        .zIndex(1)
        .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: dictation.isListening)
    }

    /// What the microphone is doing, or the way back to the words as he said them. Nothing while it waits for him: its own
    /// label, for VoiceOver, says what it is.
    @ViewBuilder
    private var status: some View {
        if controls.contains(.field), dictation.canUndoTidy {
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
