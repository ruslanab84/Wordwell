import Foundation
import Testing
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
}
