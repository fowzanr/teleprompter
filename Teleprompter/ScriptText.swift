import Foundation

/// The script split into words and short lines for the prompter.
struct ScriptText {
    struct Word {
        let text: String
        /// Simplified form used for matching. Empty for words that are never matched:
        /// lone punctuation and [PLACEHOLDERS].
        let key: String
    }

    let words: [Word]
    let lines: [Range<Int>]
    /// Which lines make up each sentence.
    let sentences: [Range<Int>]

    static let maxWordsPerLine = 10

    init(_ body: String) {
        var words: [Word] = []
        var lines: [Range<Int>] = []
        var sentences: [Range<Int>] = []

        func endSentence(from start: Int) {
            let firstLine = lines.count
            Self.appendLines(start..<words.count, to: &lines)
            if lines.count > firstLine { sentences.append(firstLine..<lines.count) }
        }

        for paragraph in body.components(separatedBy: .newlines) {
            var start = words.count
            var inBrackets = false
            for piece in paragraph.split(whereSeparator: \.isWhitespace) {
                let text = String(piece)
                if text.contains("[") { inBrackets = true }
                words.append(Word(text: text, key: inBrackets ? "" : Self.key(for: text)))
                if text.contains("]") { inBrackets = false }

                let ending = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)]"))
                if let last = ending.last, ".!?".contains(last) {
                    endSentence(from: start)
                    start = words.count
                }
            }
            endSentence(from: start)
        }

        self.words = words
        self.lines = lines
        self.sentences = sentences
    }

    func lineIndex(forWord index: Int) -> Int {
        lines.firstIndex { $0.contains(index) } ?? max(lines.count - 1, 0)
    }

    func sentenceIndex(forWord index: Int) -> Int {
        let line = lineIndex(forWord: index)
        return sentences.firstIndex { $0.contains(line) } ?? 0
    }

    func text(ofSentence index: Int) -> String {
        sentences[index].map(text(ofLine:)).joined(separator: " ")
    }

    func text(ofLine index: Int) -> String {
        words[lines[index]].map(\.text).joined(separator: " ")
    }

    /// Splits a long sentence into roughly equal lines.
    private static func appendLines(_ range: Range<Int>, to lines: inout [Range<Int>]) {
        guard !range.isEmpty else { return }
        let parts = (range.count + maxWordsPerLine - 1) / maxWordsPerLine
        var start = range.lowerBound
        for part in 0..<parts {
            let remaining = range.upperBound - start
            let partsLeft = parts - part
            let size = (remaining + partsLeft - 1) / partsLeft
            lines.append(start..<(start + size))
            start += size
        }
    }

    private static let numbers = [
        "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four", "5": "five",
        "6": "six", "7": "seven", "8": "eight", "9": "nine", "10": "ten",
        "1st": "first", "2nd": "second", "3rd": "third",
    ]

    static func key(for word: String) -> String {
        let folded = word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let simple = String(folded.filter { $0.isLetter || $0.isNumber })
        return numbers[simple] ?? simple
    }
}
