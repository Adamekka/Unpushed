//
//  LogView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A growing log with selection and Find. It follows the newest line until the user scrolls up.
///
/// SwiftUI's `Text` lays out everything again for each new line, which is too slow for a test run.
struct LogView: NSViewRepresentable {
    final class Coordinator: NSObject {
        var shownCount: Int = 0
        /// Whether the newest line is in view. Scrolling up stops following, and scrolling back down starts it again.
        private var isFollowing: Bool = true
        private weak var textView: NSTextView? = nil

        func follow(_ textView: NSTextView, in scrollView: NSScrollView) {
            self.textView = textView
            // Unlike the notifications about live scrolling, this one also covers the keyboard and Find.
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(self.didScroll),
                name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
            )
            // The log gets shorter when the reason of a failure appears above it.
            scrollView.contentView.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(self.showNewestLine),
                name: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
            )
        }

        @objc
        func showNewestLine() {
            if self.isFollowing {
                self.textView?.scrollToEndOfDocument(nil)
                // Before AppKit has laid out the new lines, this can stop short of the last one. The user did not
                // scroll.
                self.isFollowing = true
            }
        }

        @objc
        private func didScroll(_ notification: Notification) {
            guard
                let clipView: NSClipView = notification.object as? NSClipView,
                let textView: NSTextView = self.textView else
            {
                return
            }

            self.isFollowing = clipView.bounds.maxY >= textView.frame.height - 24
        }
    }

    let lines: [String]

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView: NSScrollView = NSTextView.scrollableTextView()
        guard let textView: NSTextView = scrollView.documentView as? NSTextView else {
            assertionFailure("AppKit puts a text view into this scroll view.")
            return scrollView
        }

        textView.isEditable = false
        textView.usesFindBar = true
        textView.textContainerInset = NSSize(width: 18, height: 16)
        textView.setAccessibilityLabel("Log")
        textView.drawsBackground = false
        scrollView.drawsBackground = false
        context.coordinator.follow(textView, in: scrollView)
        Task {
            // Find and the arrow keys then work without a click into the log. The view has no window before this.
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator: Coordinator = context.coordinator
        guard
            let storage: NSTextStorage = (scrollView.documentView as? NSTextView)?.textStorage,
            // The log only grows. A new push gets a new view.
            self.lines.count > coordinator.shownCount else
        {
            return
        }

        let addition: NSMutableAttributedString = .init()
        for line in self.lines[coordinator.shownCount...] {
            addition.append(NSAttributedString(string: line + "\n", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                .foregroundColor: PushRun.isFailure(line) ? NSColor.systemRed : NSColor.labelColor,
            ]))
        }
        storage.append(addition)
        coordinator.shownCount = self.lines.count
        coordinator.showNewestLine()
    }
}
