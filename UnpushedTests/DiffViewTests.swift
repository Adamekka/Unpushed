//
//  DiffViewTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit
import SwiftUI
import Testing

struct DiffViewTests {
    private let window: NSWindow
    private let scrollView: NSScrollView
    private let document: DiffDocumentView

    /// Two files with 200 changed lines each.
    init() async throws {
        let lines: [String] = (1 ... 200).map { "line \($0) with some words" }
        let patch: [String] = ["first", "second"].flatMap { name in
            ["diff --git a/\(name) b/\(name)", "@@ -1,200 +1,200 @@"] + lines.map { "-old \($0)" }
                + lines.map { "+new \($0)" }
        }
        let files: [FileDiff] = try DiffParser.parse(Data(patch.joined(separator: "\n").utf8))
        let host: NSHostingView = .init(rootView: DiffView(files: files, colors: [:], wrapsLines: true) {
            Text("Header").frame(height: 100)
        })
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 400),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: true,
        )
        self.window.isReleasedWhenClosed = false
        self.window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        func find(in view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        self.scrollView = try #require(find(in: host))
        self.document = try #require(self.scrollView.documentView as? DiffDocumentView)
    }

    @Test
    func `the page has the height of its header and all rows`() {
        #expect(self.document.headerHeight == 100)
        #expect(self.document.page.rows.count == 2 * 202)
        #expect(self.document.frame.height == 100 + self.document.page.height)
    }

    @Test
    func `selects the lines of one side`() throws {
        // Rows 0 and 1 are the title and the place of the change.
        try self.drag(fromRow: 2, column: 4, toRow: 4, column: 8, side: 1)
        #expect(self.document.selection?.text(in: self.document.page) == """
            line 1 with some words
            new line 2 with some words
            new line
            """)

        // Backwards, and on the other side.
        try self.drag(fromRow: 4, column: 8, toRow: 3, column: 4, side: 0)
        #expect(self.document.selection?.text(in: self.document.page) == "line 2 with some words\nold line")
    }

    @Test
    func `a double click selects a word and a third one the line`() throws {
        try self.click(row: 2, column: 5, side: 0, count: 2)
        #expect(self.document.selection?.text(in: self.document.page) == "line")
        // The second half of the last letter.
        try self.click(row: 2, column: 7.7, side: 0, count: 2)
        #expect(self.document.selection?.text(in: self.document.page) == "line")
        try self.click(row: 2, column: 5, side: 0, count: 3)
        #expect(self.document.selection?.text(in: self.document.page) == "old line 1 with some words")
        try self.click(row: 2, column: 5, side: 0, count: 1)
        #expect(self.document.selection?.text(in: self.document.page).isEmpty == true)
    }

    @Test
    func `a click with shift extends the selection`() throws {
        try self.click(row: 2, column: 4, side: 0, count: 1)
        try self.click(row: 3, column: 8, side: 0, count: 1, .shift)
        #expect(self.document.selection?.text(in: self.document.page) == "line 1 with some words\nold line")
        try self.click(row: 2, column: 8, side: 0, count: 1, .shift)
        #expect(self.document.selection?.text(in: self.document.page) == "line")
    }

    @Test
    func `only a selection can be copied`() throws {
        let copy: NSMenuItem = .init(title: "", action: #selector(DiffDocumentView.copy(_:)), keyEquivalent: "")
        #expect(!self.document.validateMenuItem(copy))
        try self.click(row: 2, column: 5, side: 0, count: 1)
        #expect(!self.document.validateMenuItem(copy))
        try self.click(row: 2, column: 5, side: 0, count: 2)
        #expect(self.document.validateMenuItem(copy))

        // From the end of a line to the empty place next to an added one.
        try self.document.show(
            DiffLayoutTests.files(removed: ["a"], added: ["a b", "c"]),
            colors: [:],
            wrapsLines: true,
        )
        try self.drag(fromRow: 2, column: 1, toRow: 3, column: 0, side: 0)
        #expect(self.document.selection?.range.isEmpty == false)
        #expect(!self.document.validateMenuItem(copy))
    }

    @Test
    func `a long path leaves space for what happened to its file`() {
        #expect(FileTitleView.fit([100, 50], into: 400) == [100, 50])
        // The path and its old name share what the short note leaves.
        #expect(FileTitleView.fit([500, 600, 60], into: 400) == [170, 170, 60])
        #expect(FileTitleView.fit([500, 60], into: 400) == [340, 60])
        #expect(FileTitleView.fit([500, 60], into: -10) == [0, 0])
    }

    @Test
    func `a right click keeps the selection it is in and otherwise selects a word`() throws {
        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 1, column: 5, side: 0)) == nil)

        try self.click(row: 2, column: 5, side: 0, count: 1)
        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 3, column: 5, side: 0)) != nil)
        #expect(self.document.selection?.text(in: self.document.page) == "line")
        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 3, column: 7.7, side: 0)) != nil)
        #expect(self.document.selection?.text(in: self.document.page) == "line")

        try self.click(row: 3, column: 5, side: 0, count: 3)
        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 3, column: 5, side: 0)) != nil)
        #expect(self.document.selection?.text(in: self.document.page) == "old line 2 with some words")

        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 3, column: 5, side: 1)) != nil)
        #expect(self.document.selection?.text(in: self.document.page) == "line")
    }

    @Test
    func `the pinned title closes its file and hides the code below it from the pointer`() throws {
        try self.click(row: 150, column: 5, side: 0, count: 1)
        self.scroll(to: 100 + self.document.page.tops[150])
        // The pinned title is above this row now.
        let press: NSEvent = try self.event(.leftMouseDown, row: 150, column: 5, side: 0)
        #expect(try self.document.menu(for: self.event(.rightMouseDown, row: 150, column: 5, side: 0)) == nil)

        // AppKit gives the click to the view on top.
        let host: NSView = try #require(self.window.contentView)
        let place: NSPoint = try #require(host.superview).convert(press.locationInWindow, from: nil)
        let title: NSView = try #require(host.hitTest(place))
        #expect(title.isDescendant(of: self.document) && title != self.document)
        title.mouseDown(with: press)
        try title.mouseDragged(with: self.event(.leftMouseDragged, row: 151, column: 5, side: 0))
        #expect(self.document.selection == nil)
        try title.mouseUp(with: self.event(.leftMouseUp, row: 150, column: 7, side: 0))
        #expect(self.document.page.rows.count == 1 + 202)
        #expect(self.scrollView.contentView.bounds.minY == 100)
    }

    @Test
    func `closing a file in the middle goes back to its title`() {
        self.scroll(to: 100 + self.document.page.tops[150])
        self.document.toggle(0)
        #expect(self.document.page.rows.count == 1 + 202)
        #expect(self.scrollView.contentView.bounds.minY == 100)

        self.document.toggle(0)
        #expect(self.document.page.rows.count == 2 * 202)
    }

    @Test
    func `the same line stays at the top when the window changes its width`() async throws {
        // The first line below the pinned title.
        self.scroll(to: 100 + self.document.page.tops[300] - DiffLayout.titleHeight)
        let height: CGFloat = self.document.page.height
        // Every line needs several lines on screen in the narrow window.
        for width in [300.0, 800] {
            self.window.setContentSize(NSSize(width: width, height: 400))
            self.window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            #expect((self.document.page.height > height) == (width == 300))
            let top: CGFloat = self.scrollView.contentView.bounds.minY + DiffLayout.titleHeight - 100
            #expect(top == self.document.page.tops[300])
        }

        // A line that is scrolled out in part stays visible when it gets shorter.
        self.window.setContentSize(NSSize(width: 300, height: 400))
        self.window.contentView?.layoutSubtreeIfNeeded()
        self.scroll(to: 100 + self.document.page.tops[301] - DiffLayout.titleHeight - 2)
        self.window.setContentSize(NSSize(width: 800, height: 400))
        self.window.contentView?.layoutSubtreeIfNeeded()
        let top: CGFloat = self.scrollView.contentView.bounds.minY + DiffLayout.titleHeight - 100
        #expect(self.document.page.row(at: top) == 300)
    }

    @Test
    func `the same line stays at the top when the header changes its height`() {
        self.scroll(to: 105 + self.document.page.tops[300])
        self.document.setHeaderHeight(173)
        #expect(self.document.frame.height == 173 + self.document.page.height)
        #expect(self.scrollView.contentView.bounds.minY == 178 + self.document.page.tops[300])
    }

    @Test
    func `word wrap brings a page that is scrolled sideways back`() {
        let files: [FileDiff] = self.document.page.files
        self.window.setContentSize(NSSize(width: 300, height: 400))
        self.window.contentView?.layoutSubtreeIfNeeded()
        self.document.show(files, colors: [:], wrapsLines: false)
        #expect(self.document.page.overflow > 50)
        for y in [0, 100 + self.document.page.tops[150]] {
            self.document.show(files, colors: [:], wrapsLines: false)
            self.scrollView.contentView.scroll(to: NSPoint(x: 50, y: y))
            self.document.show(files, colors: [:], wrapsLines: true)
            #expect(self.scrollView.contentView.bounds.minX == 0)
        }
    }

    @Test
    func `a click on a title closes its file only when it starts there`() throws {
        try self.document.mouseDown(with: self.event(.leftMouseDown, row: 1, column: 5, side: 0))
        try self.document.mouseUp(with: self.event(.leftMouseUp, row: 0, column: 5, side: 0))
        #expect(self.document.page.rows.count == 2 * 202)
        try self.click(row: 0, column: 5, side: 0, count: 1)
        #expect(self.document.page.rows.count == 1 + 202)
    }

    @Test
    func `the title of the open file stays at the top until the next one pushes it away`() throws {
        let title: NSView = try #require(self.document.subviews.first { $0.subviews.contains { $0 is FileTitleView } })
        #expect(title.isHidden)

        self.scroll(to: 100 + self.document.page.tops[150])
        #expect(!title.isHidden)
        #expect(title.frame.minY == self.scrollView.contentView.bounds.minY)

        let nextTitle: CGFloat = 100 + self.document.page.tops[202]
        self.scroll(to: nextTitle - 10)
        #expect(title.frame.maxY == nextTitle)
    }

    @Test
    func `VoiceOver reads every row and can close a file`() throws {
        let rows: [DiffRowElement] = try #require(self.document.accessibilityChildren())
            .compactMap { $0 as? DiffRowElement }
        #expect(rows.count == self.document.page.rows.count)
        #expect(rows[0].accessibilityLabel() == "first, 200 added, 200 removed")
        #expect(rows[2].accessibilityValue() as? String == """
            Removed line 1: old line 1 with some words
            Added line 1: new line 1 with some words
            """)
        #expect(rows[2].accessibilityActionNames() == [.scrollToVisibleAction])

        rows[150].accessibilityPerformAction(.scrollToVisibleAction)
        let visible: NSRect = self.scrollView.contentView.bounds.insetBy(dx: 0, dy: DiffLayout.titleHeight - 1)
        #expect(visible.contains(NSPoint(x: 0, y: 100 + self.document.page.tops[150])))
        #expect(visible.contains(NSPoint(x: 0, y: 100 + self.document.page.tops[151])))

        rows[0].accessibilityPerformAction(.press)
        #expect(self.document.page.rows.count == 1 + 202)
    }

    // MARK: - Input

    private func scroll(to y: CGFloat) {
        self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
    }

    private func click(
        row: Int,
        column: CGFloat,
        side: Int,
        count: Int,
        _ modifiers: NSEvent.ModifierFlags = [],
    )
        throws
    {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event: NSEvent = try self.event(type, row: row, column: column, side: side, count: count, modifiers)
            type == .leftMouseDown ? self.document.mouseDown(with: event) : self.document.mouseUp(with: event)
        }
    }

    private func drag(fromRow: Int, column: CGFloat, toRow: Int, column toColumn: CGFloat, side: Int) throws {
        try self.document.mouseDown(with: self.event(.leftMouseDown, row: fromRow, column: column, side: side))
        try self.document.mouseDragged(with: self.event(.leftMouseDragged, row: toRow, column: toColumn, side: side))
        try self.document.mouseUp(with: self.event(.leftMouseUp, row: toRow, column: toColumn, side: side))
    }

    private func event(
        _ type: NSEvent.EventType,
        row: Int,
        column: CGFloat,
        side: Int,
        count: Int = 1,
        _ modifiers: NSEvent.ModifierFlags = [],
    )
        throws -> NSEvent
    {
        let page: DiffLayout = self.document.page
        let place: NSPoint = .init(
            x: page.sides(of: page.files[0])[side].codeX + column * CodeText.columnWidth + 1,
            y: 100 + page.tops[row] + 5,
        )
        return try #require(NSEvent.mouseEvent(
            with: type,
            location: self.document.convert(place, to: nil),
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: self.window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: count,
            pressure: 1,
        ))
    }
}
