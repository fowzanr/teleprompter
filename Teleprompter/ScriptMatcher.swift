import Foundation

/// Works out where the speaker is in the script from the last few words heard.
/// Small steps forward need little evidence. Big jumps need several matching words in a row,
/// so a common word like "the" can't throw the script to another page.
struct ScriptMatcher {
    private let keys: [String]
    private let wordIndexes: [Int]
    private let wordCount: Int
    private let tail = 6

    init(_ script: ScriptText) {
        let matchable = script.words.enumerated().filter { !$0.element.key.isEmpty }
        keys = matchable.map(\.element.key)
        wordIndexes = matchable.map(\.offset)
        wordCount = script.words.count
    }

    /// Returns the index of the next word to be spoken, or nil if nothing new matched.
    func nextWord(after heard: [String], from position: Int) -> Int? {
        let heardKeys = heard.suffix(tail * 2).map(ScriptText.key(for:)).filter { !$0.isEmpty }
        guard let last = heardKeys.last, !keys.isEmpty else { return nil }
        let context = Array(heardKeys.dropLast().suffix(tail - 1))

        let current = wordIndexes.firstIndex { $0 >= position } ?? keys.count
        let stay = current > 0 ? score(endingAt: current - 1, last: last, context: context) : 0

        var best: (end: Int, score: Int, distance: Int)?
        for end in keys.indices {
            let jump = end - current
            let found = score(endingAt: end, last: last, context: context)
            guard found > stay, found >= evidenceNeeded(forJump: jump) else { continue }
            let distance = abs(jump)
            if best == nil || found > best!.score || (found == best!.score && distance < best!.distance) {
                best = (end, found, distance)
            }
        }
        guard let best else { return nil }
        return best.end + 1 < wordIndexes.count ? wordIndexes[best.end + 1] : wordCount
    }

    /// Best guess at the word being spoken, used when the place is lost.
    func bestGuess(for heard: [String]) -> Int? {
        let heardKeys = Array(heard.map(ScriptText.key(for:)).filter { !$0.isEmpty }.suffix(tail + 2))
        var best: (end: Int, score: Int)?
        for end in keys.indices {
            let window = Array(keys[max(0, end - tail)...end])
            let found = Self.commonLength(heardKeys, window)
            if found >= 2, found > (best?.score ?? 0) { best = (end, found) }
        }
        return best.map { wordIndexes[$0.end] }
    }

    private func evidenceNeeded(forJump jump: Int) -> Int {
        switch jump {
        case 0...1: return 1
        case 2...4: return 2
        case 5...25: return 3
        default: return 4
        }
    }

    private func score(endingAt end: Int, last: String, context: [String]) -> Int {
        guard Self.similar(keys[end], last) else { return 0 }
        return 1 + Self.commonLength(context, Array(keys[max(0, end - tail + 1)..<end]))
    }

    /// Longest common subsequence, so a missed or misheard word doesn't break the match.
    private static func commonLength(_ a: [String], _ b: [String]) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var row = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var diagonal = 0
            for j in 1...b.count {
                let above = row[j]
                row[j] = similar(x, b[j - 1]) ? diagonal + 1 : max(above, row[j - 1])
                diagonal = above
            }
        }
        return row[b.count]
    }

    /// Equal, or one letter apart for words of five letters or more.
    private static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) >= 5, abs(a.count - b.count) <= 1 else { return false }
        let short = Array(a.count <= b.count ? a : b)
        let long = Array(a.count <= b.count ? b : a)
        var i = 0
        while i < short.count, short[i] == long[i] { i += 1 }
        let shortRest = short.count == long.count ? i + 1 : i
        return Array(short.dropFirst(shortRest)) == Array(long.dropFirst(i + 1))
    }
}
