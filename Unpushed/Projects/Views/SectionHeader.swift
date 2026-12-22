//
//  SectionHeader.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct SectionHeader: View {
    let title: LocalizedStringKey
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(self.title)
            Text(self.count, format: .number)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
    }
}
