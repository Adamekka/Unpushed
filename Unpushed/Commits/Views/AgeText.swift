//
//  AgeText.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct AgeText: View {
    let date: Date

    var body: some View {
        TimelineView(.everyMinute) { _ in
            // A relative format would call a commit from a moment ago "in 0 seconds".
            if self.date.timeIntervalSinceNow > -60 {
                Text("now")
            } else {
                Text(self.date, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
            }
        }
        .help(self.date.formatted(date: .complete, time: .shortened))
    }
}
