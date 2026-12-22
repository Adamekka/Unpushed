//
//  ChangeCounts.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ChangeCounts: View {
    let added: Int
    let removed: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: "+\(self.added)")
                .foregroundStyle(.green)
            Text(verbatim: "−\(self.removed)")
                .foregroundStyle(.red)
        }
        .monospacedDigit()
        .accessibilityElement()
        .accessibilityLabel("\(self.added) added, \(self.removed) removed")
    }
}
