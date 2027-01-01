import SwiftUI

/// What the book's pages share around their own words.
enum BookPageParts {
    /// A page's side margin (DESIGN.md § Space).
    static let gutter: CGFloat = 26
}

extension View {
    /// His own words: New York at 18 pt (DESIGN.md § Who is speaking).
    func bookHisWords() -> some View { modifier(BookHisWords()) }
}

private struct BookHisWords: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 18

    func body(content: Content) -> some View { content.font(AppFont.serif(points: size)) }
}

/// Over a page's picture: the menu, the date and, where the page speaks of weather, the temperature. At large text
/// sizes the date goes under the menu button, where it has the whole width.
struct BookPageLabels: View {
    let words: BookDayWords
    var temperature: String?
    var top = BookPageTop()
    let openMenu: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HXSpace.sm) {
                menuButton
                dateLabel.fixedSize()
                Spacer(minLength: 0)
                degrees
            }
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                HStack(spacing: 0) {
                    menuButton
                    Spacer(minLength: HXSpace.sm)
                    degrees
                }
                dateLabel.fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, HXSpace.lg)
        .padding(.top, HXSpace.xs)
    }

    private var menuButton: some View {
        Button(action: openMenu) {
            BookPillSymbol(name: top.closes ? "xmark" : "line.3.horizontal")
        }
        .buttonStyle(.hxPress(.icon))
        .accessibilityLabel(top.closes ? "Close" : "Open menu")
        .accessibilitySortPriority(2)
    }

    /// VoiceOver reads the date and the weather now as one.
    private var dateLabel: some View {
        label(top.title ?? words.dateLine)
            .accessibilityLabel(top.title ?? (temperature == nil ? words.dateLine : words.spokenNow))
            .accessibilitySortPriority(5)
    }

    @ViewBuilder
    private var degrees: some View {
        if let more = top.more { more }
        if let temperature { label(temperature).fixedSize().accessibilityHidden(true) }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(AppFont.display(style: .subheadline))
            .padding(.horizontal, HXSpace.md)
            .padding(.vertical, HXSpace.xs)
            .bookPill()
    }
}

/// A round button's mark over a picture.
struct BookPillSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(AppFont.body(weight: .semibold))
            // The circle is a fixed size, so its mark stops growing with it.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact)
            .bookPill()
    }
}

/// A quiet choice: plain words beside or under the main action.
struct BookQuietButton: View {
    let name: String
    let palette: BookPalette
    /// Of two or more choices, this is the one he made.
    var isChosen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HXSpace.xs) {
                if isChosen { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(name)
            }
            .font(AppFont.display(style: .subheadline))
            .foregroundStyle(palette.question.color())
            .frame(minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Quiet choices in a row, or one under another where they don't fit.
struct BookQuietRow<Choices: View>: View {
    @ViewBuilder let choices: Choices

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: HXSpace.lg) { choices }
            VStack(spacing: 0) { choices }
        }
        .frame(maxWidth: .infinity)
    }
}

/// What a page offers beside a field while there are no words in it, or with no field. Only this follows the typing:
/// `content` is made here, so what it reads of the words is read here too.
struct BookWhileEmpty<Content: View>: View {
    let draft: BookModel.Draft?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if draft?.text.isBlank != false { VStack(spacing: 0) { content() } }
    }
}

extension View {
    /// Keeps its place on the page while it isn't shown, so that nothing moves under a thumb.
    func bookShown(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown)
    }

    /// Covers a private page's words while the app isn't in front: the app switcher, Control Center, a locked phone.
    /// Money does the same, but these come back by themselves.
    func bookCovered(on page: BookPageKind) -> some View { modifier(BookCover(isPrivate: page.isPrivate)) }
}

private struct BookCover: ViewModifier {
    let isPrivate: Bool
    @State private var isAway = false

    func body(content: Content) -> some View {
        content
            .opacity(isPrivate && isAway ? 0 : 1)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in isAway = true }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in isAway = false }
    }
}

/// Says that his words are still only on the phone, and why. Nothing once they are saved, or on their way.
struct BookUnsentNote: View {
    let saving: BookModel.Saving
    let palette: BookPalette

    var body: some View {
        if saving == .waiting || saving == .refused, let line = BookSavingWords.line(saving) {
            Text(line)
                .font(AppFont.display(style: .subheadline))
                .foregroundStyle(palette.quiet.color())
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The last row of a page that speaks of weather: how the morning goes, and whose weather it is and how old, or the
/// way to have some. Its height is kept while there is nothing to say, so weather arriving moves nothing.
struct BookPageFoot: View {
    /// Switches between the whole morning and one line.
    struct Choice {
        let name: String
        let choose: () -> Void
    }

    let weather: BookWeatherModel
    let now: Date
    let palette: BookPalette
    let isDay: Bool
    var choice: Choice?

    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .footnote) private var creditHeight: CGFloat = 13

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                choiceButton
                if choice != nil { Spacer(minLength: HXSpace.lg) }
                source
            }
            VStack(spacing: 0) {
                choiceButton
                source
            }
        }
        .frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact)
    }

    @ViewBuilder
    private var choiceButton: some View {
        if let choice { BookQuietButton(name: choice.name, palette: palette, action: choice.choose) }
    }

    @ViewBuilder
    private var source: some View {
        switch weather.state {
        case .none:
            if weather.needsPermission {
                BookQuietButton(name: "Show the weather here", palette: palette) { Task { await weather.allowLocation() } }
            }
        case .live:
            credit
        case .old(let forecast):
            let age = Text("From \(forecast.fetchedTime(now: now))")
                .font(AppFont.display(style: .footnote))
                .foregroundStyle(palette.quiet.color())
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HXSpace.md) {
                    age.fixedSize()
                    credit
                }
                VStack(spacing: 0) {
                    age.padding(.top, HXSpace.sm)
                    credit
                }
            }
        }
    }

    /// Apple's mark, and the way to its sources.
    private var credit: some View {
        let credit = weather.attribution
        return Button { openURL(credit.legalPageURL) } label: {
            let mark = AsyncImage(url: isDay ? credit.lightMarkURL : credit.darkMarkURL) { mark in
                mark.resizable().scaledToFit().frame(height: creditHeight)
            } placeholder: {
                Text(credit.serviceName)
            }
            let sources = Text("Data sources").underline()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: HXSpace.sm) {
                    mark
                    sources
                }
                VStack(spacing: HXSpace.xs) {
                    mark
                    sources
                }
            }
            .font(AppFont.display(style: .footnote))
            .foregroundStyle(palette.quiet.color())
            .frame(minHeight: HXSpace.rowCompact)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityLabel("\(credit.serviceName), data sources")
        .accessibilityAddTraits(.isLink)
    }
}
