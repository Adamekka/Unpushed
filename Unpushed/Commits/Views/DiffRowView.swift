//
//  DiffRowView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A line before the commit on the left and after it on the right.
///
/// Drawn as one picture. With a view for each number, sign and text, scrolling takes several times as long.
struct DiffRowView: View {
    private struct Side {
        let line: FileDiff.Line?
        let number: Int?
        let code: NSAttributedString
        let wraps: Bool
        let x: CGFloat
        let width: CGFloat

        var codeX: CGFloat {
            self.x + DiffRowView.numberWidth + DiffRowView.signWidth
        }

        /// A window can be narrower than what is around the code.
        var codeWidth: CGFloat {
            max(1, self.x + self.width - self.codeX - DiffRowView.trailingPadding)
        }
    }

    private static let font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)
    /// Wraps like SwiftUI, which keeps Korean words whole. The selectable text would otherwise not fit over the
    /// picture.
    private static let paragraphStyle: NSParagraphStyle = {
        let style: NSMutableParagraphStyle = .init()
        style.lineBreakStrategy = .standard
        return style
    }()

    private static let numberWidth: CGFloat = 40
    private static let signWidth: CGFloat = 18
    private static let trailingPadding: CGFloat = 8
    private static let verticalPadding: CGFloat = 1
    private static let dividerWidth: CGFloat = 1
    /// A longer line wraps anyway, because it can get wider than the 16,384 pixels a GPU draws at once.
    private static let longestUnwrappedLine: Int = 1000
    /// The same limit for the height of a picture. A line with 100,000 characters is taller.
    private static let tallestPicture: CGFloat = 4000

    let row: FileDiff.Row
    /// A new or deleted file has nothing to compare, so its lines get the whole width.
    let change: FileDiff.Change
    let colors: SyntaxColors?
    let wrapsLines: Bool
    let scroll: SidewaysScroll
    /// Only read to draw the picture again when it changes. The colors come from AppKit, which also knows about
    /// increased contrast.
    @Environment(\.colorScheme) private var colorScheme: ColorScheme
    @State private var isHovered: Bool = false
    /// Every selectable text is an AppKit view of its own, so a line only gets it once the pointer rests on it. It is
    /// kept, so the selection stays.
    @State private var isSelectable: Bool = false

    var body: some View {
        let sides: [Side] = self.sides
        let codeSizes: [CGSize] = sides.map { Self.size(of: $0.code, width: $0.wraps ? $0.codeWidth : .infinity) }
        // Both sides are as high as the one with more text.
        let codeHeight: CGFloat = codeSizes.map(\.height).max() ?? 0
        let size: CGSize = .init(width: self.scroll.pageWidth, height: codeHeight + 2 * Self.verticalPadding)
        let _: ColorScheme = self.colorScheme

        self.picture(size: size) { context in
            for side in sides {
                let frame: CGRect = .init(x: side.x, y: 0, width: side.width, height: size.height)
                self.drawBackground(of: side, in: frame, context: context)
                if frame.minX > 0 {
                    let divider: CGRect = .init(
                        x: frame.minX - Self.dividerWidth,
                        y: 0,
                        width: Self.dividerWidth,
                        height: size.height,
                    )
                    context.fill(Path(divider), with: .style(.separator))
                }
                Self.withAppKit(context) {
                    self.drawNumber(of: side, at: CGPoint(x: frame.minX, y: Self.verticalPadding))
                    if side.wraps, !self.isSelectable {
                        let place: CGRect = .init(
                            x: side.codeX,
                            y: Self.verticalPadding,
                            width: side.codeWidth,
                            height: codeHeight,
                        )
                        side.code.draw(with: place, options: .usesLineFragmentOrigin)
                    }
                }
            }
        }
        // VoiceOver skips a picture that is not an element of its own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: self.label))
        .accessibilityAddTraits(.isStaticText)
        .overlay(alignment: .topLeading) {
            if self.isSelectable || !sides.allSatisfy(\.wraps) {
                ZStack(alignment: .topLeading) {
                    ForEach(sides.indices, id: \.self) { index in
                        let side: Side = sides[index]
                        if self.isSelectable || !side.wraps {
                            self.code(of: side, size: codeSizes[index])
                                .padding(.leading, side.codeX)
                                .padding(.top, Self.verticalPadding)
                        }
                    }
                }
                // The label of the row has the same text.
                .accessibilityHidden(true)
            }
        }
        .onHover { isHovered in
            self.isHovered = isHovered
            if isHovered, !self.isSelectable {
                Task {
                    // While the user scrolls, every line passes below the pointer.
                    try? await Task.sleep(for: .milliseconds(100))
                    if self.isHovered {
                        self.isSelectable = true
                    }
                }
            }
        }
    }

    private var sides: [Side] {
        func old(width: CGFloat) -> Side {
            self.side(self.row.old, number: self.row.old?.oldNumber, colors: self.colors?.old, x: 0, width: width)
        }
        func new(x: CGFloat) -> Side {
            self.side(
                self.row.new,
                number: self.row.new?.newNumber,
                colors: self.colors?.new,
                x: x,
                width: self.scroll.pageWidth - x,
            )
        }

        switch self.change {
            case .added:
                return [new(x: 0)]

            case .copied, .modified, .renamed:
                // Half a point would blur the divider on a display that is not Retina.
                let oldWidth: CGFloat = ((self.scroll.pageWidth - Self.dividerWidth) / 2).rounded(.down)
                return [old(width: oldWidth), new(x: oldWidth + Self.dividerWidth)]

            case .deleted:
                return [old(width: self.scroll.pageWidth)]
        }
    }

    private func side(
        _ line: FileDiff.Line?,
        number: Int?,
        colors: [Int: [SyntaxToken]]?,
        x: CGFloat,
        width: CGFloat,
    )
        -> Side
    {
        let text: String = line?.text ?? ""
        let code: NSMutableAttributedString = .init()
        // An empty text has no height, which would hide blank lines.
        let tokens: [SyntaxToken] = text.isEmpty ? [] : number.flatMap { colors?[$0] } ?? []
        for token in tokens.isEmpty ? [SyntaxToken(text: text.isEmpty ? " " : text, kind: .plain)] : tokens {
            code.append(NSAttributedString(string: token.text, attributes: [
                .font: Self.font,
                .foregroundColor: Self.color(of: token.kind),
                .paragraphStyle: Self.paragraphStyle,
            ]))
        }
        return Side(
            line: line,
            number: number,
            code: code,
            wraps: self.wrapsLines || text.utf8.count > Self.longestUnwrappedLine,
            x: x,
            width: width,
        )
    }

    /// What VoiceOver reads instead of the picture.
    private var label: String {
        func label(_ line: FileDiff.Line) -> String {
            switch line.kind {
                case let .added(number):
                    "Added line \(number): \(line.text)"

                case let .context(_, number):
                    "Line \(number): \(line.text)"

                case let .removed(number):
                    "Removed line \(number): \(line.text)"
            }
        }

        // An unchanged line is the same on both sides.
        return [self.row.old, self.row.new].compactMap { $0.map(label) }.uniqued.joined(separator: "\n")
    }

    private static func size(of code: NSAttributedString, width: CGFloat) -> CGSize {
        let bounds: CGRect = code.boundingRect(
            with: CGSize(width: width, height: .infinity),
            options: .usesLineFragmentOrigin,
        )
        return CGSize(width: bounds.width.rounded(.up), height: bounds.height.rounded(.up))
    }

    // MARK: - Picture

    @ContentBuilder
    private func picture(size: CGSize, draw: @escaping (GraphicsContext) -> Void) -> some View {
        if size.height <= Self.tallestPicture {
            Image(size: size) { draw($0) }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(stride(from: 0, to: size.height, by: Self.tallestPicture)), id: \.self) { top in
                    Image(
                        size: CGSize(width: size.width, height: min(size.height - top, Self.tallestPicture)),
                    ) { context in
                        context.translateBy(x: 0, y: -top)
                        draw(context)
                    }
                }
            }
        }
    }

    /// AppKit draws text in a fraction of the time SwiftUI needs, and measures it the same way.
    private static func withAppKit(_ context: GraphicsContext, draw: () -> Void) {
        context.withCGContext { cgContext in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: true)
            // Colors such as the one of a label have no fixed value.
            NSApplication.shared.effectiveAppearance.performAsCurrentDrawingAppearance(draw)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func drawBackground(of side: Side, in frame: CGRect, context: GraphicsContext) {
        switch side.line?.kind {
            case .added, .removed:
                context.fill(Path(frame), with: .color(Self.color(of: side.line).opacity(0.13)))

            case .context:
                break

            case nil:
                context.fill(Path(frame), with: .style(.quaternary.opacity(0.3)))
        }
    }

    private func drawNumber(of side: Side, at position: CGPoint) {
        guard let line: FileDiff.Line = side.line, let number: Int = side.number else {
            return
        }

        let digits: NSAttributedString = .init(
            string: String(number),
            attributes: [.font: Self.font, .foregroundColor: NSColor.tertiaryLabelColor],
        )
        digits.draw(at: CGPoint(x: position.x + Self.numberWidth - digits.size().width, y: position.y))
        let sign: NSAttributedString = .init(
            string: Self.sign(of: line),
            attributes: [.font: Self.font, .foregroundColor: NSColor(Self.color(of: line))],
        )
        sign.draw(at: CGPoint(
            x: position.x + Self.numberWidth + (Self.signWidth - sign.size().width) / 2,
            y: position.y,
        ))
    }

    private static func sign(of line: FileDiff.Line) -> String {
        switch line.kind {
            case .added:
                "+"

            case .context:
                " "

            case .removed:
                "−"
        }
    }

    private static func color(of line: FileDiff.Line?) -> Color {
        switch line?.kind {
            case .added:
                .green

            case .context, nil:
                .clear

            case .removed:
                .red
        }
    }

    // MARK: - Code on top of the picture

    @ContentBuilder
    private func code(of side: Side, size: CGSize) -> some View {
        let text: some View = Text(AttributedString(side.code))
            .textSelection(.enabled)

        if side.wraps {
            text.frame(width: side.codeWidth, alignment: .leading)
        } else {
            SidewaysCode(scroll: self.scroll, codeWidth: size.width, width: side.codeWidth) {
                if self.isSelectable {
                    text.fixedSize()
                } else {
                    Image(size: size) { context in
                        Self.withAppKit(context) { side.code.draw(at: .zero) }
                    }
                }
            }
        }
    }

    /// The colors of Xcode's default themes.
    private static func color(of kind: SyntaxToken.Kind) -> NSColor {
        switch kind {
            case .attribute:
                NSColor(light: 0x643820, dark: 0xFD8F3F)

            case .comment:
                NSColor(light: 0x5D6C79, dark: 0x7F8C98)

            case .key:
                NSColor(light: 0x0F68A0, dark: 0x41A1C0)

            case .keyword:
                NSColor(light: 0x9B2393, dark: 0xFF7AB2)

            case .number:
                NSColor(light: 0x1C00CF, dark: 0xD9C97C)

            case .plain:
                .labelColor

            case .string:
                NSColor(light: 0xC41A16, dark: 0xFF8170)

            case .type:
                NSColor(light: 0x3900A0, dark: 0xDABAFF)
        }
    }
}
