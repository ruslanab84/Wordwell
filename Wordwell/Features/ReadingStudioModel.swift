import Foundation
import Observation
import WordwellAICore
import WordwellDomain

@MainActor
@Observable
final class ReadingStudioModel {
    enum Phase: Equatable {
        case idle, generating, success(UUID), cancelled, unavailable, error
    }

    private(set) var phase: Phase = .idle
    private(set) var dueWords: [WordEntry] = []
    private(set) var dueWordsLoaded = false

    private let generator: any StoryGeneratorService
    private let stories: any StoryRepository
    private let library: any WordLibraryRepository
    private let progress: any ProgressRepository
    private let dictionary: any DictionaryRepository
    private let settings: any LearningSettingsRepository
    private var task: Task<Void, Never>?

    init(
        generator: any StoryGeneratorService,
        stories: any StoryRepository,
        library: any WordLibraryRepository,
        progress: any ProgressRepository,
        dictionary: any DictionaryRepository,
        settings: any LearningSettingsRepository
    ) {
        self.generator = generator
        self.stories = stories
        self.library = library
        self.progress = progress
        self.dictionary = dictionary
        self.settings = settings
    }

    func loadDueWords() async {
        defer { dueWordsLoaded = true }
        guard let saved = try? await library.allSavedWords() else { return }
        var candidates: [(wordID: String, nextReviewAt: Date?)] = []
        for state in saved {
            let mastery = try? await progress.mastery(for: state.wordID)
            candidates.append((state.wordID, mastery?.nextReviewAt))
        }
        let weak = (try? await progress.weakQuizWordIDs(limit: 20)) ?? []
        let ids = DueWordSelector.select(candidates: candidates, weakIDs: weak, now: Date(), limit: 5)
        var entries: [WordEntry] = []
        for id in ids {
            if let entry = try? await dictionary.entry(id: id), !entry.senses.isEmpty {
                entries.append(entry)
            }
        }
        dueWords = entries
    }

    func generate(topic: String, level: WordwellDomain.CEFRLevel, length: StoryLength, targets: [WordEntry]) {
        guard phase != .generating, PremiumAccess.shared.canUse(.ai) else { return }
        phase = .generating
        task = Task { [weak self] in
            guard let self else { return }
            let result = await self.run(topic: topic, level: level, length: length, targets: targets)
            // Only a still-current task may write phase: cancel() cancels it, so a stale one is skipped.
            if !Task.isCancelled, self.phase == .generating { self.phase = result }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .cancelled
    }

    private func run(topic: String, level: WordwellDomain.CEFRLevel, length: StoryLength, targets: [WordEntry]) async -> Phase {
        do {
            let profile = try await settings.profile()
            let aiLevel = WordwellAICore.CEFRLevel(rawValue: level.rawValue) ?? .b1
            var seen = Set<String>()
            let targets = targets.filter { seen.insert($0.lemma.lowercased()).inserted }
            let lemmas = targets.map(\.lemma)
            let request = StoryRequest(
                topic: topic == StoryTopic.any ? "any everyday topic of your choice" : topic, level: aiLevel, wordRange: length.wordRange(for: level),
                targetLemmas: lemmas, explanationLanguageCode: profile.explanationLanguage)
            let generated = try await generator.generate(request)
            if Task.isCancelled { return .cancelled }

            let meanings = Dictionary(
                generated.vocabulary.map { ($0.lemma.lowercased(), $0.contextMeaning) },
                uniquingKeysWith: { first, _ in first })
            var taken = Set(lemmas.map { $0.lowercased() })
            let vocabulary = generated.vocabulary.filter { taken.insert($0.lemma.lowercased()).inserted }
            let matches = StoryWordLocator.locate(
                lemmas: lemmas + vocabulary.map(\.lemma), in: generated.paragraphs)
            var words: [StoryWord] = []
            for entry in targets {
                guard let m = matches[entry.lemma] else { continue }
                words.append(StoryWord(
                    lemma: entry.lemma, wordID: entry.id, contextMeaning: meanings[entry.lemma.lowercased()],
                    paragraphIndex: m.paragraphIndex,
                    sentence: m.sentence, surfaceForm: m.surfaceForm, isTarget: true))
            }
            for word in vocabulary {
                guard let m = matches[word.lemma] else { continue }
                words.append(StoryWord(
                    lemma: word.lemma, contextMeaning: word.contextMeaning,
                    paragraphIndex: m.paragraphIndex, sentence: m.sentence,
                    surfaceForm: m.surfaceForm, isTarget: false))
            }
            let now = Date()
            let story = Story(
                id: UUID(), title: generated.title, topic: topic, level: level, length: length,
                paragraphs: generated.paragraphs, words: words,
                questions: generated.questions.map {
                    StoryComprehensionQuestion(
                        question: $0.question, options: $0.options,
                        correctIndex: $0.correctIndex, explanation: $0.explanation)
                },
                missingTargetLemmas: lemmas.filter { matches[$0] == nil },
                status: .new, isFavorite: false, createdAt: now, updatedAt: now,
                generationVersion: generator.promptVersion)

            if Task.isCancelled { return .cancelled }
            try await stories.save(story)
            PremiumAccess.shared.consume(.ai)
            return .success(story.id)
        } catch is CancellationError {
            return .cancelled
        } catch AIError.cancelled {
            return .cancelled
        } catch AIError.unavailable {
            return .unavailable
        } catch {
            return .error
        }
    }
}
