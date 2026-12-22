//
//  PushStepRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct PushStepRow: View {
    let name: String
    let state: PushRun.Step.State
    let duration: String?

    var body: some View {
        HStack(spacing: 10) {
            self.icon
                .frame(width: 18)
            Text(self.name)
                .foregroundStyle(self.state == .waiting ? .secondary : .primary)
            if let duration: String = self.duration {
                Text(duration)
                    .foregroundStyle(.secondary)
            } else if case let .running(since) = self.state {
                Text(since, style: .timer)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else if self.state == .skipped {
                Text("Skipped")
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ContentBuilder private var icon: some View {
        switch self.state {
            case .ended:
                Image(systemName: "circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Ended")

            case .failed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel("Failed")

            case .passed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Done")

            case .running:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Running")

            case .skipped:
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
                    // The row says it in words.
                    .accessibilityHidden(true)

            case .waiting:
                Image(systemName: "circle")
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Waiting")
        }
    }
}
