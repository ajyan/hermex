import SwiftUI

enum AppFont {
    static func body(weight: Font.Weight? = nil) -> Font {
        system(.body, weight: weight)
    }

    static func subheadline(weight: Font.Weight? = nil) -> Font {
        system(.subheadline, weight: weight)
    }

    static func callout(weight: Font.Weight? = nil) -> Font {
        system(.callout, weight: weight)
    }

    static func footnote(weight: Font.Weight? = nil) -> Font {
        system(.footnote, weight: weight)
    }

    static func caption(weight: Font.Weight? = nil) -> Font {
        system(.caption, weight: weight)
    }

    static func caption2(weight: Font.Weight? = nil) -> Font {
        system(.caption2, weight: weight)
    }

    static func headline(weight: Font.Weight? = nil) -> Font {
        system(.headline, weight: weight)
    }

    static func title(weight: Font.Weight? = nil) -> Font {
        system(.title, weight: weight)
    }

    static func title2(weight: Font.Weight? = nil) -> Font {
        system(.title2, weight: weight)
    }

    static func title3(weight: Font.Weight? = nil) -> Font {
        system(.title3, weight: weight)
    }

    /// SF Pro Rounded, the display voice (DESIGN.md § Type): screen titles, card headlines,
    /// reply headings. Body text stays SF Pro.
    static func display(style: Font.TextStyle = .title3, weight: Font.Weight = .semibold) -> Font {
        system(style, design: .rounded, weight: weight)
    }

    /// New York, only for quoted words a person saved (book highlights, quotes, past journal entries).
    static func serif(style: Font.TextStyle = .body, weight: Font.Weight? = nil) -> Font {
        system(style, design: .serif, weight: weight)
    }

    /// New York at a size of its own, for his words in the book. Pass a `ScaledMetric`, so it follows Dynamic Type.
    static func serif(points: CGFloat) -> Font { .system(size: points, design: .serif) } // design-drift: allow scaled by the caller, 18 pt in DESIGN.md § Who is speaking

    /// SF Pro Rounded at a size of its own, for the book's question. Pass a `ScaledMetric`, so it follows Dynamic Type.
    static func display(points: CGFloat, weight: Font.Weight) -> Font { .system(size: points, weight: weight, design: .rounded) } // design-drift: allow scaled by the caller, 19 pt in DESIGN.md § Who is speaking

    /// Saved words set as a block: serif with loose leading.
    static let quote: Font = serif().leading(.loose)

    static func mono(style: Font.TextStyle = .body, weight: Font.Weight? = nil) -> Font {
        system(style, design: .monospaced, weight: weight)
    }

    private static func system(
        _ style: Font.TextStyle,
        design: Font.Design = .default,
        weight: Font.Weight? = nil
    ) -> Font {
        .system(style, design: design, weight: weight)
    }
}
