import XCTest
@testable import WordwellAICore

final class StoryTokenizerTests: XCTestCase {
    func test_tokens_skipPunctuationAndLemmatize() {
        let tokens = StoryTokenizer.tokens(in: "She went home. The children's dog barked!")
        XCTAssertEqual(tokens.map(\.surface), ["She", "went", "home", "The", "children's", "dog", "barked"])
        XCTAssertEqual(tokens[1].lemma, "go")
        XCTAssertEqual(tokens[1].lexicalClass, "Verb")
        XCTAssertEqual(tokens[6].lemma, "bark")
    }

    func test_tokens_offsetsAreUTF16AndRoundTrip() {
        let text = "Café — “quiet” streets."
        for token in StoryTokenizer.tokens(in: text) {
            let range = Range(NSRange(location: token.offset, length: token.length), in: text)!
            XCTAssertEqual(String(text[range]), token.surface)
        }
    }

    func test_tokens_offsetsAfterSurrogatePair() throws {
        let text = "🙂 Café went."
        let token = try XCTUnwrap(StoryTokenizer.tokens(in: text).first { $0.surface == "went" })
        let characterOffset = text.distance(from: text.startIndex, to: try XCTUnwrap(text.range(of: "went")).lowerBound)
        XCTAssertGreaterThan(token.offset, characterOffset)
        let range = try XCTUnwrap(Range(NSRange(location: token.offset, length: token.length), in: text))
        XCTAssertEqual(String(text[range]), "went")
    }

    func test_tokens_emptyParagraph() { XCTAssertTrue(StoryTokenizer.tokens(in: "  ").isEmpty) }
}
