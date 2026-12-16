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

    private func lemma(of word: String, in text: String) -> String? {
        StoryTokenizer.tokens(in: text).first { $0.surface == word }?.lemma
    }

    func test_tokens_irregularVerbsGetTheirBaseForm() {
        XCTAssertEqual(lemma(of: "saw", in: "At the corner she saw a small lantern."), "see")
        XCTAssertEqual(lemma(of: "felt", in: "She felt ready for it."), "feel")
        XCTAssertEqual(lemma(of: "found", in: "He had found the key."), "find")
        XCTAssertEqual(lemma(of: "rose", in: "The sun rose early."), "rise")
        XCTAssertEqual(lemma(of: "broke", in: "Then he broke the cup."), "break")
    }

    func test_tokens_keepWordsThatOnlyLookIrregular() {
        XCTAssertEqual(lemma(of: "saw", in: "He cut the wood with a saw."), "saw")
        XCTAssertEqual(lemma(of: "rose", in: "She gave him a red rose."), "rose")
        XCTAssertEqual(lemma(of: "rose", in: "Here is a small rose for Mia."), "rose")
        XCTAssertEqual(lemma(of: "ground", in: "The leaves lay on the ground."), "ground")
        XCTAssertEqual(lemma(of: "found", in: "They want to found a company."), "found")
    }
}
