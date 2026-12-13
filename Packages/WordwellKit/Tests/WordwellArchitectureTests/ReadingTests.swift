import Foundation
import Testing
import WordwellData
import WordwellDomain

extension Story {
    static func fixture(
        paragraphs: [String] = ["She went home."],
        createdAt: Date = .now,
        words: [StoryWord] = []
    ) -> Story {
        Story(
            id: UUID(), title: "Title", topic: "Everyday Life", level: .b1, length: .short,
            paragraphs: paragraphs, words: words, questions: [], missingTargetLemmas: [],
            status: .new, isFavorite: false, createdAt: createdAt, updatedAt: createdAt,
            generationVersion: "test"
        )
    }
}

@Suite struct ReadingTests {
    @Test func storyDecodesWithoutPlan2Fields() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Story.fixture(words: [
            StoryWord(lemma: "go", paragraphIndex: 0, sentence: "She went home.", surfaceForm: "went", isTarget: true)]))) as! [String: Any]
        json.removeValue(forKey: "readingParagraph")
        var words = json["words"] as! [[String: Any]]
        for i in words.indices { words[i].removeValue(forKey: "savedAt") }
        json["words"] = words
        let story = try JSONDecoder().decode(Story.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(story.readingParagraph == nil)
        #expect(story.words.allSatisfy { $0.savedAt == nil })
    }

    @Test func storyLengthRangesMatchSpec() {
        #expect(StoryLength.short.wordRange(for: .a1) == 60...90)
        #expect(StoryLength.medium.wordRange(for: .b2) == 220...320)
        #expect(StoryLength.long.wordRange(for: .c2) == 450...600)
    }

    @Test func wordCountCountsWordsAcrossParagraphs() {
        let story = Story.fixture(paragraphs: ["She went home.", "It was late, very late."])
        #expect(story.wordCount == 8)
    }

    @Test func fixtureProducesFreshIDs() {
        #expect(Story.fixture().id != Story.fixture().id)
    }

    @Test func dueSelectorPrefersWeakThenOldestDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let ids = DueWordSelector.select(candidates: [
            ("a", now.addingTimeInterval(-10)), ("b", now.addingTimeInterval(-500)),
            ("c", now.addingTimeInterval(60)), ("d", now.addingTimeInterval(-100)),
        ], weakIDs: ["d", "zzz"], now: now, limit: 2)
        #expect(ids == ["d", "b"])
    }

    @Test func dueSelectorDedupsAndTreatsNilAsDue() {
        let now = Date.now
        let ids = DueWordSelector.select(candidates: [("a", nil), ("a", nil), ("b", now.addingTimeInterval(-1))],
                                         weakIDs: [], now: now)
        #expect(ids == ["a", "b"])
    }

    @Test func storyRepositoryUpsertsListsNewestFirstAndDeletes() async throws {
        let repo = try LocalStoryRepository(inMemory: true)
        var old = Story.fixture(createdAt: .distantPast)
        let new = Story.fixture(createdAt: .now)
        try await repo.save(old)
        try await repo.save(new)
        old.isFavorite = true
        try await repo.save(old)
        let all = try await repo.all()
        #expect(all.map(\.id) == [new.id, old.id])
        #expect(all.last?.isFavorite == true)
        try await repo.delete(id: new.id)
        #expect(try await repo.story(id: new.id) == nil)
        #expect(try await repo.all().count == 1)
    }

    @Test func storyRepositoryRoundTripsWordsAndQuestions() async throws {
        let repo = try LocalStoryRepository(inMemory: true)
        let story = Story.fixture(words: [.init(
            lemma: "go", wordID: "go.v", contextMeaning: nil, paragraphIndex: 0,
            sentence: "She went home.", surfaceForm: "went", isTarget: true, checkedAt: nil)])
        try await repo.save(story)
        #expect(try await repo.story(id: story.id) == story)
    }
}
