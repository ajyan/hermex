import SwiftUI

/// The colors of a page of the book (DESIGN.md § The book, Its colors). Night or day comes from the light in
/// the page's picture, never from the phone's appearance. Change the whole palette in one frame: a fade
/// between two of them passes through a moment when text and ground match.
struct BookPalette: Equatable {
    let ground, text, quiet: BookTint
    /// Atlas's question, and quiet choices in plain text.
    let question: BookTint
    /// The main action's capsule, and its words. The quieter one, while a page has no words of his yet, is the same capsule in
    /// `field` with its words in `action`.
    let action, onAction: BookTint
    let field: BookTint
    /// The weather marks in the hours strip.
    let cloud, sun, drop: BookTint
    /// The back of the page, seen as it turns.
    let leaf: BookTint

    /// - Parameter isIndoors: the page's picture is her room, whose floor runs into the ground whatever the season.
    init(light: BookLight, land: BookLand, isIndoors: Bool = false) {
        self = !light.isDay ? .night : isIndoors ? .room : .day(land)
    }

    static let night = BookPalette(
        ground: BookTint(28, 31, 69), text: BookTint(251, 239, 226), quiet: BookTint(205, 196, 222),
        question: BookTint(255, 217, 160), action: BookTint(255, 217, 160), onAction: BookTint(42, 28, 16),
        field: BookTint(44, 48, 96),
        cloud: BookTint(185, 180, 218), sun: BookTint(255, 210, 122), drop: BookTint(169, 208, 255),
        leaf: BookTint(216, 203, 208)
    )

    static func day(_ land: BookLand) -> BookPalette { day(on: paper(land)) }

    /// Under her room by day: the cream her floor fades into.
    static let room = day(on: BookTint(251, 239, 226))

    private static func day(on ground: BookTint) -> BookPalette {
        BookPalette(
            ground: ground, text: BookTint(38, 48, 74), quiet: BookTint(79, 88, 112),
            question: BookTint(122, 53, 32), action: BookTint(122, 53, 32), onAction: BookTint(255, 255, 255),
            field: BookTint(255, 255, 255),
            cloud: BookTint(118, 130, 160), sun: BookTint(184, 106, 10), drop: BookTint(47, 116, 184),
            leaf: BookTint(255, 251, 244)
        )
    }

    private static func paper(_ land: BookLand) -> BookTint {
        switch land {
        case .winterBare, .winterSnow: BookTint(246, 242, 238)
        case .spring: BookTint(241, 245, 228)
        case .summer: BookTint(237, 244, 220)
        case .autumn: BookTint(251, 240, 221)
        }
    }

    /// What a label over a picture sits on, at every hour.
    static let pill = BookTint(22, 24, 56), onPill = BookTint(255, 255, 255)
    static let pillOpacity = 0.78

    private init(
        ground: BookTint, text: BookTint, quiet: BookTint, question: BookTint, action: BookTint, onAction: BookTint,
        field: BookTint, cloud: BookTint, sun: BookTint, drop: BookTint, leaf: BookTint
    ) {
        (self.ground, self.text, self.quiet, self.question) = (ground, text, quiet, question)
        (self.action, self.onAction, self.field) = (action, onAction, field)
        (self.cloud, self.sun, self.drop, self.leaf) = (cloud, sun, drop, leaf)
    }
}

extension BookTint {
    /// How light it is to the eye, 0 to 1, as the contrast rules count it.
    var luminance: Double {
        func linear(_ value: Double) -> Double {
            let share = value / 255
            return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

extension EnvironmentValues {
    /// Set on a page of the book, so the shared buttons wear its colors.
    @Entry var bookPalette: BookPalette?
}

extension View {
    /// A label over a picture: white words on a dark pill.
    func bookPill() -> some View {
        foregroundStyle(BookPalette.onPill.color())
            .background(BookPalette.pill.color(BookPalette.pillOpacity), in: Capsule())
    }
}
