//
//  Array.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated extension Array where Element: Hashable {
    /// The first of each equal elements, in the same order.
    var uniqued: [Element] {
        var seen: Set<Element> = []
        return self.filter { seen.insert($0).inserted }
    }
}

nonisolated extension Array where Element: Sendable {
    /// Maps every element at the same time, at most `limit` at once, and keeps the order.
    @concurrent
    func concurrentMap<Result: Sendable>(
        limit: Int,
        _ transform: @escaping @Sendable (Element) async throws -> Result,
    )
        async throws -> [Result]
    {
        try await withThrowingTaskGroup(of: (Int, Result).self) { group in
            var results: [Result?] = .init(repeating: nil, count: self.count)
            var remaining: EnumeratedSequence<[Element]>.Iterator = self.enumerated().makeIterator()

            func startNext() {
                guard let (index, element) = remaining.next() else {
                    return
                }

                group.addTask { try await (index, transform(element)) }
            }

            for _ in 0 ..< limit {
                startNext()
            }
            while let (index, result) = try await group.next() {
                results[index] = result
                startNext()
            }
            return results.compactMap(\.self)
        }
    }
}
