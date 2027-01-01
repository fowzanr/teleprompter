import CoreGraphics
import XCTest

final class ScriptTextTests: XCTestCase {
    func testLongSentencesAreSplitIntoShortLines() {
        let script = ScriptText("One two three four five six seven eight nine ten eleven twelve. Next one.")
        XCTAssertEqual(script.lines, [0..<6, 6..<12, 12..<14])
        XCTAssertEqual(script.sentences, [0..<2, 2..<3])
        XCTAssertEqual(script.text(ofSentence: 1), "Next one.")
    }

    func testPlaceholdersAreShownButNeverMatched() {
        let script = ScriptText("Hi, I'm [YOUR NAME]. Welcome.")
        XCTAssertEqual(script.words.map(\.key), ["hi", "im", "", "", "welcome"])
    }

    func testNumbersMatchHoweverTheyAreWritten() {
        XCTAssertEqual(ScriptText.key(for: "3"), ScriptText.key(for: "Three,"))
    }

    func testAnEmptyScriptHasNoLines() {
        XCTAssertTrue(ScriptText(" \n ").lines.isEmpty)
    }
}

final class ScriptMatcherTests: XCTestCase {
    private let script = ScriptText("""
    Today I'll walk you through three things I learned while building this project. \
    First, start smaller than you think. Second, show your work early. And third, keep a script.
    """)
    private lazy var matcher = ScriptMatcher(script)

    private func next(_ heard: String, from position: Int) -> String? {
        matcher.nextWord(after: heard.split(separator: " ").map(String.init), from: position)
            .map { $0 < script.words.count ? script.words[$0].text : "END" }
    }

    func testFollowsWordByWord() {
        XCTAssertEqual(next("today", from: 0), "I'll")
        XCTAssertEqual(next("today i'll walk", from: 2), "you")
    }

    func testOneCommonWordCannotCauseABigJump() {
        XCTAssertNil(next("think", from: 0))
    }

    func testSeveralWordsInARowCanJumpAhead() {
        XCTAssertEqual(next("second show your work", from: 0), "early.")
    }

    func testCanGoBackToAnEarlierLine() {
        XCTAssertEqual(next("first start smaller than", from: script.words.count), "you")
    }

    func testAMisheardWordDoesNotStopIt() {
        XCTAssertEqual(next("today i'll walk you threw three", from: 5), "things")
    }

    func testUnrelatedSpeechDoesNotMoveIt() {
        XCTAssertNil(next("completely different sentence", from: 4))
    }

    func testReachesTheEnd() {
        XCTAssertEqual(next("keep a script", from: script.words.count - 1), "END")
    }

    func testGuessesThePlaceWhenLost() throws {
        let word = try XCTUnwrap(matcher.bestGuess(for: ["um", "show", "my", "work", "early"]))
        XCTAssertEqual(script.text(ofLine: script.lineIndex(forWord: word)), "Second, show your work early.")
    }
}

final class VideoShapeTests: XCTestCase {
    private let wideCamera = CGSize(width: 1920, height: 1080), tallCamera = CGSize(width: 1080, height: 1920)

    func testKeepsTheFullPictureWhenTheCameraMatches() {
        XCTAssertEqual(VideoShape.wide.outputSize(from: wideCamera), wideCamera)
        XCTAssertEqual(VideoShape.vertical.outputSize(from: tallCamera), tallCamera)
    }

    func testVerticalFromAWideCameraIsTheMiddle() {
        XCTAssertEqual(VideoShape.vertical.outputSize(from: wideCamera), CGSize(width: 608, height: 1080))
    }

    func testReadsTheShapeOfAVideo() {
        XCTAssertEqual(VideoShape(of: tallCamera), .vertical)
        XCTAssertEqual(VideoShape(of: wideCamera), .wide)
    }
}
