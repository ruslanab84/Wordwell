import XCTest
@testable import WordwellAICore

final class StoryGeneratorTests: XCTestCase {
    private let request = StoryRequest(topic: "A day at the beach", level: .b1, wordRange: 60...90, targetLemmas: ["tide", "gather"])

    private func text(words: Int) -> String {
        let base = "The family walked along the sandy beach and watched the waves roll in under a bright and sunny sky"
        let tokens = base.split(separator: " ").map(String.init)
        return (0..<words).map { tokens[$0 % tokens.count] }.joined(separator: " ")
    }

    private func question(options: [String] = ["a", "b", "c", "d"], correct: Int = 1) -> GeneratedStoryQuestion {
        .init(question: "What did they do?", options: options, correctIndex: correct, explanation: "They walked.")
    }

    private func story(
        title: String = " The Trip ", paragraphs: [String]? = nil, words: Int = 75,
        vocabulary: [GeneratedStoryWord]? = nil, questions: [GeneratedStoryQuestion]? = nil
    ) -> GeneratedStory {
        let half = words / 2
        return GeneratedStory(
            title: title,
            paragraphs: paragraphs ?? [text(words: half), text(words: words - half)],
            vocabulary: vocabulary ?? [.init(lemma: "tide", contextMeaning: "sea level change", paragraphIndex: 0)],
            questions: questions ?? [question(), question(), question()])
    }

    func test_validator_acceptsGoodStoryAndTrims() throws {
        let result = try StoryValidator().validate(story(), for: request)
        XCTAssertEqual(result.title, "The Trip")
        XCTAssertEqual(result.paragraphs.count, 2)
    }

    func test_validator_rejectsEmptyTitleOrParagraphs() {
        let sut = StoryValidator()
        XCTAssertThrowsError(try sut.validate(story(title: "  "), for: request))
        XCTAssertThrowsError(try sut.validate(story(paragraphs: []), for: request))
        XCTAssertThrowsError(try sut.validate(story(paragraphs: [text(words: 75), " "]), for: request))
    }

    func test_validator_rejectsLengthOutsideToleratedRange() {
        let sut = StoryValidator()
        XCTAssertThrowsError(try sut.validate(story(words: 47), for: request))
        XCTAssertNoThrow(try sut.validate(story(words: 48), for: request))
        XCTAssertNoThrow(try sut.validate(story(words: 108), for: request))
        XCTAssertThrowsError(try sut.validate(story(words: 109), for: request))
    }

    func test_validator_rejectsNonEnglishStory() {
        let russian = "Семья гуляла по песчаному пляжу и смотрела, как волны накатывают на берег под ярким солнечным небом, а потом все вместе пошли домой пить горячий чай"
        let paragraph = russian.split(separator: " ").prefix(25).joined(separator: " ")
        XCTAssertThrowsError(try StoryValidator().validate(story(paragraphs: [paragraph, paragraph, paragraph]), for: request))
    }

    func test_validator_rejectsBadQuestions() {
        let sut = StoryValidator()
        XCTAssertThrowsError(try sut.validate(story(questions: [question(), question()]), for: request))
        XCTAssertThrowsError(try sut.validate(story(questions: [question(options: ["a", "b", "c"]), question(), question()]), for: request))
        XCTAssertThrowsError(try sut.validate(story(questions: [question(correct: 4), question(), question()]), for: request))
        XCTAssertThrowsError(try sut.validate(story(questions: [question(options: ["a", "A", "c", "d"]), question(), question()]), for: request))
    }

    func test_validator_dropsVocabularyWithBadParagraphIndex() throws {
        let vocab = [
            GeneratedStoryWord(lemma: "tide", contextMeaning: "m", paragraphIndex: 9),
            GeneratedStoryWord(lemma: "gather", contextMeaning: "m", paragraphIndex: 1),
        ]
        let result = try StoryValidator().validate(story(vocabulary: vocab), for: request)
        XCTAssertEqual(result.vocabulary.map(\.lemma), ["gather"])
    }

