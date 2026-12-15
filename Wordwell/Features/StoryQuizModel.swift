import Foundation
import Observation
import WordwellDomain

/// Runs one story's quiz: understanding first, then words. Only the first answer to a word in this story is counted.
@MainActor
@Observable
final class StoryQuizModel {
    enum Phase {
        case loading, failed, empty, question, results
    }

    enum Question {
        case comprehension(StoryComprehensionQuestion)
        case word(StoryWordQuestion)

        var options: [String] {
            switch self {
            case .comprehension(let question): question.options
            case .word(let question): question.options
            }
        }

        var correctIndex: Int {
            switch self {
            case .comprehension(let question): question.correctIndex
            case .word(let question): question.correctIndex
            }
        }
    }

    private(set) var phase: Phase = .loading
    private(set) var questions: [Question] = []
    private(set) var index = 0
    private(set) var selected: Int?
    private(set) var isSaving = false
    /// Words checked in this story before they were answered in this run.
    private(set) var alreadyCounted: Set<String> = []
    private(set) var attempt: StoryQuizAttempt?
    private(set) var attemptSaved = true
    private(set) var nextReviews: [String: Date] = [:]
    var saveFailed = false

    private let id: UUID
    private let stories: any StoryRepository
    private let progress: any ProgressRepository
    private let library: any WordLibraryRepository
    private let dictionary: any DictionaryRepository
    private let commonWords: @Sendable () -> [CommonWord]
    private var isBuilding = false
    private var comprehensionCorrect = 0
    private var wordResults: [StoryWordResult] = []
    private var startedAt = Date.now

    /// `commonWords` is an autoclosure because the catalog is a file, read off the main actor when the quiz loads.
    init(
        id: UUID,
        stories: any StoryRepository,
        progress: any ProgressRepository,
        library: any WordLibraryRepository,
        dictionary: any DictionaryRepository,
        commonWords: @autoclosure @escaping @Sendable () -> [CommonWord]
    ) {
        self.id = id
        self.stories = stories
        self.progress = progress
        self.library = library
        self.dictionary = dictionary
        self.commonWords = commonWords
    }

    /// Does nothing once a run has started, so coming back to the screen keeps the current question.
    func load() async {
        switch phase {
        // Own task: leaving the screen cancels `.task`, which would turn a half-done load into a failure.
        case .loading, .failed: await Task { await build() }.value
        case .empty, .question, .results: break
        }
    }

    func restart() async {
        guard phase == .results else { return }
        await build()
    }

    private func build() async {
        guard !isBuilding else { return }
        isBuilding = true
        defer { isBuilding = false }
        phase = .loading
        do {
            var built: [Question] = []
            var counted: Set<String> = []
            if let story = try await stories.story(id: id) {
                built = StoryQuiz.comprehension(in: story).map(Question.comprehension)
                let savedIDs = try await library.allSavedWords().map(\.wordID)
                let words = StoryQuiz.words(in: story, savedIDs: Set(savedIDs))
                let pool = words.isEmpty ? [] : try await optionPool(savedIDs: savedIDs)
                for word in words {
                    guard let wordID = word.wordID, let entry = try await dictionary.entry(id: wordID),
                          let question = StoryQuiz.question(for: word, entry: entry, pool: pool) else { continue }
                    built.append(.word(question))
                }
                counted = Set(story.words.filter { $0.checkedAt != nil }.compactMap(\.wordID))
            }
            questions = built
            alreadyCounted = counted
            index = 0
            selected = nil
            comprehensionCorrect = 0
            wordResults = []
            attempt = nil
            nextReviews = [:]
            startedAt = .now
            phase = built.isEmpty ? .empty : .question
        } catch {
            phase = .failed
        }
    }

    /// The learner's own words first, then common ones.
    private func optionPool(savedIDs: [String]) async throws -> [StoryWordOption] {
        var pool: [StoryWordOption] = []
        for wordID in savedIDs.shuffled().prefix(30) {
            guard let entry = try await dictionary.entry(id: wordID) else { continue }
            pool.append(StoryWordOption(word: entry.word, partOfSpeech: entry.partOfSpeech))
        }
        let commonWords = commonWords
        return pool + (await Task.detached {
            commonWords().shuffled().compactMap { word in
                word.partOfSpeech.map { StoryWordOption(word: word.word, partOfSpeech: $0) }
            }
        }.value)
    }

    func answer(_ option: Int) async {
        guard phase == .question, !isSaving, selected == nil else { return }
        let isCorrect = option == questions[index].correctIndex
        switch questions[index] {
        case .comprehension:
            if isCorrect { comprehensionCorrect += 1 }
        case .word(let question):
            isSaving = true
            defer { isSaving = false }
            let wordID = question.wordID
            let now = Date.now
            let seconds = min(max(Int(now.timeIntervalSince(startedAt)), 1), 120)
            let claimed: Bool?
            do {
                // Marked before recording: if the app quits in between, the word stays due but is never counted twice.
                claimed = try await stories.update(id: id) { StoryQuiz.claim(wordID: wordID, in: &$0, now: now) }
            } catch {
                saveFailed = true
                return
            }
            if claimed == true {
                do {
                    try await progress.recordQuizAnswer(QuizAnswerEvent(
                        wordID: wordID, answeredAt: now, isCorrect: isCorrect, durationSeconds: seconds))
                } catch {
                    _ = try? await stories.update(id: id) { StoryQuiz.release(wordID: wordID, in: &$0) }
                    saveFailed = true
                    return
                }
            } else if claimed == false {
                alreadyCounted.insert(wordID)
            }
            // nil: the story was deleted, so the answer is practice only.
            wordResults.append(StoryWordResult(
                wordID: wordID, lemma: question.lemma, isCorrect: isCorrect, isCounted: claimed == true))
        }
        selected = option
    }

    func next() async {
        guard phase == .question, !isSaving, selected != nil else { return }
        if index + 1 < questions.count {
            index += 1
            selected = nil
            startedAt = .now
            return
        }
        isSaving = true
        defer { isSaving = false }
        let finished = StoryQuizAttempt(
            id: UUID(), completedAt: .now, comprehensionCorrect: comprehensionCorrect,
            comprehensionTotal: questions.count - wordResults.count, words: wordResults)
        let saved: Void? = try? await stories.update(id: id) { $0.attempts = ($0.attempts ?? []) + [finished] }
        for word in wordResults where word.isCounted {
            nextReviews[word.wordID] = (try? await progress.mastery(for: word.wordID))?.nextReviewAt
        }
        attemptSaved = saved != nil
        attempt = finished
        phase = .results
    }
}
