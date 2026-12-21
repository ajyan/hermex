import SwiftUI

/// What the question is about, kept in sight over the words: the card's photo, or a line of what it said.
struct DeckWritingCue {
    var photo: DeckPhoto?
    var line: String?
    /// The line is a quote, a highlight or a past entry, so it keeps the serif.
    var isSavedWords = false
    let server: URL
    let load: @MainActor (String) async -> Data?
}

/// The deck's one writing sheet (DESIGN.md § Screens, The deck): the question on the card's
/// paper with its cue (`DeckWritingCue`), the whole sheet for words, and a foot bar at the thumb with the mic as its largest
/// control, Original once words were tidied, and the sheet's one Done. Text saves as he types
/// through `onChange`, so closing the sheet any way keeps it. Done waits for dictation to land
/// and be tidied; a swipe can't close the sheet mid-dictation.
struct DeckWritingSheet: View {
    let title: String
    /// A small line under the title saying what to write.
    var subtitle: String?
    let placeholder: String
    /// `serif` for words he keeps (a value's line, the note).
    var serif = false
    let palette: DeckPalette
    var cue: DeckWritingCue?
    /// The words the sheet opens with.
    let initial: String
    /// Called with the new words on every edit, never for loading `initial`.
    let onChange: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dictationServer) private var server
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isFocused: Bool
    @State private var text = ""
    /// The mic, which Done waits on so the tidied words are what's saved.
    @State private var dictation = DictationModel()
    @State private var isClosing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts the phrases the mic has heard: each sends one ring of stars closing in on it.
    @State private var heard = 0.0
    @State private var lastHeard = Date.distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            if dynamicTypeSize.isAccessibilitySize {
                // At the largest sizes the question alone can fill the sheet: it scrolls, and the words keep room.
                ScrollView { header }.frame(maxHeight: Self.largeTextHeader)
            } else {
                header
            }
            TextEditor(text: $text)
                .font(bodyFont)
                .foregroundStyle(Color.hxTextPrimary)
                .scrollContentBackground(.hidden)
                .focused($isFocused)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(verbatim: placeholder)
                            .font(bodyFont)
                            .foregroundStyle(palette.secondaryInk)
                            .padding(.top, HXSpace.sm)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(.horizontal, HXSpace.xl)
        .padding(.top, HXSpace.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) { footBar }
        .background(palette.paper.ignoresSafeArea())
        .tint(palette.ink)
        .environment(\.hxPaper, palette.isNeutralCard ? nil : palette.colors)
        .interactiveDismissDisabled(dictation.isBusy)
        .hxOwnsKeyboardDone()
        .onAppear {
            text = initial
            dictation.opened($text, server: server)
            isFocused = true
        }
        .onChange(of: text) { old, new in
            // Loading `initial` isn't an edit: opening and closing leaves the answer as it was.
            if old.isEmpty && new == initial { return }
            onChange(new)
        }
        .onChange(of: dictation.writes) { hearPhrase() }
        .presentationDragIndicator(.visible)
    }

    private static let largeTextHeader: CGFloat = 200
    private static let cuePhoto: CGFloat = 64

    /// The question, with the photo it asks about beside it or a line of the card under it.
    private var header: some View {
        HStack(alignment: .top, spacing: HXSpace.md) {
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                Text(verbatim: title)
                    .font(AppFont.display(style: .title3, weight: .semibold))
                    .foregroundStyle(palette.headline(for: title))
                if let line = subtitle ?? cue?.line {
                    Text(verbatim: line)
                        .font(subtitle == nil && cue?.isSavedWords == true ? AppFont.serif(style: .subheadline) : AppFont.subheadline())
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(subtitle == nil && !dynamicTypeSize.isAccessibilitySize ? 3 : nil)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if let cue, let photo = cue.photo {
                WeekPhotoImage(server: cue.server, sessionID: nil, path: "photos/\(photo.id)", thumbnailPixels: 1200,
                               load: { _ in await cue.load(photo.id) }) {
                    Image(systemName: "photo").foregroundStyle(palette.ink)
                }
                .frame(width: Self.cuePhoto, height: Self.cuePhoto)
                .clipShape(RoundedRectangle(cornerRadius: HXRadius.xs, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: photo.spokenLabel))
            }
        }
    }

    private var bodyFont: Font { serif ? AppFont.serif(style: .body) : AppFont.body() }

    private static let heardReach: CGFloat = 22
    /// A phrase at most this often, the call's own pace (`VoicePulses`).
    private static let phraseGap: TimeInterval = 1.1

    /// Words arriving while the mic listens are a phrase heard: one ring of stars closes in on the
    /// mic (DESIGN.md § Light). Typing moves nothing, and nothing redraws between phrases.
    private func hearPhrase() {
        guard dictation.isListening, !reduceMotion, Date().timeIntervalSince(lastHeard) >= Self.phraseGap else { return }
        lastHeard = Date()
        heard = heard.rounded(.down)
        withAnimation(HXMotion.wake(reduceMotion: reduceMotion)) { heard += 1 }
    }

    /// The mic in the middle, where either thumb reaches it; what it is doing leading; Done trailing.
    private var footBar: some View {
        ZStack {
            HStack(spacing: HXSpace.sm) {
                if dictation.canUndoTidy {
                    DictationOriginalButton(dictation: dictation)
                } else if !dynamicTypeSize.isAccessibilitySize {
                    // The mic's own label says the same to VoiceOver; at the largest sizes there is no room.
                    Text(verbatim: DeckWritingSheet.status(dictation))
                        .font(AppFont.caption(weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: DictationMicButton.prominentSize + HXSpace.xl)
                Button {
                    isClosing = true
                    Task {
                        await dictation.finish()
                        dismiss()
                    }
                } label: { Text(verbatim: "Done") }
                    .buttonStyle(.hxSecondary)
                    .fixedSize()
                    .disabled(isClosing)
            }
            DictationMicButton(text: $text, model: dictation, prominentOnTint: palette.onInk)
                .background {
                    HXStarRing(phase: heard, color: palette.ink, reach: Self.heardReach)
                        .frame(width: DictationMicButton.prominentSize + Self.heardReach * 2 + HXSpace.md,
                               height: DictationMicButton.prominentSize + Self.heardReach * 2 + HXSpace.md)
                }
        }
        .padding(.horizontal, HXSpace.lg)
        .padding(.top, HXSpace.sm)
        .padding(.bottom, HXSpace.md)
        .background(palette.paper)
    }

    /// What the mic is doing, in a word or two, beside it.
    @MainActor
    static func status(_ dictation: DictationModel) -> String {
        if dictation.isTidying || dictation.phase == .finishing { return "Tidying" }
        if dictation.isStarting { return "" }
        return dictation.isListening ? "Listening" : "Tap to talk"
    }
}
