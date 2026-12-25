//
//  PinnedSideways.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Keeps a commit as wide as its scroll view and in place while the code scrolls sideways.
///
/// A modifier of its own, because reading the position in the page would build all of it again at every step.
struct PinnedSideways: ViewModifier {
    let wrapsLines: Bool
    let scroll: SidewaysScroll
    @State private var scrollBarWidth: CGFloat = Self.currentScrollBarWidth

    func body(content: Content) -> some View {
        content
            // The width of the container includes a scroll bar that is always visible. A page that wide does not fit
            // next to the bar, and the window can then grow without end.
            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in width - self.scrollBarWidth }
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { self.scroll.pageWidth = $0 }
            .offset(x: self.scroll.offset)
            // The bar is hidden when the whole commit fits, and the page is then too narrow by its width. Without that
            // width, the end of the longest line could not be reached.
            .padding(
                .trailing,
                self.wrapsLines || self.scroll.overflow == 0 ? 0 : self.scroll.overflow + self.scrollBarWidth,
            )
            // For example when a mouse is connected.
            .onReceive(
                NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification),
            ) { _ in
                self.scrollBarWidth = Self.currentScrollBarWidth
            }
    }

    private static var currentScrollBarWidth: CGFloat {
        switch NSScroller.preferredScrollerStyle {
            case .legacy:
                NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

            case .overlay:
                0

            @unknown default:
                0
        }
    }
}
