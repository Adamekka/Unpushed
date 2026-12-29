//
//  DiffDocumentView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The scrolled page of a commit: its header and below it the diff.
///
/// The whole diff is one view that draws only the rows that come on screen. With a SwiftUI view for each row, a fast
/// scroll took up to 40 milliseconds per frame, because SwiftUI adds, measures and removes every row it passes.
final class DiffDocumentView: NSView, NSMenuItemValidation {
    /// Generated files, such as lockfiles and project files, start collapsed.
    private static let largestExpandedDiff: Int = 1000

    let header: NSHostingView<AnyView> = .init(rootView: AnyView(EmptyView()))
    private let stickyTitle: FileTitleView = .init()
    /// Only SwiftUI and a few views of AppKit can fill something with the color of the window, which macOS tints with
    /// the wallpaper.
    private let stickyBackground: NSHostingView<AnyView> = .init(rootView: AnyView(
        Rectangle().fill(.background).ignoresSafeArea(),
    ))
    private var colors: [FileDiff.ID: SyntaxColors] = [:]
    private var collapsed: Set<FileDiff.ID> = []
    private var wrapsLines: Bool = true
    private(set) var page: DiffLayout = .init(files: [], collapsed: [], pageWidth: 0, wrapsLines: true)
    private(set) var selection: DiffSelection? = nil {
        didSet {
            if self.selection != oldValue {
                // Not only the visible part, because AppKit keeps what it has drawn around it.
                self.needsDisplay = true
            }
        }
    }

    /// The row where the mouse button went down, while it is down.
    private var pressedRow: Int? = nil
    private var lastDrag: NSEvent? = nil
    private var dragTimer: Timer? = nil
    /// VoiceOver asks for them again and again. `nil` after the rows changed.
    private var rowElements: [DiffRowElement]? = nil

    private(set) var headerHeight: CGFloat = 0

    override var isFlipped: Bool {
        true
    }

    /// Copy reaches only the view that has the keyboard.
    override var acceptsFirstResponder: Bool {
        true
    }

    override func becomeFirstResponder() -> Bool {
        self.keyboardDidMove()
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        self.keyboardDidMove()
        return super.resignFirstResponder()
    }

