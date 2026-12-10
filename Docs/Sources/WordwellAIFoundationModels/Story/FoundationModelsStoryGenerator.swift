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
            let session = LanguageModelSession(instructions: StoryPrompts.instructions)
            let story = try await session.respond(
                to: StoryPrompts.prompt(for: request),
                generating: GStory.self,
                options: StoryPrompts.options).content
            return GeneratedStory(
                title: story.title,
                paragraphs: story.paragraphs,
                vocabulary: story.vocabulary.map {
                    GeneratedStoryWord(lemma: $0.lemma, contextMeaning: $0.contextMeaning, paragraphIndex: $0.paragraphIndex)
                },
                questions: story.questions.map {
                    GeneratedStoryQuestion(question: $0.question, options: $0.options, correctIndex: $0.correctIndex, explanation: $0.explanation)
                })
        } catch {
            throw FMErrorMapper.map(error)
        }
    }
}
#endif
