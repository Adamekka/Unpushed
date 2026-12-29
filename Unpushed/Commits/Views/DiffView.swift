//
//  DiffView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The changed files of a commit side by side, below a header that scrolls with them.
struct DiffView<Header: View>: NSViewRepresentable {
    let files: [FileDiff]
    let colors: [FileDiff.ID: SyntaxColors]
    let wrapsLines: Bool
    @ContentBuilder let header: Header

    func makeNSView(context _: Context) -> NSScrollView {
        let scrollView: NSScrollView = .init()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        // The scroll view keeps the page.
        _ = DiffDocumentView(in: scrollView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context _: Context) {
        guard let document: DiffDocumentView = scrollView.documentView as? DiffDocumentView else {
            assertionFailure("The scroll view was made with a page.")
            return
        }

        document.header.rootView = AnyView(
            self.header
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { [weak document] height in
                    document?.setHeaderHeight(height.rounded(.up))
                }
                .frame(maxHeight: .infinity, alignment: .top),
        )
        document.show(self.files, colors: self.colors, wrapsLines: self.wrapsLines)
    }
}
