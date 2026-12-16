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

    @Test func tapInsideMultiWordTargetResolvesToTarget() {
        let paragraph = "He gave up the plan quickly."
        let story = Story.fixture(paragraphs: [paragraph], words: [
            StoryWord(lemma: "give up", contextMeaning: "перестал", paragraphIndex: 0,
                      sentence: paragraph, surfaceForm: "gave up", isTarget: true)])
        let gave = (paragraph as NSString).range(of: "gave").location
        let up = (paragraph as NSString).range(of: "up").location
        #expect(StoryReading.storyWord(at: gave, paragraphIndex: 0, in: story)?.lemma == "give up")
        #expect(StoryReading.storyWord(at: up, paragraphIndex: 0, in: story)?.lemma == "give up")
        #expect(StoryReading.storyWord(at: 0, paragraphIndex: 0, in: story) == nil)
    }

    @Test func tapDoesNotMatchInsideAnotherWord() {
        let paragraph = "It was a great day to eat outside."
        let story = Story.fixture(paragraphs: [paragraph], words: [
            StoryWord(lemma: "eat", paragraphIndex: 0, sentence: paragraph, surfaceForm: "eat", isTarget: true)])
        let great = (paragraph as NSString).range(of: "great").location + 2
        #expect(StoryReading.storyWord(at: great, paragraphIndex: 0, in: story) == nil)
    }

    @Test func rangeOfFormPrefersWholeWord() {
        let paragraph = "It was a great day to eat outside."
        let word = StoryWord(lemma: "eat", paragraphIndex: 0, sentence: paragraph, surfaceForm: "eat", isTarget: true)
        #expect(StoryReading.range(of: word, in: paragraph) == NSRange(location: (paragraph as NSString).range(of: "eat outside").location, length: 3))
        let missing = StoryWord(lemma: "x", paragraphIndex: 0, sentence: "Nope.", surfaceForm: "x", isTarget: true)
        #expect(StoryReading.range(of: missing, in: paragraph) == nil)
    }

    @Test func sentenceContainingOffset() {
        let paragraph = "First one. Second one here! Third?"
        let offset = (paragraph as NSString).range(of: "here").location
        #expect(StoryReading.sentence(containing: offset, in: paragraph) == "Second one here!")
    }

    @Test func markSavedUpdatesExistingOrAppends() {
        let now = Date(timeIntervalSince1970: 100)
        let base = Story.fixture(paragraphs: ["A dog ran."], words: [
            StoryWord(lemma: "Run", paragraphIndex: 0, sentence: "A dog ran.", surfaceForm: "ran", isTarget: true)])
        let updated = StoryReading.markSaved(in: base, lemma: "run", wordID: "run-v", paragraphIndex: 0,
                                             sentence: "A dog ran.", surfaceForm: "ran", now: now)
        #expect(updated.words.count == 1)
        #expect(updated.words[0].wordID == "run-v" && updated.words[0].savedAt == now && updated.words[0].isTarget)
        let appended = StoryReading.markSaved(in: base, lemma: "dog", wordID: "dog-n", paragraphIndex: 0,
                                              sentence: "A dog ran.", surfaceForm: "dog", now: now)
        #expect(appended.words.count == 2)
        #expect(appended.words[1].isTarget == false && appended.words[1].savedAt == now)
    }

    @Test func exampleWrittenOnlyWhenEmpty() {
        let own = UserWordState(wordID: "x", personalExample: "My own.")
        #expect(StoryReading.withExampleIfEmpty(own, sentence: "From story.").personalExample == "My own.")
        let blank = UserWordState(wordID: "x", personalExample: "  ")
        #expect(StoryReading.withExampleIfEmpty(blank, sentence: "From story.").personalExample == "From story.")
    }

    @Test func spokenRangeMapsToParagraph() {
        let paragraphs = ["Hello there.", "Second para."]
        let joined = paragraphs.joined(separator: "\n\n") as NSString
        let r = StoryReading.locate(spoken: joined.range(of: "Second"), in: paragraphs)
        #expect(r?.paragraph == 1 && r?.range == NSRange(location: 0, length: 6))
        #expect(StoryReading.locate(spoken: NSRange(location: 12, length: 2), in: paragraphs) == nil)
    }

    @Test func sentenceKeepsAbbreviations() {
        let paragraph = "I met Mr. Smith at 5 p.m. today. He left."
        let offset = (paragraph as NSString).range(of: "Smith").location
        #expect(StoryReading.sentence(containing: offset, in: paragraph) == "I met Mr. Smith at 5 p.m. today.")
        let he = (paragraph as NSString).range(of: "left").location
        #expect(StoryReading.sentence(containing: he, in: paragraph) == "He left.")
    }

    @Test func markSavedPreservesExistingFields() {
        let t0 = Date(timeIntervalSince1970: 1), t1 = Date(timeIntervalSince1970: 2), t2 = Date(timeIntervalSince1970: 3)
        let base = Story.fixture(paragraphs: ["A dog ran."], words: [
            StoryWord(lemma: "run", wordID: "run-n", contextMeaning: "x", paragraphIndex: 0,
                      sentence: "A dog ran.", surfaceForm: "ran", isTarget: false, checkedAt: t1, savedAt: t0)])
        let w = StoryReading.markSaved(in: base, lemma: "run", wordID: "run-n", paragraphIndex: 0,
                                       sentence: "A dog ran.", surfaceForm: "ran", now: t2).words[0]
        #expect(w.wordID == "run-n" && w.savedAt == t0 && w.contextMeaning == "x" && w.checkedAt == t1 && !w.isTarget)
    }

    @Test func updateKeepsChangesFromOtherScreens() async throws {
        let stories = try LocalStoryRepository(inMemory: true)
        let story = Story.fixture(words: [StoryWord(lemma: "go", wordID: "go-v", paragraphIndex: 0,
            sentence: "She went home.", surfaceForm: "went", isTarget: true)])
        try await stories.save(story)
        _ = try await stories.update(id: story.id) { $0.words[0].checkedAt = Date(timeIntervalSince1970: 5) }
        _ = try await stories.update(id: story.id) { $0.readingParagraph = 0 }
        let saved = try #require(try await stories.story(id: story.id))
        #expect(saved.words[0].checkedAt == Date(timeIntervalSince1970: 5) && saved.readingParagraph == 0)
    }

    @Test func updateReturnsNilForMissingStory() async throws {
        let stories = try LocalStoryRepository(inMemory: true)
        #expect(try await stories.update(id: UUID()) { $0.title } == nil)
        #expect(try await stories.all().isEmpty)
    }

    @Test func storyDecodesWithoutAttempts() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Story.fixture())) as! [String: Any]
        json.removeValue(forKey: "attempts")
        let story = try JSONDecoder().decode(Story.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(story.attempts == nil)
    }

    @Test func readingTimeSkipsGlancesAndIdleScreens() {
        #expect(StoryReading.creditedSeconds(active: 9, wordCount: 90) == nil)
        #expect(StoryReading.creditedSeconds(active: 10, wordCount: 90) == 10)
        #expect(StoryReading.creditedSeconds(active: 95.7, wordCount: 90) == 95)
        // 30 words a minute is the slowest reading that counts; the rest is a screen left open.
        #expect(StoryReading.creditedSeconds(active: 3600, wordCount: 90) == 180)
        #expect(StoryReading.creditedSeconds(active: 60, wordCount: 0) == nil)
    }

    @Test func markSavedFillingNilIDTakesTappedPosition() {
        let base = Story.fixture(paragraphs: ["They light it.", "The light was warm."], words: [
            StoryWord(lemma: "light", paragraphIndex: 0, sentence: "They light it.", surfaceForm: "light", isTarget: true)])
        let w = StoryReading.markSaved(in: base, lemma: "light", wordID: "light-n", paragraphIndex: 1,
                                       sentence: "The light was warm.", surfaceForm: "light", now: .now).words[0]
        #expect(w.wordID == "light-n" && w.paragraphIndex == 1 && w.sentence == "The light was warm." && w.isTarget)
    }

    @Test func markSavedWithSameIDKeepsPosition() {
        let base = Story.fixture(paragraphs: ["They light it.", "The light was warm."], words: [
            StoryWord(lemma: "light", wordID: "light-v", paragraphIndex: 0, sentence: "They light it.", surfaceForm: "light", isTarget: true)])
        let w = StoryReading.markSaved(in: base, lemma: "light", wordID: "light-v", paragraphIndex: 1,
                                       sentence: "The light was warm.", surfaceForm: "Light", now: .now).words[0]
        #expect(w.paragraphIndex == 0 && w.sentence == "They light it." && w.surfaceForm == "light")
    }

    @Test func markSavedKeepsAnotherPartOfSpeechSeparate() {
        let base = Story.fixture(paragraphs: ["They run. A run is fun."], words: [
            StoryWord(lemma: "run", wordID: "run-v", paragraphIndex: 0, sentence: "They run.", surfaceForm: "run", isTarget: true)])
        let saved = StoryReading.markSaved(in: base, lemma: "run", wordID: "run-n", paragraphIndex: 0,
                                           sentence: "A run is fun.", surfaceForm: "run", now: .now)
        #expect(saved.words.map(\.wordID) == ["run-v", "run-n"])
        #expect(saved.words[0].savedAt == nil && saved.words[1].savedAt != nil)
    }
}
