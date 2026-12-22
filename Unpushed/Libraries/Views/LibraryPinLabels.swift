//
//  LibraryPinLabels.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct LibraryPinLabels: View {
    let pins: [LibraryPin]

    var body: some View {
        ForEach(self.pins, id: \.self) { pin in
            Label("Uses \(pin.library) branch \(pin.branch)", systemImage: "shippingbox")
                .font(.caption)
                .foregroundStyle(.purple)
                .lineLimit(1)
                .truncationMode(.middle)
                .help("Uses \(pin.library) branch \(pin.branch)")
        }
    }
}
