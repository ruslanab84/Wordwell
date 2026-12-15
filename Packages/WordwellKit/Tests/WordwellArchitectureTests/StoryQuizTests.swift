import Foundation
import Testing
import WordwellDomain

@Suite struct StoryQuizTests {
    private let pool = ["book", "river", "garden", "lamp", "family"].map { StoryWordOption(word: $0, partOfSpeech: .noun) }
        + [StoryWordOption(word: "run", partOfSpeech: .verb)]

    private func entry(_ word: String, _ pos: PartOfSpeech = .noun, definition: String = "a light in a case",
                       synonyms: [String] = []) -> WordEntry {
        WordEntry(id: "\(word)-id", word: word, lemma: word, partOfSpeech: pos,
                  senses: [DefinitionSense(id: "s", definition: definition, examples: [])], synonyms: synonyms)
    }

    private func word(_ lemma: String, id: String?, sentence: String = "She saw a lantern.", form: String = "lantern",
                      target: Bool = true, savedAt: Date? = nil) -> StoryWord {
        StoryWord(lemma: lemma, wordID: id, paragraphIndex: 0, sentence: sentence, surfaceForm: form,
                  isTarget: target, savedAt: savedAt)
    }

    @Test func questionHasFourOptionsOfTheSameKind() throws {
        let q = try #require(StoryQuiz.question(for: word("lantern", id: "lantern-id"),
                                                entry: entry("lantern", synonyms: ["lamp"]), pool: pool))
        #expect(q.prompt == "She saw a _____.")
        #expect(q.options.count == 4 && Set(q.options).count == 4)
        #expect(q.options[q.correctIndex] == "lantern")
        #expect(!q.options.contains("run") && !q.options.contains("lamp"))
        #expect(q.hint == "a light in a case")
    }

    @Test func optionIsBaseFormWhenTextIsInflected() throws {
        let verbs = ["run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(for: word("see", id: "see-id", form: "saw"),
                                                entry: entry("see", .verb, definition: "perceive by sight"), pool: verbs))
        #expect(q.prompt == "She _____ a lantern." && q.options[q.correctIndex] == "see")
        #expect(!q.options.contains("saw") && q.sentence == "She saw a lantern.")
    }

    @Test func gapHidesEveryOccurrence() throws {
        let w = word("lantern", id: "lantern-id", sentence: "The lantern lit the other lantern.")
        let q = try #require(StoryQuiz.question(for: w, entry: entry("lantern"), pool: pool))
        #expect(q.prompt == "The _____ lit the other _____.")
    }

    @Test func noQuestionWithoutThreeHonestDistractors() {
        #expect(StoryQuiz.question(for: word("lantern", id: "lantern-id"), entry: entry("lantern"),
                                   pool: Array(pool.prefix(2))) == nil)
    }

    @Test func wordsSkipRemovedUnlinkedAndDuplicates() {
        let story = Story.fixture(words: [
            word("a", id: "a"), word("removed", id: "removed"), word("unlinked", id: nil),
            word("plain", id: "plain", target: false), word("saved", id: "saved", target: false, savedAt: .now),
            word("a", id: "a"),
        ])
        #expect(StoryQuiz.words(in: story, savedIDs: ["a", "plain", "saved"]).map(\.lemma) == ["a", "saved"])
    }

    @Test func onlyFirstAnswerIsClaimed() {
        var story = Story.fixture(words: [word("a", id: "a")])
        #expect(StoryQuiz.claim(wordID: "a", in: &story, now: .now))
        #expect(!StoryQuiz.claim(wordID: "a", in: &story, now: .now))
        #expect(!StoryQuiz.claim(wordID: "missing", in: &story, now: .now))
    }

    @Test func releaseAllowsAnotherFirstAnswer() {
        var story = Story.fixture(words: [word("a", id: "a")])
        _ = StoryQuiz.claim(wordID: "a", in: &story, now: .now)
        StoryQuiz.release(wordID: "a", in: &story)
        #expect(StoryQuiz.claim(wordID: "a", in: &story, now: .now))
    }

    @Test func comprehensionDropsBrokenQuestions() {
        func q(_ options: [String], _ index: Int) -> StoryComprehensionQuestion {
            StoryComprehensionQuestion(question: "Q", options: options, correctIndex: index, explanation: "E")
        }
        var story = Story.fixture()
        story.questions = [q(["a", "b", "c", "d"], 3), q(["a", "b", "c", "d"], 4), q(["a", "a", "c", "d"], 0), q(["a", "b"], 0)]
        #expect(StoryQuiz.comprehension(in: story).count == 1)
    }

    @Test func statsUseFirstAttemptOfCompletedStories() {
        func attempt(_ correct: Int) -> StoryQuizAttempt {
            StoryQuizAttempt(id: UUID(), completedAt: .now, comprehensionCorrect: correct, comprehensionTotal: 4, words: [])
        }
        var done = Story.fixture(paragraphs: ["She went home."])
        done.status = .completed
        done.attempts = [attempt(3), attempt(4)]
        let stats = StoryStats(stories: [done, Story.fixture()])
        #expect(stats == StoryStats(storiesCompleted: 1, wordsRead: 3, comprehensionPercent: 75))
        #expect(StoryStats(stories: []).comprehensionPercent == nil)
    }
}
