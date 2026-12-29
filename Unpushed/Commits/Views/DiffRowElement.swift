//
//  DiffRowElement.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit

/// What VoiceOver reads instead of a drawn row.
final nonisolated class DiffRowElement: NSAccessibilityElement {
    private let row: Int
    /// `nil` once the page has other rows. VoiceOver can still ask for an old one.
    weak var document: DiffDocumentView? = nil

    @MainActor
    init(row: Int, in document: DiffDocumentView) {
        self.row = row
        self.document = document
        super.init()
        self.setAccessibilityParent(document)
        switch document.page.rows[row].content {
            case .hunk, .lines, .note:
                self.setAccessibilityRole(.staticText)

            case .title:
                self.setAccessibilityRole(.button)
        }
    }

    /// The row moves on the screen when the user scrolls.
    override func accessibilityFrame() -> NSRect {
        self.onMainActor { $0.document?.accessibilityFrame(ofRow: $0.row) ?? .zero }
    }

    override func accessibilityLabel() -> String? {
        self.accessibilityRole() == .button ? self.onMainActor { $0.text } : nil
    }

    /// The text of a static text is its value.
    override func accessibilityValue() -> Any? {
        self.accessibilityRole() == .button ? nil : self.onMainActor { $0.text }
    }

    /// The newer way to offer actions has no scrolling. Without it, VoiceOver cannot go on below the end of the window.
    override func accessibilityActionNames() -> [NSAccessibility.Action] {
        self.accessibilityRole() == .button ? [.press, .scrollToVisibleAction] : [.scrollToVisibleAction]
    }

    override func accessibilityPerformAction(_ action: NSAccessibility.Action) {
        self.onMainActor { element in
            guard let document: DiffDocumentView = element.document else {
                return
            }

            if action == .press {
                document.toggle(document.page.rows[element.row].file)
            } else if action == .scrollToVisibleAction {
                document.scrollToVisible(row: element.row)
            }
        }
    }

    /// AppKit asks on the main thread, but does not say so to the compiler.
    private func onMainActor<Result: Sendable>(_ read: @MainActor (DiffRowElement) -> Result) -> Result {
        nonisolated(unsafe) let element: DiffRowElement = self
        return MainActor.assumeIsolated { read(element) }
    }

    @MainActor private var text: String? {
        guard let page: DiffLayout = self.document?.page else {
            return nil
        }

        let row: DiffLayout.Row = page.rows[self.row]
        switch row.content {
            case let .lines(lines):
                // An unchanged line is the same on both sides.
                return [lines.old, lines.new].compactMap { $0.map(self.label(of:)) }.uniqued.joined(separator: "\n")

            case let .hunk(text), let .note(text):
                return text

            case .title:
                let file: FileDiff = page.files[row.file]
                return ([file.path] + file.notes + ["\(file.addedCount) added, \(file.removedCount) removed"])
                    .joined(separator: ", ")
        }
    }

    @MainActor
    private func label(of line: FileDiff.Line) -> String {
        switch line.kind {
            case let .added(number):
                "Added line \(number): \(line.text)"

            case let .context(_, number):
                "Line \(number): \(line.text)"

            case let .removed(number):
                "Removed line \(number): \(line.text)"
        }
    }
}