    init(in scrollView: NSScrollView) {
        super.init(frame: .zero)
        self.setAccessibilityElement(true)
        self.setAccessibilityRole(.group)
        // The page is below the toolbar at first. Its parts would otherwise move away from the toolbar while they are
        // scrolled under it.
        self.header.safeAreaRegions = []
        self.header.sizingOptions = []
        self.addSubview(self.header)
        self.stickyTitle.autoresizingMask = [.width, .height]
        self.stickyBackground.addSubview(self.stickyTitle)
        self.addSubview(self.stickyBackground)
        self.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self,
        ))

        scrollView.documentView = self
        let clipView: NSClipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        clipView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.didScroll),
            name: NSView.boundsDidChangeNotification,
            object: clipView,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.didResize),
            name: NSView.frameDidChangeNotification,
            object: clipView,
        )
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(self.keyboardDidMove),
                name: name,
                object: nil,
            )
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("The view is only made in code.")
    }

    // MARK: - Content

    func show(_ files: [FileDiff], colors: [FileDiff.ID: SyntaxColors], wrapsLines: Bool) {
        if files != self.page.files {
            self.colors = colors
            self.wrapsLines = wrapsLines
            self.collapsed = Set(files.filter { $0.addedCount + $0.removedCount > Self.largestExpandedDiff }.map(\.id))
            self.showRows(of: files)
        } else if wrapsLines != self.wrapsLines {
            self.wrapsLines = wrapsLines
            self.place()
        }
    }

    func setHeaderHeight(_ height: CGFloat) {
        self.keepTopLine { self.headerHeight = height }
    }

    func toggle(_ file: Int) {
        self.collapsed.formSymmetricDifference([self.page.files[file].id])
        self.showRows(of: self.page.files)
        // The title was above its place when the user had scrolled into the file.
        let top: CGFloat = self.headerHeight + self.page.tops[self.page.titles[file]]
        if self.visibleTop > top {
            self.scroll(toTop: top)
        }
    }

    private func showRows(of files: [FileDiff]) {
        self.selection = nil
        self.pressedRow = nil
        for element in self.rowElements ?? [] {
            element.document = nil
        }
        self.rowElements = nil
        self.page = DiffLayout(
            files: files,
            collapsed: self.collapsed,
            pageWidth: self.page.pageWidth,
            wrapsLines: self.wrapsLines,
        )
        self.updateSize()
        self.scroll(toTop: self.visibleTop)
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    // MARK: - Place

    private var clipView: NSClipView? {
        self.enclosingScrollView?.contentView
    }

    /// The first place below the toolbar.
    private var visibleTop: CGFloat {
        self.clipView.map { $0.bounds.minY + $0.contentInsets.top } ?? 0
    }

    /// Everything but the code stays in place when the user scrolls sideways.
    private var pageX: CGFloat {
        min(max(0, self.clipView?.bounds.minX ?? 0), self.page.overflow)
    }

    private func place() {
        guard let width: CGFloat = self.clipView?.bounds.width, width > 0 else {
            return
        }

        self.keepTopLine { self.page.place(pageWidth: width, wrapsLines: self.wrapsLines) }
    }

    /// The user keeps reading the same line when what is above it changes its height.
    private func keepTopLine(_ change: () -> Void) {
        // The pinned title covers the line at the top of the window.
        let coveredHeight: CGFloat = self.stickyBackground.isHidden ? 0 : DiffLayout.titleHeight
        let top: CGFloat = self.visibleTop + coveredHeight - self.headerHeight
        let anchor: Int? = top > 0 ? self.page.row(at: top) : nil
        func height(ofRow row: Int) -> CGFloat {
            self.page.tops[row + 1] - self.page.tops[row]
        }
        // A line that wraps can be scrolled out in part.
        let hiddenPart: CGFloat = anchor.map { (top - self.page.tops[$0]) / height(ofRow: $0) } ?? 0

        change()
        self.updateSize()
        if let anchor {
            // Rounded down, so that a part of the line stays visible.
            let distance: CGFloat = (hiddenPart * height(ofRow: anchor)).rounded(.down)
            self.scroll(toTop: self.headerHeight + self.page.tops[anchor] + distance - coveredHeight)
        } else {
            self.scroll(toTop: self.visibleTop)
        }
    }

    private func updateSize() {
        self.setFrameSize(NSSize(
            width: self.page.pageWidth + self.page.overflow,
            height: self.headerHeight + self.page.height,
        ))
        self.needsDisplay = true
    }

    func scrollToVisible(row: Int) {
        // Not directly at the top, where the pinned title would cover it.
        self.scrollToVisible(self.frame(ofRow: row).insetBy(dx: 0, dy: -DiffLayout.titleHeight))
    }

    private func scroll(toTop top: CGFloat) {
        guard let clipView: NSClipView = self.clipView else {
            return
        }

        // The page can have become smaller than the place it was scrolled to.
        clipView.scroll(
            to: clipView.constrainBoundsRect(NSRect(
                origin: NSPoint(x: self.pageX, y: top - clipView.contentInsets.top),
                size: clipView.bounds.size,
            ))
            .origin,
        )
        self.enclosingScrollView?.reflectScrolledClipView(clipView)
        self.placePinnedViews()
    }

    private func placePinnedViews() {
        self.header.frame = NSRect(x: self.pageX, y: 0, width: self.page.pageWidth, height: self.headerHeight)

        let top: CGFloat = self.visibleTop - self.headerHeight
        guard top > 0, let row: Int = self.page.row(at: top) else {
            self.stickyBackground.isHidden = true
            return
        }

        let file: Int = self.page.rows[row].file
        // The title of the next file pushes it away.
        let end: CGFloat = file + 1 < self.page.files.count
            ? self.page.tops[self.page.titles[file + 1]]
            : self.page.height
        self.stickyBackground.isHidden = false
        self.stickyTitle.show(file, of: self.page.files, isExpanded: self.isExpanded(file))
        self.stickyBackground.frame = NSRect(
            x: self.pageX,
            y: self.visibleTop + min(0, end - top - DiffLayout.titleHeight),
            width: self.page.pageWidth,
            height: DiffLayout.titleHeight,
        )
    }

    private func isExpanded(_ file: Int) -> Bool {
        !self.collapsed.contains(self.page.files[file].id)
    }

    @objc
    private func didScroll() {
        if self.header.frame.minX != self.pageX {
            // Not only the visible part, because AppKit keeps what it has drawn around it.
            self.needsDisplay = true
        }
        self.placePinnedViews()
    }

    /// The selection is gray while Copy does not reach it.
    @objc
    private func keyboardDidMove() {
        if self.selection != nil {
            self.needsDisplay = true
        }
    }

    @objc
    private func didResize() {
        if self.clipView?.bounds.width != self.page.pageWidth {
            self.place()
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard
            let context: CGContext = NSGraphicsContext.current?.cgContext,
            let first: Int = self.page.row(at: dirtyRect.minY - self.headerHeight),
            let last: Int = self.page.row(at: dirtyRect.maxY - self.headerHeight) else
        {
            return
        }

        // Looking up a color for each word would take longer than drawing it.
        let syntaxColors: [SyntaxToken.Kind: CGColor] = .init(
            uniqueKeysWithValues: SyntaxToken.Kind.allCases.map { ($0, Self.color(of: $0).cgColor) },
        )
        for index in first ... last {
            let row: DiffLayout.Row = self.page.rows[index]
            let frame: NSRect = self.frame(ofRow: index)
            switch row.content {
                case let .hunk(text):
                    NSColor.labelColor.withAlphaComponent(0.04).setFill()
                    frame.fill(using: .sourceOver)
                    NSAttributedString(string: text, attributes: [
                        .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: FileTitleView.truncated(.byTruncatingTail),
                    ]).draw(in: frame.insetBy(dx: 16, dy: 4))

                case let .lines(lines):
                    // Core Text draws upwards, and the text AppKit drew above can have changed this.
                    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                    for side in self.page.sides(of: self.page.files[row.file]) {
                        self.draw(side, of: lines, row: index, in: frame, dirtyRect, syntaxColors, context)
                    }

                case let .note(text):
                    NSAttributedString(string: text, attributes: [
                        .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ]).draw(at: NSPoint(x: frame.minX + 16, y: frame.minY + 16))

                case .title:
                    FileTitleView.draw(self.page.files[row.file], isExpanded: self.isExpanded(row.file), in: frame)
            }
        }
    }

    private func frame(ofRow row: Int) -> NSRect {
        NSRect(
            x: self.pageX,
            y: self.headerHeight + self.page.tops[row],
            width: self.page.pageWidth,
            height: self.page.tops[row + 1] - self.page.tops[row],
        )
    }

    private func draw(
        _ side: DiffLayout.Side,
        of lines: FileDiff.Row,
        row: Int,
        in rowFrame: NSRect,
        _ dirtyRect: NSRect,
        _ syntaxColors: [SyntaxToken.Kind: CGColor],
        _ context: CGContext,
    ) {
        let frame: NSRect = .init(
            x: rowFrame.minX + side.x,
            y: rowFrame.minY,
            width: side.width,
            height: rowFrame.height,
        )
        if side.x > 0 {
            NSColor.separatorColor.setFill()
            NSRect(
                x: frame.minX - DiffLayout.dividerWidth,
                y: frame.minY,
                width: DiffLayout.dividerWidth,
                height: frame.height,
            ).fill(using: .sourceOver)
        }
        guard let line: FileDiff.Line = side.version.line(in: lines) else {
            NSColor.labelColor.withAlphaComponent(0.03).setFill()
            frame.fill(using: .sourceOver)
            return
        }

        func draw(_ text: String, _ color: NSColor, at x: CGFloat) {
            let line: CTLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: CodeText.font,
                .coreTextColor: color.cgColor,
            ]))
            context.textPosition = CGPoint(x: x, y: self.baseline(ofLine: 0, in: rowFrame))
            CTLineDraw(line, context)
        }

        let change: (sign: String, color: NSColor)? = switch line.kind {
            case .added:
                ("+", .systemGreen)

            case .context:
                nil

            case .removed:
                ("−", .systemRed)
        }
        if let change {
            change.color.withAlphaComponent(0.13).setFill()
            frame.fill(using: .sourceOver)
            draw(
                change.sign,
                change.color,
                at: frame.minX + DiffLayout.numberWidth + (DiffLayout.signWidth - CodeText.columnWidth) / 2,
            )
        }
        if let number: Int = side.version.number(of: line) {
            let digits: String = .init(number)
            draw(
                digits,
                .tertiaryLabelColor,
                at: frame.minX + DiffLayout.numberWidth - CGFloat(digits.count) * CodeText.columnWidth,
            )
        }

        // A line can fill many windows, for example in a file without line breaks.
        let ends: [Int] = self.page.lineEnds(ofRow: row, version: side.version, text: line.text)
        let codeTop: CGFloat = frame.minY + DiffLayout.linePadding
        let first: Int = max(0, Int((dirtyRect.minY - codeTop) / CodeText.lineHeight))
        let last: Int = min(ends.count - 1, Int((dirtyRect.maxY - codeTop) / CodeText.lineHeight))
        guard first <= last else {
            return
        }

        let start: Int = first == 0 ? 0 : ends[first - 1]
        let typesetter: CTTypesetter = CTTypesetterCreateWithAttributedString(self.code(
            of: line,
            file: self.page.rows[row].file,
            version: side.version,
            in: start ..< ends[last],
            syntaxColors,
        ))
        let selection: DiffSelection? = self.selection.flatMap { $0.version == side.version ? $0 : nil }
        let selected: Range<Int> = selection?.offsets(inRow: row, count: line.text.utf16.count) ?? 0 ..< 0
        let isSelectedToEnd: Bool = selection.map { $0.range.lowerBound.row <= row && row < $0.range.upperBound.row }
            ?? false
        let isWrapped: Bool = self.page.wraps(line.text)
        let codeX: CGFloat = isWrapped ? frame.minX - side.x + side.codeX : side.codeX
        if !isWrapped {
            context.saveGState()
            context.clip(to: CGRect(
                x: frame.minX - side.x + side.codeX,
                y: frame.minY,
                width: side.codeWidth,
                height: frame.height,
            ))
        }
        for index in first ... last {
            let range: Range<Int> = (index == 0 ? 0 : ends[index - 1]) ..< ends[index]
            let codeLine: CTLine = CTTypesetterCreateLine(
                typesetter,
                CFRange(location: range.lowerBound - start, length: range.count),
            )
            let shown: Range<Int> = selected.clamped(to: range)
            // The end of a line is a part of the selection too, which also shows selected empty lines.
            let isEndShown: Bool = isSelectedToEnd && index == ends.count - 1
            if !shown.isEmpty || isEndShown {
                // Spaces at the end of a wrapped line can reach into the other side.
                let end: CGFloat = side.codeX + side.codeWidth + frame.minX - side.x - codeX
                let left: CGFloat = min(end, CTLineGetOffsetForStringIndex(codeLine, shown.lowerBound - start, nil))
                let right: CGFloat = isEndShown
                    ? end
                    : min(end, CTLineGetOffsetForStringIndex(codeLine, shown.upperBound - start, nil))
                let hasKeyboard: Bool = self.window?.isKeyWindow == true && self.window?.firstResponder == self
                (hasKeyboard ? NSColor.selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor).setFill()
                // Text from right to left ends on the left.
                NSRect(
                    x: codeX + min(left, right),
                    y: codeTop + CGFloat(index) * CodeText.lineHeight,
                    width: abs(right - left),
                    height: CodeText.lineHeight,
                ).fill()
            }
            context.textPosition = CGPoint(x: codeX, y: self.baseline(ofLine: index, in: rowFrame))
            CTLineDraw(codeLine, context)
        }
        if !isWrapped {
            context.restoreGState()
        }
    }

    private func baseline(ofLine line: Int, in rowFrame: NSRect) -> CGFloat {
        rowFrame.minY + DiffLayout.linePadding + CGFloat(line) * CodeText.lineHeight + 12
    }

    private func code(
        of line: FileDiff.Line,
        file: Int,
        version: DiffLayout.Version,
        in range: Range<Int>,
        _ syntaxColors: [SyntaxToken.Kind: CGColor],
    )
        -> NSAttributedString
    {
        let colors: SyntaxColors? = self.colors[self.page.files[file].id]
        let lines: [Int: [SyntaxToken]]? = switch version {
            case .new:
                colors?.new

            case .old:
                colors?.old
        }
        let tokens: [SyntaxToken] = version.number(of: line).flatMap { lines?[$0] } ?? []
        let code: NSMutableAttributedString = .init()
        var start: Int = 0
        for token in tokens.isEmpty ? [SyntaxToken(text: line.text, kind: .plain)] : tokens {
            let end: Int = start + token.text.utf16.count
            let shown: Range<Int> = range.clamped(to: start ..< end)
            if !shown.isEmpty {
                code.append(NSAttributedString(
                    string: token.text.utf16Slice(shown.lowerBound - start ..< shown.upperBound - start),
                    attributes: [
                        .font: CodeText.font,
                        .paragraphStyle: CodeText.paragraphStyle,
                        .coreTextColor: syntaxColors[token.kind]!,
                    ],
                ))
            }
            start = end
        }
        return code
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

    // MARK: - Pointer

    private func row(at point: NSPoint) -> Int? {
        if
            !self.stickyBackground.isHidden, self.stickyBackground.frame.contains(point),
            let file: Int = self.stickyTitle.file?.index
        {
            return self.page.titles[file]
        }

        return self.page
            .row(at: point.y - self.headerHeight)
            .flatMap { self.frame(ofRow: $0).contains(point) ? $0 : nil }
    }

    /// The side of a line that has code at a place.
    private func side(at point: NSPoint) -> (row: Int, side: DiffLayout.Side)? {
        guard
            let row: Int = self.row(at: point),
            case let .lines(lines) = self.page.rows[row].content,
            let side: DiffLayout.Side = self.page.sides(of: self.page.files[self.page.rows[row].file]).last(where: {
                self.pageX + $0.x <= point.x
            }),
            side.version.line(in: lines) != nil else
        {
            return nil
        }

        return (row, side)
    }

    /// The place between two characters that is closest in the code of one side, or the start of the character there.
    private func position(
        at point: NSPoint,
        version: DiffLayout.Version,
        ofCharacter: Bool,
    )
        -> DiffSelection.Position?
    {
        guard let row: Int = self.page.row(at: point.y - self.headerHeight) else {
            return nil
        }

        guard
            case let .lines(lines) = self.page.rows[row].content,
            let text: String = version.line(in: lines)?.text,
            let side: DiffLayout.Side = self.page
                .sides(of: self.page.files[self.page.rows[row].file])
                .first(where: { $0.version == version }) else
        {
            return DiffSelection.Position(row: row, offset: 0)
        }

        let ends: [Int] = self.page.lineEnds(ofRow: row, version: version, text: text)
        let y: CGFloat = point.y - self.frame(ofRow: row).minY - DiffLayout.linePadding
        let line: Int = min(max(0, Int(y / CodeText.lineHeight)), ends.count - 1)
        let start: Int = line == 0 ? 0 : ends[line - 1]
        let codeLine: CTLine = CTTypesetterCreateLine(
            CTTypesetterCreateWithAttributedString(NSAttributedString(
                string: text,
                attributes: [.font: CodeText.font, .paragraphStyle: CodeText.paragraphStyle],
            )),
            CFRange(location: start, length: ends[line] - start),
        )
        let x: CGFloat = point.x - side.codeX - (self.page.wraps(text) ? self.pageX : 0)
        let offset: Int = min(max(start, CTLineGetStringIndexForPosition(codeLine, CGPoint(x: x, y: 0))), ends[line])
        if ofCharacter, offset > start {
            // On its second half, a character is before the closest place.
            let character: Int = text
                .rangeOfComposedCharacterSequence(at: text.utf16.index(text.startIndex, offsetBy: offset - 1))
                .lowerBound
                .utf16Offset(in: text)
            let edges: [CGFloat] = [character, offset].map { CTLineGetOffsetForStringIndex(codeLine, $0, nil) }.sorted()
            if edges[0] <= x, x < edges[1] {
                return DiffSelection.Position(row: row, offset: character)
            }
        }
        return DiffSelection.Position(row: row, offset: offset)
    }

    override func mouseDown(with event: NSEvent) {
        self.window?.makeFirstResponder(self)
        let point: NSPoint = self.convert(event.locationInWindow, from: nil)
        self.pressedRow = self.row(at: point)
        if
            event.modifierFlags.contains(.shift), self.side(at: point) != nil,
            let version: DiffLayout.Version = self.selection?.version,
            let position: DiffSelection.Position = self.position(at: point, version: version, ofCharacter: false)
        {
            self.selection?.extend(to: position)
        } else {
            self.select(at: point, clickCount: event.clickCount)
        }
    }

    private func select(at point: NSPoint, clickCount: Int) {
        self.selection = nil
        guard
            let (row, side) = self.side(at: point),
            let position: DiffSelection.Position = self.position(
                at: point,
                version: side.version,
                ofCharacter: clickCount == 2,
            ),
            case let .lines(lines) = self.page.rows[row].content,
            let text: String = side.version.line(in: lines)?.text else
        {
            return
        }

        let range: Range<Int>
        switch clickCount {
            case 1:
                range = position.offset ..< position.offset

            case 2 where position.offset < text.utf16.count:
                let word: NSRange = NSAttributedString(string: text).doubleClick(at: position.offset)
                range = word.lowerBound ..< word.upperBound

            default:
                range = 0 ..< text.utf16.count
        }
        self.selection = DiffSelection(
            version: side.version,
            origin: DiffSelection.Position(row: row, offset: range.lowerBound)
                ..< DiffSelection.Position(row: row, offset: range.upperBound),
        )
    }

    override func mouseDragged(with event: NSEvent) {
        // The header can pass on a drag without the click before it. Nothing would then end the scrolling.
        guard self.pressedRow != nil, self.selection != nil else {
            return
        }

        self.lastDrag = event
        self.extendSelection()
        // Scrolls on while the pointer rests outside of the window.
        self.dragTimer = self.dragTimer ?? .scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] timer in
            guard let self else {
                // Another commit was opened during the drag.
                timer.invalidate()
                return
            }

            MainActor.assumeIsolated { self.extendSelection() }
        }
    }

    private func extendSelection() {
        guard let event: NSEvent = self.lastDrag, let selection: DiffSelection = self.selection else {
            return
        }

        self.autoscroll(with: event)
        let point: NSPoint = self.convert(event.locationInWindow, from: nil)
        if
            let position: DiffSelection.Position = self.position(
                at: point,
                version: selection.version,
                ofCharacter: false,
            )
        {
            self.selection?.extend(to: position)
        }
    }

    override func mouseUp(with event: NSEvent) {
        self.dragTimer?.invalidate()
        self.dragTimer = nil
        self.lastDrag = nil
        defer { self.pressedRow = nil }
        guard
            let row: Int = self.pressedRow, row == self.row(at: self.convert(event.locationInWindow, from: nil)),
            case .title = self.page.rows[row].content else
        {
            return
        }

        self.toggle(self.page.rows[row].file)
    }

    override func mouseMoved(with event: NSEvent) {
        let point: NSPoint = self.convert(event.locationInWindow, from: nil)
        if point.y >= self.visibleTop, self.side(at: point) != nil {
            NSCursor.iBeam.set()
        } else if point.y >= self.headerHeight {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with _: NSEvent) {
        NSCursor.arrow.set()
    }

    // MARK: - Copying

    /// `nil` also when only places without text are selected, for example next to an added line.
    private var selectedText: String? {
        self.selection.map { $0.text(in: self.page) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    @objc
    func copy(_: Any?) {
        guard let text: String = self.selectedText else {
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(self.copy(_:)) || self.selectedText != nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point: NSPoint = self.convert(event.locationInWindow, from: nil)
        // Like in every text view, a click outside of the selection selects a word.
        if
            let version: DiffLayout.Version = self.side(at: point)?.side.version,
            let position: DiffSelection.Position = self.position(at: point, version: version, ofCharacter: true),
            self.selection?.version != version || self.selection?.range.contains(position) != true
        {
            self.select(at: point, clickCount: 2)
        }
        guard self.selectedText != nil else {
            return nil
        }

        let menu: NSMenu = .init()
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(self.copy(_:)), keyEquivalent: "")
        return menu
    }

    // MARK: - VoiceOver

    override func accessibilityChildren() -> [Any]? {
        let elements: [DiffRowElement] = self.rowElements
            ?? self.page.rows.indices.map { DiffRowElement(row: $0, in: self) }
        self.rowElements = elements
        return [self.header] + elements
    }

    override nonisolated func accessibilityHitTest(_ point: NSPoint) -> Any? {
        // AppKit asks on the main thread, but does not say so to the compiler.
        nonisolated(unsafe) var element: Any? = nil
        MainActor.assumeIsolated {
            guard let window: NSWindow = self.window else {
                return
            }

            if let row: Int = self.row(at: self.convert(window.convertPoint(fromScreen: point), from: nil)) {
                _ = self.accessibilityChildren()
                element = self.rowElements?[row]
            }
        }
        return element ?? super.accessibilityHitTest(point)
    }

    func accessibilityFrame(ofRow row: Int) -> NSRect {
        NSAccessibility.screenRect(fromView: self, rect: self.frame(ofRow: row))
    }
}
