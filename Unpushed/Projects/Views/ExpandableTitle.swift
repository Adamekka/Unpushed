//
//  ExpandableTitle.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The title of a group in a list. The list shows the group's content in rows below it, moved in by 12 points. Rows
/// without an arrow need another 12, the width of the arrow and its spacing.
///
/// A `DisclosureGroup` cannot be used. When one closes and moves in the same update, SwiftUI can leave its selected row
/// on screen, on top of the other rows.
struct ExpandableTitle<Label: View>: View {
    /// Tells VoiceOver which group the arrow belongs to.
    let name: String
    @Binding var isExpanded: Bool
    @ContentBuilder let label: Label

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Button {
                self.isExpanded.toggle()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(self.isExpanded ? 90 : 0))
                    .frame(width: 8)
                    // The arrow alone is too small to hit easily.
                    .contentShape(Rectangle().inset(by: -4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(self.isExpanded ? "Collapse \(self.name)" : "Expand \(self.name)")
            self.label
        }
    }
}
