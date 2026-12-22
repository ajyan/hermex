import SwiftUI

/// One morning of an AI week's lesson (wire `lesson`, vault `tools/lessons.py`): which part of the topic it is, and
/// its visual, a clip or a picture that grows a step at a time. It asks nothing.
struct DeckLesson: Decodable, Equatable {
    /// "Agent memory".
    let topic: String?
    /// This part, from 1, and how many the topic has.
    let part: Int
    let of: Int
    let clip: LessonClip?
    let picture: LessonPicture?
    /// Empty when there is no picture to step through.
    let steps: [LessonStep]
    /// How Atlas itself does it, in a line.
    let here: String?

    private enum CodingKeys: String, CodingKey { case topic, part, of, clip, picture, steps, here }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        topic = try? c.decodeIfPresent(String.self, forKey: .topic)
        part = max((try? c.decodeIfPresent(Int.self, forKey: .part)) ?? 1, 1)
        of = min(max((try? c.decodeIfPresent(Int.self, forKey: .of)) ?? 1, part), 14)
        clip = try? c.decodeIfPresent(LessonClip.self, forKey: .clip)
        let picture = try? c.decodeIfPresent(LessonPicture.self, forKey: .picture)
        self.picture = picture
        steps = picture == nil ? [] : ((try? c.decodeIfPresent([Lossy<LessonStep>].self, forKey: .steps)) ?? []).compactMap(\.value)
        here = try? c.decodeIfPresent(String.self, forKey: .here)
    }
}

/// A stretch of a YouTube video, played from `start` to `end` (seconds) by YouTube's own player.
struct LessonClip: Decodable, Equatable {
    let video: String
    let start: Int
    let end: Int
    let title: String?
    let channel: String?
    /// What to look for while it plays.
    let watch: String?

    private enum CodingKeys: String, CodingKey { case video, start, end, title, channel, watch }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        video = try c.decode(String.self, forKey: .video)
        start = try c.decode(Int.self, forKey: .start)
        end = try c.decode(Int.self, forKey: .end)
        guard Self.isVideoID(video), start >= 0, end > start else {
            throw DecodingError.dataCorruptedError(forKey: .video, in: c, debugDescription: "not a clip")
        }
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        channel = try? c.decodeIfPresent(String.self, forKey: .channel)
        watch = try? c.decodeIfPresent(String.self, forKey: .watch)
    }

    /// Eleven letters, digits, hyphens and underscores, so an id can't add to the address it goes in.
    static func isVideoID(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// The player's page, which starts and stops itself at the clip's ends.
    var playerURL: URL? {
        URL(string: "https://www.youtube.com/embed/\(video)?start=\(start)&end=\(end)&autoplay=1&playsinline=1&rel=0")
    }

    /// The same moment in the YouTube app, or on its site without the app.
    var watchURL: URL? { URL(string: "https://www.youtube.com/watch?v=\(video)&t=\(start)s") }
    var posterURL: URL? { URL(string: "https://i.ytimg.com/vi/\(video)/hqdefault.jpg") }

    /// "2 min", never less than one.
    var length: String { "\(max(1, Int((Double(end - start) / 60).rounded()))) min" }
}

/// A picture's boxes, on a grid three columns wide, and the arrows between them.
struct LessonPicture: Decodable, Equatable {
    struct Node: Decodable, Equatable, Identifiable {
        let id: String
        let label: String
        let note: String?
        let row: Int
        let col: Int
        let span: Int

