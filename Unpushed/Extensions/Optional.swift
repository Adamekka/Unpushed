//
//  Optional.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated extension Optional where Wrapped: Sendable {
    func asyncMap<Result: Sendable>(_ transform: @Sendable (Wrapped) async throws -> Result) async rethrows -> Result? {
        guard let self else {
            return nil
        }

        return try await transform(self)
    }
}
