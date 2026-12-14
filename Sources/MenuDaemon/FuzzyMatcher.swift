import Foundation

/// Self-contained Swift port of the `fzy` fuzzy matching and scoring algorithm.
enum FuzzyMatcher {
    private static let scoreMin = -Double.infinity
    private static let scoreMax = Double.infinity
    private static let gapLeading = -0.005
    private static let gapTrailing = -0.005
    private static let gapInner = -0.01
    private static let matchConsecutive = 1.0
    private static let matchSlash = 0.9
    private static let matchWord = 0.8
    private static let matchCapital = 0.7
    private static let matchDot = 0.6
    private static let maxHaystackLength = 1024

    static func hasMatch(needle: [Character], haystack: [Character]) -> Bool {
        guard !needle.isEmpty else { return true }
        var nIdx = 0
        for ch in haystack {
            if ch == needle[nIdx] {
                nIdx += 1
                if nIdx == needle.count { return true }
            }
        }
        return false
    }

    static func score(needle: String, haystack: String) -> Double? {
        let lowerNeedle = needle.map { $0.lowercased().first ?? $0 }
        let rawHaystack = Array(haystack)
        let lowerHaystack = rawHaystack.map { $0.lowercased().first ?? $0 }

        guard hasMatch(needle: lowerNeedle, haystack: lowerHaystack) else { return nil }
        return computeScore(
            lowerNeedle: lowerNeedle,
            rawHaystack: rawHaystack,
            lowerHaystack: lowerHaystack
        )
    }

    static func filterAndRank(query: String, items: [String]) -> [String] {
        guard !query.isEmpty else { return items }
        let lowerNeedle = query.map { $0.lowercased().first ?? $0 }

        var matches: [(index: Int, item: String, score: Double)] = []
        matches.reserveCapacity(items.count)

        for (index, item) in items.enumerated() {
            let rawHaystack = Array(item)
            let lowerHaystack = rawHaystack.map { $0.lowercased().first ?? $0 }
            guard hasMatch(needle: lowerNeedle, haystack: lowerHaystack) else { continue }
            let s = computeScore(
                lowerNeedle: lowerNeedle,
                rawHaystack: rawHaystack,
                lowerHaystack: lowerHaystack
            )
            matches.append((index, item, s))
        }

        matches.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.item.count != b.item.count { return a.item.count < b.item.count }
            return a.index < b.index
        }

        return matches.map(\.item)
    }

    private static func computeScore(
        lowerNeedle: [Character],
        rawHaystack: [Character],
        lowerHaystack: [Character]
    ) -> Double {
        let n = lowerNeedle.count
        let m = lowerHaystack.count

        if n == 0 || m > maxHaystackLength || n > m { return scoreMin }
        if n == m { return scoreMax }

        var bonus = [Double](repeating: 0.0, count: m)
        var lastCh: Character = "/"
        for j in 0..<m {
            let ch = rawHaystack[j]
            if lastCh == "/" {
                bonus[j] = matchSlash
            } else if lastCh == "-" || lastCh == "_" || lastCh == " " {
                bonus[j] = matchWord
            } else if lastCh == "." {
                bonus[j] = matchDot
            } else if lastCh.isLowercase && ch.isUppercase {
                bonus[j] = matchCapital
            }
            lastCh = ch
        }

        var prevD = [Double](repeating: scoreMin, count: m)
        var prevM = [Double](repeating: scoreMin, count: m)
        var currD = [Double](repeating: scoreMin, count: m)
        var currM = [Double](repeating: scoreMin, count: m)

        for i in 0..<n {
            var prevScore = scoreMin
            let gap = (i == n - 1) ? gapTrailing : gapInner

            for j in 0..<m {
                if lowerNeedle[i] == lowerHaystack[j] {
                    let matchScore: Double
                    if i == 0 {
                        matchScore = Double(j) * gapLeading + bonus[j]
                    } else if j > 0 {
                        matchScore = max(
                            prevM[j - 1] + bonus[j],
                            prevD[j - 1] + matchConsecutive
                        )
                    } else {
                        matchScore = scoreMin
                    }
                    currD[j] = matchScore
                    prevScore = max(matchScore, prevScore + gap)
                    currM[j] = prevScore
                } else {
                    currD[j] = scoreMin
                    prevScore += gap
                    currM[j] = prevScore
                }
            }

            swap(&prevD, &currD)
            swap(&prevM, &currM)
        }

        return prevM[m - 1]
    }
}