        private enum CodingKeys: String, CodingKey { case id, label, note, row, col, span }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            label = try c.decode(String.self, forKey: .label)
            note = try? c.decodeIfPresent(String.self, forKey: .note)
            row = min(max((try? c.decodeIfPresent(Int.self, forKey: .row)) ?? 0, 0), 3)
            col = min(max((try? c.decodeIfPresent(Int.self, forKey: .col)) ?? 0, 0), LessonPicture.columns - 1)
            span = min(max((try? c.decodeIfPresent(Int.self, forKey: .span)) ?? 1, 1), LessonPicture.columns - col)
        }
    }

    struct Edge: Equatable, Hashable {
        let from: String
        let to: String
    }

    static let columns = 3

    let nodes: [Node]
    let edges: [Edge]
    var rows: Int { (nodes.map(\.row).max() ?? 0) + 1 }

    private enum CodingKeys: String, CodingKey { case nodes, edges }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let nodes = try c.decode([Lossy<Node>].self, forKey: .nodes).compactMap(\.value)
        guard !nodes.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .nodes, in: c, debugDescription: "no boxes")
        }
        self.nodes = nodes
        let ids = Set(nodes.map(\.id))
        edges = ((try? c.decodeIfPresent([[String]].self, forKey: .edges)) ?? [])
            .filter { $0.count == 2 && $0[0] != $0[1] && ids.isSuperset(of: $0) }
            .map { Edge(from: $0[0], to: $0[1]) }
    }

    func node(_ id: String) -> Node? { nodes.first { $0.id == id } }
}

/// One step of a picture: the boxes on it so far, the ones it is about, and what it says.
struct LessonStep: Decodable, Equatable {
    let title: String
    let text: String
    let show: [String]
    let focus: [String]

    private enum CodingKeys: String, CodingKey { case title, text, show, focus }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        text = try c.decode(String.self, forKey: .text)
        show = (try? c.decodeIfPresent([String].self, forKey: .show)) ?? []
        focus = (try? c.decodeIfPresent([String].self, forKey: .focus)) ?? []
    }
}

/// A lesson's morning: its topic and place in the week, the idea as a sentence, the clip or the picture, and how
/// Atlas does it. The card's foot (`DeckLessonFoot`) walks the picture's steps, then turns to the next card.
struct DeckLessonCard: View {
    let card: DeckCard
    let lesson: DeckLesson
    let palette: DeckPalette
    /// Whether this is the card on top; a clip stops when it isn't.
    let isCurrent: Bool
    /// The picture's step on screen; the card's foot walks it (`DeckLessonFoot`).
    @Binding var step: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: HXSpace.sm) {
            DeckKindLabel(symbol: palette.symbol, text: lesson.topic ?? palette.name, ink: palette.secondaryInk)
            Spacer(minLength: 0)
            LessonParts(part: lesson.part, of: lesson.of, palette: palette)
        }
        if let title = card.title {
            Text(verbatim: title)
                .font(AppFont.display(style: .title2, weight: .bold))
                .foregroundStyle(palette.headline(for: title))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
                .accessibilityAddTraits(.isHeader)
        }
        if let body = card.body {
            Text(verbatim: body)
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, HXSpace.md)
        }
        if let clip = lesson.clip {
            LessonClipView(clip: clip, palette: palette, isCurrent: isCurrent).padding(.top, HXSpace.lg)
        } else if let picture = lesson.picture, !lesson.steps.isEmpty {
            LessonPictureView(picture: picture, step: lesson.steps[min(step, lesson.steps.count - 1)], palette: palette)
                .padding(.top, HXSpace.xl)
            words.padding(.top, HXSpace.lg)
            stepRow.padding(.top, HXSpace.sm)
        }
        if let here = lesson.here {
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                Text(verbatim: "In Atlas")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(palette.secondaryInk)
                Text(verbatim: here)
                    .font(AppFont.body())
                    .foregroundStyle(Color.hxTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(HXSpace.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            .accessibilityElement(children: .combine)
            .padding(.top, HXSpace.lg)
        }
    }

    /// The step's words, in the height of the longest step's so nothing below moves.
    private var words: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(lesson.steps.enumerated()), id: \.offset) { n, item in
                VStack(alignment: .leading, spacing: HXSpace.xs) {
                    Text(verbatim: item.title).font(AppFont.headline())
                    Text(verbatim: item.text)
                        .font(AppFont.body())
                        .foregroundStyle(Color.hxTextPrimary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(n == step ? 1 : 0)
                .accessibilityElement(children: .combine)
                .accessibilityHidden(n != step)
            }
        }
    }

    /// Where you are in the picture, with a way back.
    private var stepRow: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { step = max(step - 1, 0) }
                lesson.announce(step)
            } label: {
                Image(systemName: "chevron.left")
                    .font(AppFont.body(weight: .semibold))
                    .frame(width: HXSpace.rowCompact, height: HXSpace.rowCompact, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.icon))
            .opacity(step == 0 ? 0 : 1)
            .disabled(step == 0)
            .accessibilityLabel(Text(verbatim: "Previous step"))
            Spacer(minLength: 0)
            LessonParts(noun: "Step", part: step + 1, of: lesson.steps.count, palette: palette)
            Spacer(minLength: 0)
            // Balances the back button, so the pips sit in the middle.
            Color.clear.frame(width: HXSpace.rowCompact, height: 1)
        }
    }
}

