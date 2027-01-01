import SwiftUI

/// One letter to read: its day, the question, his words, and when she may open it.
struct BookLetterSheet: View {
    let model: BookModel
    let date: String
    let palette: BookPalette

    var body: some View {
        BookLetterStack(palette: palette) { BookLetterReading(model: model, date: date, palette: palette) }
    }
}

/// The box by the crib: every letter that has no place in the room, as a plain list.
struct BookBoxSheet: View {
    let model: BookModel
    let palette: BookPalette
    @State private var path: [String] = []

    var body: some View {
        let room = model.room
        BookLetterStack(path: $path, palette: palette) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(room.box, id: \.date) { letter in
                        Button { if let date = letter.date { path.append(date) } } label: { BookLetterRow(letter: letter, palette: palette, isSecond: room.isSecond(letter)) }
                            .buttonStyle(.hxPress(.row))
                    }
                    if model.mayHaveOlderLetters {
                        Text("Any older letters are in Brain.")
                            .font(AppFont.display(style: .footnote))
                            .foregroundStyle(palette.quiet.color())
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, HXSpace.md)
                    }
                }
                .padding(.horizontal, BookPageParts.gutter)
                .padding(.vertical, HXSpace.md)
            }
            .hxNavigationTitle("In the box", color: palette.text.color())
            .navigationDestination(for: String.self) { date in
                BookLetterReading(model: model, date: date, palette: palette).background(palette.ground.color())
            }
        }
    }
}

/// A letter in a list: what it left in the room, its subject and its day.
struct BookLetterRow: View {
    let letter: BookToday.Kept
    let palette: BookPalette
    /// Its object is in its second color in the room (`BookRoom.isSecond`).
    var isSecond = false

    var body: some View {
        HStack(spacing: HXSpace.md) {
            // What it left in the room, so that the two are seen to be one.
            BookKeepsakeView(
                keepsake: BookKeepsake(of: letter), day: palette == .night ? 0 : 1, foot: BookArt.roomSpots?.keepsakeFoot ?? 1, isSecond: isSecond
            )
                .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact)
            VStack(alignment: .leading, spacing: HXSpace.xxs) {
                Text(letter.name)
                    .font(AppFont.display(style: .body, weight: .medium))
                    .foregroundStyle(palette.text.color())
                Text(BookLetterDay.words(letter.date))
                    .font(AppFont.display(style: .footnote))
                    .foregroundStyle(palette.quiet.color())
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(palette.quiet.color())
        }
        .padding(.vertical, HXSpace.xs)
        .frame(maxWidth: .infinity, minHeight: HXSpace.row, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A sheet in the page's own light, with Done.
private struct BookLetterStack<Content: View>: View {
    var path: Binding<[String]> = .constant([])
    let palette: BookPalette
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: path) {
            content
                .background(palette.ground.color())
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { BookQuietButton(name: "Done", palette: palette) { dismiss() } }
                        .hxWithoutGlass()
                }
        }
        .tint(palette.question.color())
        .environment(\.bookPalette, palette)
        .environment(\.colorScheme, palette == .night ? .dark : .light)
        .presentationBackground(palette.ground.color())
    }
}

/// Why a letter can't be shown.
enum BookLetterFailure {
    /// The Mac didn't answer.
    case away
    /// The Mac has no such letter any more.
    case gone

    init(_ error: Error) {
        if case APIError.http(statusCode: 404, _) = error { self = .gone } else { self = .away }
    }

    var words: String {
        switch self {
        case .away: "This letter is on your Mac, which can’t be reached now."
        case .gone: "This letter isn’t there any more."
        }
    }
}

private struct BookLetterReading: View {
    let model: BookModel
    let date: String
    let palette: BookPalette
    @State private var letter: BookLetter?
    @State private var failure: BookLetterFailure?

    var body: some View {
        // This phone's own words show at once. The Mac's copy may hold a second letter of that day.
        let letter = letter ?? model.ownLetter(of: date)
        ScrollView {
            VStack(alignment: .leading, spacing: HXSpace.lg) {
                if let letter {
                    if let question = letter.question, !question.isBlank { BookAsk(question: question, palette: palette) }
                    Text(letter.text ?? "")
                        .bookHisWords()
                        .foregroundStyle(palette.text.color())
                        .fixedSize(horizontal: false, vertical: true)
                    BookOpeningChoice(opening: model.opening(ofLetterOf: date, read: letter), palette: palette) { opening in
                        Task { await model.choose(opening, forLetterOf: date) }
                    }
                    .padding(.top, HXSpace.sm)
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                } else if let failure {
                    BookPlainLine(text: failure.words, palette: palette)
                    if failure == .away { BookQuietButton(name: "Try again", palette: palette) { Task { await read() } } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, BookPageParts.gutter)
            .padding(.vertical, HXSpace.lg)
        }
        .bookCovered(on: .letter)
        .hxNavigationTitle(BookLetterDay.words(date), color: palette.text.color())
        .task { await read() }
    }

    private func read() async {
        failure = nil
        do { letter = try await model.readLetter(of: date) } catch {
            if !Task.isCancelled { failure = BookLetterFailure(error) }
        }
    }
}

/// On a letter elsewhere in the app: when she may open it, and the way to change that.
struct BookOpeningChip: View {
    let date: String
    let paper: HermexPaper
    @Environment(BookModel.self) private var book: BookModel?
    @Environment(\.colorScheme) private var colorScheme
    @State private var isOpen = false

    var body: some View {
        if let book, book.hasPages {
            Button { isOpen = true } label: {
                HXChip(paper: paper, symbol: "envelope", label: book.opening(ofLetterOf: date)?.words ?? "When can she open it?")
                    .frame(minHeight: HXSpace.rowCompact)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.capsule))
            .accessibilityHint("Changes when she can open this letter")
            .sheet(isPresented: $isOpen) {
                BookLetterSheet(model: book, date: date, palette: colorScheme == .dark ? .night : .room)
            }
        }
    }
}
