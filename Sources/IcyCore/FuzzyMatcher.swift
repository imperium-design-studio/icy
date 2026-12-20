//
//  FuzzyMatcher.swift
//  IcyCore
//

import Foundation

/// Scores how well a query matches a string, for menu bar item search.
///
/// Every query character must appear in order in the candidate. Matches
/// at word starts, consecutive matches and prefix matches score higher,
/// and gaps cost a little. Scores are normalized to 0...1.
public struct FuzzyMatcher: Sendable {
    public init() {}

    /// Returns a score from 0 to 1, or `nil` when the query doesn't match.
    public func score(_ query: String, in candidate: String) -> Double? {
        let needle = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !needle.isEmpty else { return 1 }
        let original = Array(candidate)
        let haystack = Array(candidate.lowercased())
        guard haystack.count == original.count, needle.count <= haystack.count else {
            return nil
        }

        // Dynamic programming over (query index, candidate index) keeping
        // the best score for matching needle[..i] ending at haystack[j].
        let n = needle.count
        let m = haystack.count
        let unset = -Double.infinity
        var previous = [Double](repeating: unset, count: m)
        var current = [Double](repeating: unset, count: m)

        func bonus(at j: Int) -> Double {
            if j == 0 { return 3 }
            let before = original[j - 1]
            let here = original[j]
            if !before.isLetter && !before.isNumber { return 2.5 }
            if before.isLowercase && here.isUppercase { return 2 }
            return 0
        }

        for i in 0..<n {
            var bestBefore = unset
            for j in 0..<m {
                // Best score for needle[..i-1] ending before j, with a
                // small gap penalty folded in as we go.
                if i > 0, j > 0 {
                    bestBefore = max(bestBefore - 0.1, previous[j - 1])
                }
                guard haystack[j] == needle[i] else {
                    current[j] = unset
                    continue
                }
                let base = 1 + bonus(at: j)
                if i == 0 {
                    // Leading gap costs a little.
                    current[j] = base - Double(j) * 0.05
                } else {
                    let consecutive = previous[j - 1 >= 0 ? j - 1 : 0]
                    let viaConsecutive = j > 0 && consecutive > unset ? consecutive + base + 1.5 : unset
                    let viaGap = bestBefore > unset ? bestBefore + base : unset
                    current[j] = max(viaConsecutive, viaGap)
                }
            }
            swap(&previous, &current)
        }

        guard let best = previous.max(), best > unset else {
            return nil
        }
        // The best possible score: every character consecutive from the
        // start, with a word-start bonus on the first.
        let ideal = Double(n) * 2.5 + 3 - 1.5
        let normalized = max(0, min(1, best / ideal))
        return normalized
    }

    /// Ranks candidates by their best-matching field.
    public func rank<T>(
        _ items: [T],
        query: String,
        fields: (T) -> [String]
    ) -> [(item: T, score: Double)] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            return items.map { ($0, 1) }
        }
        return items
            .compactMap { item -> (T, Double)? in
                let best = fields(item).compactMap { score(trimmed, in: $0) }.max()
                return best.map { (item, $0) }
            }
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.1 != rhs.element.1 {
                    return lhs.element.1 > rhs.element.1
                }
                return lhs.offset < rhs.offset
            }
            .map { (item: $0.element.0, score: $0.element.1) }
    }
}
