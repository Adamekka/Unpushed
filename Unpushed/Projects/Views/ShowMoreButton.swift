//
//  ShowMoreButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Below the commits of a project, when some are left out.
struct ShowMoreButton: View {
    /// How many commits a project shows at first.
    static let collapsedCount: Int = 5

    let hiddenCount: Int
    @Binding var isExpanded: Bool

    var body: some View {
        if self.hiddenCount > 0 {
            Button("Show \(self.hiddenCount) More") { self.isExpanded = true }
                .buttonStyle(.link)
                .padding(.leading, 12)
        }
    }
}
