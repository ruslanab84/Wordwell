import XCTest
@testable import WordwellAICore

final class StoryWordLocatorTests: XCTestCase {
    func test_findsInflectedForm() {
        let m = StoryWordLocator.locate(lemmas: ["go", "study"], in: ["Yesterday she went home.", "He studies at night."])
        XCTAssertEqual(m["go"]?.surfaceForm, "went")
        XCTAssertEqual(m["go"]?.paragraphIndex, 0)
        XCTAssertEqual(m["go"]?.sentence, "Yesterday she went home.")
        XCTAssertEqual(m["study"]?.surfaceForm, "studies")
        XCTAssertEqual(m["study"]?.paragraphIndex, 1)
    }

    func test_ignoresSubstringOfAnotherWord() {
        XCTAssertNil(StoryWordLocator.locate(lemmas: ["go"], in: ["It was a good day."])["go"])
    }

    func test_findsMultiwordLemma() {
        XCTAssertEqual(
            StoryWordLocator.locate(lemmas: ["give up"], in: ["She never gave up hope."])["give up"]?.surfaceForm,
            "gave up")
    }

    func test_caseAndPunctuation() {
        XCTAssertEqual(
            StoryWordLocator.locate(lemmas: ["reluctant"], in: ["\"Reluctant!\" he said."])["reluctant"]?.surfaceForm,
            "Reluctant")
    }

    func test_missingLemmaAbsent() {
        XCTAssertTrue(StoryWordLocator.locate(lemmas: ["zebra"], in: ["No animals here."]).isEmpty)
    }

    func test_sentenceIsPickedFromParagraphAndContainsSurface() {
        let m = StoryWordLocator.locate(lemmas: ["go"], in: ["It was late. She went home. Then slept."])["go"]
        XCTAssertEqual(m?.sentence, "She went home.")
        XCTAssertTrue(m!.sentence.contains(m!.surfaceForm))
    }

    func test_findsIrregularVerbForms() {
        let found = StoryWordLocator.locate(
            lemmas: ["see", "break", "brake"], in: ["She saw a lantern. Then he broke the cup."])
        XCTAssertEqual(found["see"]?.surfaceForm, "saw")
        XCTAssertEqual(found["break"]?.surfaceForm, "broke")
        XCTAssertNil(found["brake"])
    }
}