extension DeckLesson {
    /// Says a step aloud: the button that moved the picture is far from its words.
    func announce(_ step: Int) {
        guard steps.indices.contains(step) else { return }
        AccessibilityNotification.Announcement("Step \(step + 1) of \(steps.count). \(steps[step].title). \(steps[step].text)").post()
    }
}

/// A lesson's button at the card's foot: the picture's next step, then the next card. Nothing when there is neither.
struct DeckLessonFoot: View {
    let lesson: DeckLesson
    @Binding var step: Int
    /// Turns to the next card; nil when there is none.
    let next: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func hasButton(_ lesson: DeckLesson, step: Int, next: (() -> Void)?) -> Bool {
        step < lesson.steps.count - 1 || next != nil
    }

    var body: some View {
        if step < lesson.steps.count - 1 {
            Button("Next step") {
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { step += 1 }
                lesson.announce(step)
            }
            .buttonStyle(.hxPrimary(.large))
        } else if let next {
            Button("Next", action: next)
                .buttonStyle(.hxPrimary(.large))
                .accessibilityHint(Text(verbatim: "Shows the next card"))
        }
    }
}

/// Where you are, as dots filled through this one: the week's parts, and a picture's steps.
struct LessonParts: View {
    var noun = "Part"
    let part: Int
    let of: Int
    let palette: DeckPalette

    var body: some View {
        if of > 1 {
            HStack(spacing: HXSpace.xs) {
                ForEach(1...of, id: \.self) { n in
                    Circle()
                        .fill(n <= part ? palette.ink : .clear)
                        .strokeBorder(n <= part ? .clear : palette.secondaryInk, lineWidth: 1)
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: "\(noun) \(part) of \(of)"))
        }
    }
}

/// The picture at one step: the boxes shown so far, the step's own filled, and the arrows between boxes that are
/// both there. A box keeps its place before it appears, so the picture only ever gains pieces.
struct LessonPictureView: View {
    let picture: LessonPicture
    let step: LessonStep
    let palette: DeckPalette

    @ScaledMetric(relativeTo: .footnote) private var boxHeight: CGFloat = 60
    @ScaledMetric(relativeTo: .caption) private var arrowGap: CGFloat = 34
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var height: CGFloat { CGFloat(picture.rows) * boxHeight + CGFloat(picture.rows - 1) * arrowGap }

    private var shown: [LessonPicture.Node] { picture.nodes.filter { step.show.contains($0.id) } }

    /// The picture in words: each box with its note, then what leads to what.
    static func spoken(_ picture: LessonPicture, step: LessonStep) -> String {
        let label = { (id: String) in picture.node(id)?.label ?? "" }
        let boxes = picture.nodes.filter { step.show.contains($0.id) }.map { [$0.label, $0.note].compactMap { $0 }.joined(separator: ", ") }
        let arrows = picture.edges.filter { step.show.contains($0.from) && step.show.contains($0.to) }
            .map { "\(label($0.from)) leads to \(label($0.to))" }
        return "Picture. " + (boxes + arrows).joined(separator: ". ")
    }

