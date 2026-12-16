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
        #expect(q.options.filter { $0 != "lantern" } == ["book", "river", "garden"])
    }

    @Test func distractorsSkipCaseDuplicatesAndSentenceWords() throws {
        let messy = ["Lantern", "LAMP", "book", "BOOK", "Saw", "river", "garden", "family"]
            .map { StoryWordOption(word: $0, partOfSpeech: .noun) }
        let q = try #require(StoryQuiz.question(for: word("lantern", id: "lantern-id", sentence: "She saw a lantern."),
                                                entry: entry("lantern", synonyms: ["lamp"]), pool: messy))
        #expect(q.options.filter { $0 != "lantern" } == ["book", "river", "garden"])
    }

    @Test func noQuestionWithoutDefinitionOrWordInSentence() {
        let noSenses = WordEntry(id: "x", word: "lantern", lemma: "lantern", partOfSpeech: .noun, senses: [])
        #expect(StoryQuiz.question(for: word("lantern", id: "x"), entry: noSenses, pool: pool) == nil)
        #expect(StoryQuiz.question(for: word("lantern", id: "x"), entry: entry("lantern", definition: ""), pool: pool) == nil)
        #expect(StoryQuiz.question(for: word("lantern", id: "x", sentence: "She saw a lamp."),
                                   entry: entry("lantern"), pool: pool) == nil)
        #expect(StoryQuiz.question(for: word("lantern", id: "x", sentence: "She saw lanterns."),
                                   entry: entry("lantern"), pool: pool) == nil)
    }

    @Test func gapAndHintHideInflectedForms() throws {
        let w = word("lantern", id: "lantern-id", sentence: "The lantern lit the lanterns.")
        let q = try #require(StoryQuiz.question(for: w, entry: entry("lantern", definition: "a Lantern or two lanterns"), pool: pool))
        #expect(q.prompt == "The _____ lit the _____.")
        #expect(q.hint == "a _____ or two _____")
    }

    @Test func irregularFormMasksBaseForm() throws {
        let verbs = ["run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(for: word("see", id: "s", sentence: "She saw it and will see more, seeing all.", form: "saw"),
                                                entry: entry("see", .verb, definition: "to see; seeing is believing"), pool: verbs))
        #expect(q.prompt == "She _____ it and will _____ more, _____ all.")
        #expect(q.hint == "to _____; _____ is believing")
    }

    @Test func multiwordFormIsMasked() throws {
        let verbs = ["run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(for: word("give up", id: "g", sentence: "He gave up. They give up too.", form: "gave up"),
                                                entry: entry("give up", .verb, definition: "to give up hope"), pool: verbs))
        #expect(q.prompt == "He _____. They _____ too.")
        #expect(q.hint == "to _____ hope")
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

    @Test func distractorsSkipWordsUsedInHintOrSentenceInflections() throws {
        let verbs = ["jump", "leap", "run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let hop = word("hop", id: "hop-id", sentence: "He will hop home.", form: "hop")
        let q = try #require(StoryQuiz.question(for: hop, entry: entry("hop", .verb, definition: "jump lightly"), pool: verbs))
        #expect(q.options.filter { $0 != "hop" } == ["leap", "run", "eat"])
        let inflected = try #require(StoryQuiz.question(for: hop, entry: entry("hop", .verb, definition: "keep jumping about"), pool: verbs))
        #expect(inflected.options.filter { $0 != "hop" } == ["leap", "run", "eat"])
        let plural = word("lantern", id: "l", sentence: "She saw books and a lantern.")
        let q2 = try #require(StoryQuiz.question(for: plural, entry: entry("lantern"), pool: pool))
        #expect(q2.options.filter { $0 != "lantern" } == ["river", "garden", "lamp"])
    }

    @Test func multiwordAndSilentEFormsMaskSuffixes() throws {
        let verbs = ["run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(
            for: word("give up", id: "g", sentence: "He gave up. She gives up, giving up, gave in.", form: "gave up"),
            entry: entry("give up", .verb, definition: "to give up, giving in, or give way"), pool: verbs))
        #expect(q.prompt == "He _____. She _____, _____, gave in.")
        #expect(q.hint == "to _____, giving in, or give way")
        let m = try #require(StoryQuiz.question(
            for: word("make", id: "m", sentence: "They make it. Making it is fun.", form: "make"),
            entry: entry("make", .verb, definition: "making things; makes, made, maker"), pool: verbs))
        #expect(m.prompt == "They _____ it. _____ it is fun.")
        #expect(m.hint == "_____ things; _____, made, maker")
    }

    @Test(arguments: [
        ("run", "run", "They run. Running is fun; he runs.", "They _____. _____ is fun; he _____."),
        ("stop", "stopped", "He stopped, stopping here, and stops.", "He _____, _____ here, and _____."),
        ("carry", "carried", "She carried it. He carries more.", "She _____ it. He _____ more."),
        ("hope", "hope", "I hope so. We hoped and were hoping.", "I _____ so. We _____ and were _____."),
        ("lie", "lie", "They lie there, lying still.", "They _____ there, _____ still."),
        ("ice cream", "ice cream", "An ice cream shop sells ice creams.", "An _____ shop sells _____."),
        ("bee", "bee", "The bee was being chased by bees.", "The _____ was being chased by _____."),
        ("see", "see", "I see a seed.", "I _____ a seed."),
        ("play", "play", "They play. She plays and played.", "They _____. She _____ and _____."),
    ])
    func spellingChangesAreMasked(lemma: String, form: String, sentence: String, prompt: String) throws {
        let q = try #require(StoryQuiz.question(for: word(lemma, id: "x", sentence: sentence, form: form),
                                                entry: entry(lemma), pool: pool))
        #expect(q.prompt == prompt)
    }

    @Test func distractorsSkipHintWordsWithSpellingChanges() throws {
        let verbs = ["bake", "run", "carry", "eat", "speak", "walk"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(
            for: word("hop", id: "h", sentence: "He will hop home.", form: "hop"),
            entry: entry("hop", .verb, definition: "baked, running or carried"), pool: verbs))
        #expect(q.options.filter { $0 != "hop" } == ["eat", "speak", "walk"])
    }

    @Test func blankFormGivesNoQuestion() {
        #expect(StoryQuiz.question(for: word("a", id: "a", form: " "), entry: entry("a"), pool: pool) == nil)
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
        #expect(StoryQuiz.comprehension(in: story) == [story.questions[0]])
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
