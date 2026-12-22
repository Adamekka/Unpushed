//
//  LogViewTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit
import SwiftUI
import Testing

struct LogViewTests {
    private let window: NSWindow
    private let host: NSHostingView<LogView>

    init() {
        self.host = NSHostingView(rootView: LogView(lines: []))
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 300),
            styleMask: [.titled, .resizable],
            backing: .buffered,
            defer: true,
        )
        self.window.isReleasedWhenClosed = false
        self.window.contentView = self.host
    }

    @Test
    func `follows the newest line`() async throws {
        for count in stride(from: 0, through: 3000, by: 300) {
            try await self.show(count)
        }
        #expect(try self.distanceToEnd < 30)

        // The reason of a failure appears above the log.
        self.window.setContentSize(NSSize(width: 600, height: 150))
        try await self.settle()
        #expect(try self.distanceToEnd < 30)
    }

    /// Scrolling by keyboard and Find move the view like this.
    @Test
    func `stays where the user scrolled to`() async throws {
        try await self.show(500)
        let textView: NSTextView = try self.textView
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        try await self.settle()
        let position: CGFloat = textView.visibleRect.minY

        try await self.show(600)
        #expect(abs(textView.visibleRect.minY - position) < 1)
        self.window.setContentSize(NSSize(width: 600, height: 150))
        try await self.settle()
        #expect(abs(textView.visibleRect.minY - position) < 1)

        textView.scrollToEndOfDocument(nil)
        try await self.show(700)
        #expect(try self.distanceToEnd < 30)
    }

    /// The Find commands reach only the view that has the keyboard.
    @Test
    func `can be searched as soon as it appears`() async throws {
        try await self.settle()
        let textView: NSTextView = try self.textView
        #expect(self.window.firstResponder === textView)

        let command: NSMenuItem = .init()
        command.tag = NSTextFinder.Action.showFindInterface.rawValue
        textView.performTextFinderAction(command)
        #expect(textView.enclosingScrollView?.isFindBarVisible == true)
    }

    private var textView: NSTextView {
        get throws {
            func find(in view: NSView) -> NSTextView? {
                view as? NSTextView ?? view.subviews.lazy.compactMap(find).first
            }
            return try #require(find(in: self.host))
        }
    }

    private var distanceToEnd: CGFloat {
        get throws {
            let textView: NSTextView = try self.textView
            return textView.frame.height - textView.visibleRect.maxY
        }
    }

    private func show(_ count: Int) async throws {
        self.host.rootView = LogView(lines: (0 ..< count).map { "[\($0) / \(count)] Compiling" })
        try await self.settle()
    }

    private func settle() async throws {
        self.host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
    }
}