    var body: some View {
        Group {
            // A third of the card can't hold the largest text, so there the boxes stack in order.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: HXSpace.sm) { ForEach(shown) { box($0).frame(minHeight: boxHeight) } }
            } else { grid }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: Self.spoken(picture, step: step)))
    }

    private var grid: some View {
        GeometryReader { geometry in
            let layout = LessonLayout(width: geometry.size.width, boxHeight: boxHeight, rowGap: arrowGap)
            ZStack(alignment: .topLeading) {
                ForEach(picture.edges, id: \.self) { edge in
                    if let from = picture.node(edge.from), let to = picture.node(edge.to) {
                        LessonArrow(line: layout.line(from: from, to: to))
                            .stroke(palette.secondaryInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .opacity(step.show.contains(edge.from) && step.show.contains(edge.to) ? 1 : 0)
                    }
                }
                ForEach(picture.nodes) { node in
                    let frame = layout.frame(node)
                    box(node)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                        .opacity(step.show.contains(node.id) ? 1 : 0)
                }
            }
        }
        .frame(height: height)
    }

    private func box(_ node: LessonPicture.Node) -> some View {
        let isFocus = step.focus.contains(node.id)
        let shape = RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
        return VStack(spacing: HXSpace.xxs) {
            Text(verbatim: node.label)
                .font(AppFont.footnote(weight: .semibold))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            if let note = node.note {
                Text(verbatim: note)
                    .font(AppFont.caption())
                    .foregroundStyle(isFocus ? palette.colors.onGlow : palette.secondaryInk)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            }
        }
        .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
        .multilineTextAlignment(.center)
        .padding(.horizontal, HXSpace.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(isFocus ? palette.colors.onGlow : palette.ink)
        .background(isFocus ? palette.colors.glow : palette.colors.wash, in: shape)
        .overlay(shape.strokeBorder(isFocus ? .clear : palette.colors.edge, lineWidth: 1))
    }
}

/// Where a picture's boxes and arrows go in a given width.
struct LessonLayout {
    let width: CGFloat
    let boxHeight: CGFloat
    let rowGap: CGFloat
    static let columnGap: CGFloat = 26

    private var column: CGFloat {
        max(0, (width - Self.columnGap * CGFloat(LessonPicture.columns - 1)) / CGFloat(LessonPicture.columns))
    }

    func frame(_ node: LessonPicture.Node) -> CGRect {
        CGRect(x: CGFloat(node.col) * (column + Self.columnGap), y: CGFloat(node.row) * (boxHeight + rowGap),
               width: CGFloat(node.span) * column + CGFloat(node.span - 1) * Self.columnGap, height: boxHeight)
    }

    /// An arrow's two ends, just off the boxes: straight across between boxes side by side, straight up or down
    /// between boxes in different rows (over the narrower one).
    func line(from: LessonPicture.Node, to: LessonPicture.Node) -> (CGPoint, CGPoint) {
        let a = frame(from), b = frame(to), off: CGFloat = 4
        if from.row == to.row {
            return a.minX < b.minX
                ? (CGPoint(x: a.maxX + off, y: a.midY), CGPoint(x: b.minX - off, y: b.midY))
                : (CGPoint(x: a.minX - off, y: a.midY), CGPoint(x: b.maxX + off, y: b.midY))
        }
        let down = a.minY < b.minY
        let x = a.width <= b.width ? a.midX : b.midX
        let end = a.width == b.width ? b.midX : x
        return (CGPoint(x: x, y: down ? a.maxY + off : a.minY - off), CGPoint(x: end, y: down ? b.minY - off : b.maxY + off))
    }
}

/// A line with an open arrowhead at its end.
private struct LessonArrow: Shape {
    let line: (CGPoint, CGPoint)

    func path(in rect: CGRect) -> Path {
        let (start, end) = line
        let angle = atan2(end.y - start.y, end.x - start.x)
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        for turn in [CGFloat.pi * 0.8, -CGFloat.pi * 0.8] {
            path.move(to: end)
            path.addLine(to: CGPoint(x: end.x + 6 * cos(angle + turn), y: end.y + 6 * sin(angle + turn)))
        }
        return path
    }
}
