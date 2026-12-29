//
//  FileTitleView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit

/// The title of the file the user reads, at the top of the window. All other titles are drawn as a part of the diff,
/// which also handles the clicks on this one.
final class FileTitleView: NSView {
    // Making a symbol takes longer than drawing the rest of the title.
    private static let expandedArrow: NSImage = FileTitleView.arrow("chevron.down")
    private static let collapsedArrow: NSImage = FileTitleView.arrow("chevron.right")

    private(set) var file: (index: Int, diff: FileDiff)? = nil
    private var isExpanded: Bool = true

    override var isFlipped: Bool {
        true
    }

    func show(_ index: Int, of files: [FileDiff], isExpanded: Bool) {
        if index != self.file?.index || isExpanded != self.isExpanded || files[index] != self.file?.diff {
            self.file = (index, files[index])
            self.isExpanded = isExpanded
            self.needsDisplay = true
        }
    }

    override func setFrameSize(_ size: NSSize) {
        if size != self.frame.size {
            self.needsDisplay = true
        }
        super.setFrameSize(size)
    }

    override func draw(_: NSRect) {
        if let file: FileDiff = self.file?.diff {
            Self.draw(file, isExpanded: self.isExpanded, in: self.bounds)
        }
    }

    /// VoiceOver finds the title in the diff.
    override func isAccessibilityElement() -> Bool {
        false
    }

    // MARK: - Drawing

    static func draw(_ file: FileDiff, isExpanded: Bool, in frame: NSRect) {
        NSColor.separatorColor.setFill()
        for y in [frame.minY, frame.maxY - 1] {
            NSRect(x: frame.minX, y: y, width: frame.width, height: 1).fill(using: .sourceOver)
        }

        let arrow: NSImage = isExpanded ? self.expandedArrow : self.collapsedArrow
        arrow.draw(in: NSRect(
            x: frame.minX + 20 - arrow.size.width / 2,
            y: frame.midY - arrow.size.height / 2,
            width: arrow.size.width,
            height: arrow.size.height,
        ))

        func text(_ text: String, _ color: NSColor, _ font: NSFont) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: self.truncated(.byTruncatingMiddle),
            ])
        }
        let digits: NSFont = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        var right: CGFloat = frame.maxX - 16
        for (count, color) in [
            ("−\(file.removedCount)", NSColor.systemRed),
            ("+\(file.addedCount)", NSColor.systemGreen),
        ] {
            let count: NSAttributedString = text(count, color, digits)
            right -= count.size().width.rounded(.up)
            count.draw(at: NSPoint(x: right, y: frame.minY + 8))
            right -= 6
        }

        var left: CGFloat = frame.minX + 32
        let parts: [NSAttributedString] = [text(file.path, .labelColor, .systemFont(ofSize: 12, weight: .medium))]
            + file.notes.map { text($0, .secondaryLabelColor, .systemFont(ofSize: 12)) }
        let widths: [CGFloat] = self.fit(
            parts.map { $0.size().width.rounded(.up) },
            into: right - left - CGFloat(parts.count) * 8,
        )
        for (part, width) in zip(parts, widths) {
            part.draw(in: NSRect(x: left, y: frame.minY + 8, width: width, height: 15))
            left += width + 8
        }
    }

    /// Shortens the widest parts first, like SwiftUI. A long path would otherwise hide what happened to its file.
    static func fit(_ widths: [CGFloat], into space: CGFloat) -> [CGFloat] {
        var widths: [CGFloat] = widths
        var space: CGFloat = max(0, space)
        for (index, part) in widths.indices.sorted(by: { widths[$0] < widths[$1] }).enumerated() {
            widths[part] = min(widths[part], (space / CGFloat(widths.count - index)).rounded(.down))
            space -= widths[part]
        }
        return widths
    }

    private static func arrow(_ name: String) -> NSImage {
        let configuration: NSImage.SymbolConfiguration = .init(pointSize: 10, weight: .semibold)
            // A palette would apply the transparency of the color twice.
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: .secondaryLabelColor))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(configuration)!
    }

    static func truncated(_ mode: NSLineBreakMode) -> NSParagraphStyle {
        let style: NSMutableParagraphStyle = .init()
        style.lineBreakMode = mode
        return style
    }
}