    func test_resilient_retriesOnceThenThrows() async {
        let stub = StubStory(results: [.success(story(title: "")), .success(story(title: "")), .success(story())])
        do {
            _ = try await ResilientStoryGenerator(primary: stub).generate(request)
            XCTFail("expected throw")
        } catch {}
        XCTAssertEqual(stub.calls, 2)
    }

    func test_resilient_returnsSecondAttempt() async throws {
        let stub = StubStory(results: [.success(story(title: "")), .success(story())])
        let result = try await ResilientStoryGenerator(primary: stub).generate(request)
        XCTAssertEqual(result.title, "The Trip")
        XCTAssertEqual(stub.calls, 2)
    }

    func test_resilient_retriesBrokenModelOutput() async throws {
        let stub = StubStory(results: [.failure(.generationFailed("truncated")), .success(story())])
        let result = try await ResilientStoryGenerator(primary: stub).generate(request)
        XCTAssertEqual(result.title, "The Trip")
    }

    func test_storyText_splitsParagraphsAndDropsHeadings() {
        let raw = "**A Day Out**\n\nTom *runs* home.\nHe is happy.\n\n---\n\n\"Hello,\" said Ann."
        XCTAssertEqual(StoryText.paragraphs(from: raw), ["Tom runs home.", "He is happy.", "\"Hello,\" said Ann."])
        XCTAssertEqual(StoryText.paragraphs(from: "# Title.\nText here."), ["Text here."])
        XCTAssertEqual(StoryText.paragraphs(from: "Title: The Sea\nText here."), ["Text here."])
        XCTAssertEqual(StoryText.paragraphs(from: "Only one line without a stop"), ["Only one line without a stop"])
        XCTAssertEqual(StoryText.paragraphs(from: " \n "), [])
    }

    func test_storyText_toleratedWordsMatchValidator() {
        XCTAssertEqual(StoryText.toleratedWords(for: request), 48...108)
        XCTAssertEqual(StoryText.wordCount(["one two", "three"]), 3)
    }

    func test_resilient_unavailableIsNotRetried() async {
        let stub = StubStory(results: [.failure(.unavailable(.osTooOld)), .success(story())])
        do {
            _ = try await ResilientStoryGenerator(primary: stub).generate(request)
            XCTFail("expected throw")
        } catch {
            XCTAssertEqual(error as? AIError, .unavailable(.osTooOld))
        }
        XCTAssertEqual(stub.calls, 1)
    }

    func test_resilient_rejectsTopicBeforeModelCall() async {
        let stub = StubStory(results: [.success(story())])
        let sut = ResilientStoryGenerator(primary: stub)
        var empty = request; empty.topic = " "
        var long = request; long.topic = String(repeating: "x", count: 201)
        do { _ = try await sut.generate(empty); XCTFail("expected throw") } catch {}
        do {
            _ = try await sut.generate(long)
            XCTFail("expected throw")
        } catch {
            XCTAssertEqual(error as? AIError, .inputTooLong(limit: 200))
        }
        XCTAssertEqual(stub.calls, 0)
    }

    func test_resilient_rejectsMoreThanFiveTargets() async {
        let stub = StubStory(results: [.success(story())])
        var many = request; many.targetLemmas = ["a", "b", "c", "d", "e", "f"]
        do {
            _ = try await ResilientStoryGenerator(primary: stub).generate(many)
            XCTFail("expected throw")
        } catch {}
        XCTAssertEqual(stub.calls, 0)
    }

    func test_unavailableNeverFabricates() async {
        let sut = UnavailableStoryGenerator(reason: .osTooOld)
        do {
            _ = try await sut.generate(request)
            XCTFail("expected throw")
        } catch {
            XCTAssertEqual(error as? AIError, .unavailable(.osTooOld))
        }
    }
}

private final class StubStory: StoryGeneratorService, @unchecked Sendable {
    let identifier = "stub"
    let promptVersion = "test"
    private var results: [Result<GeneratedStory, AIError>]
    private(set) var calls = 0

    init(results: [Result<GeneratedStory, AIError>]) { self.results = results }

    func availability(languageCode: String?) async -> AIAvailability { .available }
    func prewarm(for task: AITask) async {}

    func generate(_ request: StoryRequest) async throws -> GeneratedStory {
        calls += 1
        return try results.removeFirst().get()
    }
}
