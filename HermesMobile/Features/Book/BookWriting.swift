import SwiftUI

/// Where he says or types his words: the field, the microphone as the largest control, and Done once there are
/// words. What he says is written into the draft as it is heard, so nothing here is lost with the app.
struct BookWriting: View {
    @Bindable var draft: BookModel.Draft
    let placeholder: String
    let palette: BookPalette
    /// The page is only a microphone until he speaks, or asks to type.
    var startsAsMicrophone = false
    /// The day the words are from, on a later day's page.
    var from: String?
    /// The phone couldn't write the words down.
    let couldNotKeep: Bool
    /// Beside "Type instead", while there are no words.
    var turnOn: (() -> Void)?
    /// Leaves the field, and the words as they were. Nil where the field belongs to the page.
    var cancel: (() -> Void)?
    /// Called once the last words are heard and tidied.
    let done: () -> Void

    @Environment(\.dictationServer) private var macServer
    @Environment(\.bookTouch) private var touch
    @Environment(\.bookArrival) private var arrival
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var isFocused: Bool
    @State private var dictation = DictationModel()
    @State private var isTyping = false
    @State private var isFinishing = false
    @State private var asksToDiscard = false

    /// The controls there are for a state of the field, top to bottom.
    enum Control { case field, microphone, done, typeInstead, cancel }

    static func controls(startsAsMicrophone: Bool, hasWords: Bool, isTyping: Bool, isListening: Bool, canCancel: Bool) -> [Control] {
        let showsField = !startsAsMicrophone || hasWords || isTyping
        return (showsField ? [.field] : []) + [.microphone] + (hasWords ? [.done] : [])
            + (showsField || isListening ? [] : [.typeInstead]) + (canCancel ? [.cancel] : [])
    }

    /// Where dictation is tidied. The Mac keeps a log of what it tidies, so private words stay on the phone.
    private var server: URL? { draft.page.isPrivate ? nil : macServer }

    private var controls: [Control] {
        Self.controls(
            startsAsMicrophone: startsAsMicrophone, hasWords: !draft.text.isBlank, isTyping: isTyping,
            isListening: dictation.isBusy, canCancel: cancel != nil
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
            microphone
            if couldNotKeep { BookCouldNotKeep(palette: palette) }
            if controls.contains(.done) {
                Button(isFinishing ? "Tidying your words" : "Done", action: finish)
                    .buttonStyle(.hxPrimary(.large))
                    .allowsHitTesting(!isFinishing)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HXSpace.xl) { choices(controls) }
                VStack(spacing: 0) { choices(controls) }
            }
        }
        .frame(maxWidth: .infinity)
        .tint(palette.question.color())
        .environment(\.dictationServer, server)
        .onAppear { dictation.opened($draft.text, server: server) }
        .onChange(of: isFocused) { inHand(isTyping: isFocused, isSpeaking: dictation.isBusy) }
        .onChange(of: dictation.isBusy) { inHand(isTyping: isFocused, isSpeaking: dictation.isBusy) }
        .onDisappear { inHand(isTyping: false, isSpeaking: false) }
        .hxOwnsKeyboardDone()
        .confirmationDialog("Discard what you wrote?", isPresented: $asksToDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { cancel?() }
            Button("Keep writing", role: .cancel) {}
        }
    }

    private func inHand(isTyping: Bool, isSpeaking: Bool) {
        // A page that only comes to have its picture taken holds nothing.
        guard arrival.isUp || draft.isInHand else { return }
        touch?.isTyping = isTyping
        touch?.isSpeaking = isSpeaking
        draft.isInHand = isTyping || isSpeaking
    }

    /// What else he can do, in plain words, or what the microphone hears when it is alone.
    @ViewBuilder
    private func choices(_ controls: [Control]) -> some View {
        if controls.contains(.typeInstead) {
            BookQuietButton(name: "Type instead", palette: palette) {
                isTyping = true
                isFocused = true
            }
            if let turnOn { BookQuietButton(name: "Turn the page", palette: palette, action: turnOn) }
        } else if dictation.isBusy, !controls.contains(.field) {
            status.frame(minHeight: HXSpace.rowCompact)
        }
        if let cancel, !isFinishing {
            BookQuietButton(name: "Cancel", palette: palette) {
                if draft.hasChanges { asksToDiscard = true } else { cancel() }
            }
        }
    }

    private var field: some View {
        TextField("", text: $draft.text, prompt: Text(placeholder).foregroundStyle(palette.quiet.color()), axis: .vertical)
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

    /// The microphone, with its state beside it, or under it at large text sizes.
    private var microphone: some View {
        VStack(spacing: HXSpace.sm) {
            ZStack {
                DictationMicButton(
                    text: $draft.text, model: dictation, prominentOnTint: palette.onAction.color(),
                    prominentDiameter: startsAsMicrophone ? Self.largeMicrophone : DictationMicButton.prominentSize
                )
                .tint(palette.action.color())
                // The circle keeps its size, so its symbol stops growing before it reaches the edge.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                if !typeSize.isAccessibilitySize {
                    HStack {
                        beside
                        Spacer(minLength: 0)
                    }
                }
            }
            if typeSize.isAccessibilitySize { beside }
        }
        // Room for the ring while it listens.
        .padding(.vertical, HXSpace.sm)
        .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: dictation.isListening)
    }

    @ViewBuilder
    private var beside: some View {
        if controls.contains(.field) {
            if dictation.canUndoTidy { DictationOriginalButton(dictation: dictation) } else { status }
        }
    }

    /// The microphone's own label says the same to VoiceOver.
    private var status: some View {
        Text(DeckWritingSheet.status(dictation))
            .font(AppFont.display(style: .footnote))
            .foregroundStyle(palette.quiet.color())
            .accessibilityHidden(true)
    }

    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        Task {
            await dictation.finish()
            isFinishing = false
            done()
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

    var body: some View {
        HStack(alignment: .top, spacing: HXSpace.sm) {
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
                    .contentShape(Rectangle())
                    .onTapGesture { read?() }
                if let leftAsItIs { BookByHandNote(text: leftAsItIs, palette: palette) }
                if let read { BookQuietButton(name: "Read it", palette: palette, action: read) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, HXSpace.sm)
            .padding(.bottom, read == nil ? HXSpace.sm : 0)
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
                    .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact)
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
        Text("This couldn't be saved on this phone. Your words are still here.")
            .font(AppFont.display(style: .subheadline))
            .foregroundStyle(palette.text.color())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Where his words are, plainly. Nil when there is nothing to say.
enum BookSavingWords {
    static func line(_ saving: BookModel.Saving) -> String? {
        switch saving {
        case .nothing: nil
        case .sending: "Saved on your phone. Sending it to your Mac now."
        case .waiting: "Saved on your phone. It will reach your Mac when it's back."
        case .refused: "Saved on your phone. Your Mac couldn't file it yet; it will try again."
        case .saved: "Your lantern is lit."
        }
    }
}
