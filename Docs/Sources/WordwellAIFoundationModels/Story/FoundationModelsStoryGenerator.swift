#if canImport(FoundationModels)
import Foundation
import FoundationModels
import WordwellAICore

/// On-device story generation. Always wrap in `ResilientStoryGenerator` (validation + regeneration).
@available(iOS 26.0, macOS 26.0, *)
public final class FoundationModelsStoryGenerator: StoryGeneratorService {
    public let identifier = "apple.on-device.story"
    public var promptVersion: String { StoryPrompts.version }

    public init() {}

    public func availability(languageCode: String?) async -> AIAvailability {
        FMAvailability.current(languageCode: languageCode)
    }

    public func prewarm(for task: AITask) async {}

    public func generate(_ request: StoryRequest) async throws -> GeneratedStory {
        do {
            try FMAvailability.require(languageCode: nil)
            let paragraphs = try await writeText(request)
            let story = try await LanguageModelSession(instructions: StoryPrompts.studyInstructions).respond(
                to: StoryPrompts.studyPrompt(for: request, paragraphs: paragraphs),
                generating: GStoryStudy.self,
                options: StoryPrompts.options).content
            return GeneratedStory(
                title: story.title,
                paragraphs: paragraphs,
                vocabulary: story.vocabulary.map { word in
                    GeneratedStoryWord(
                        lemma: word.lemma, contextMeaning: word.contextMeaning,
                        paragraphIndex: paragraphs.firstIndex { $0.localizedCaseInsensitiveContains(word.lemma) } ?? 0)
                },
                questions: story.questions.map {
                    let options = ([$0.correctAnswer] + $0.wrongAnswers).shuffled()
                    return GeneratedStoryQuestion(
                        question: $0.question, options: options,
                        correctIndex: options.firstIndex(of: $0.correctAnswer) ?? 0, explanation: $0.explanation)
                })
        } catch {
            throw FMErrorMapper.map(error)
        }
    }

    /// Text only, re-sampled here because a wrong length is cheap to catch before the vocabulary and questions step.
    private func writeText(_ request: StoryRequest) async throws -> [String] {
        let tolerated = StoryText.toleratedWords(for: request)
        var words = 0
        for _ in 0..<3 {
            let raw = try await LanguageModelSession(instructions: StoryPrompts.storyInstructions(for: request.level))
                .respond(to: StoryPrompts.storyPrompt(for: request), options: StoryPrompts.options).content
            let paragraphs = StoryText.paragraphs(from: raw)
            words = StoryText.wordCount(paragraphs)
            if tolerated.contains(words) { return paragraphs }
        }
        throw AIError.invalidResponse("story length \(words) outside \(tolerated)")
    }
}
#endif
