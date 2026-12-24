//
//  Set.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated extension Set {
    /// Lets a binding to a set give a binding to whether one element is in it.
    subscript(contains element: Element) -> Bool {
        get {
            self.contains(element)
        }
        set {
            if newValue {
                self.insert(element)
            } else {
                self.remove(element)
            }
        }
    }
}
