//
//  CheckingThreadsRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct CheckingThreadsRow: View {
    var body: some View {
        HStack {
            ProgressView()
                .controlSize(.small)
            Text("Checking T3 threads")
                .foregroundStyle(.secondary)
        }
    }
}
