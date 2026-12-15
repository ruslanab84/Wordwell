import Foundation

/// Decorator: input check → primary → validation. Invalid or broken output is regenerated up to `maxAttempts`.
/// Never cached: every story is generated fresh.
public final class ResilientStoryGenerator: StoryGeneratorService {
    public static let maxTopicCharacters = 200
    public static let maxTargetLemmas = 5

    private let primary: any StoryGeneratorService
    private let validator: StoryValidator
    private let maxAttempts: Int

    public init(primary: any StoryGeneratorService, validator: StoryValidator = StoryValidator(), maxAttempts: Int = 2) {
        self.primary = primary
        self.validator = validator
        self.maxAttempts = max(1, maxAttempts)
    }

    public var identifier: String { "resilient-story(\(primary.identifier))" }
    public var promptVersion: String { primary.promptVersion }

    public func availability(languageCode: String?) async -> AIAvailability {
        await primary.availability(languageCode: languageCode)
    }

    public func prewarm(for task: AITask) async {
        await primary.prewarm(for: task)
    }

    public func generate(_ request: StoryRequest) async throws -> GeneratedStory {
        let topic = request.topic.trimmed
        guard !topic.isEmpty else { throw AIError.invalidResponse("empty topic") }
        guard topic.count <= Self.maxTopicCharacters else { throw AIError.inputTooLong(limit: Self.maxTopicCharacters) }
        guard request.targetLemmas.count <= Self.maxTargetLemmas else { throw AIError.invalidResponse("too many target words") }

        var lastError = AIError.invalidResponse("no attempts")
        for _ in 0..<maxAttempts {
            do {
                return try validator.validate(try await primary.generate(request), for: request)
            } catch AIError.invalidResponse(let reason) {
                lastError = .invalidResponse(reason)
            } catch AIError.generationFailed(let reason) {
                // Truncated or undecodable output: another sample usually succeeds.
                lastError = .generationFailed(reason)
            }
        }
        throw lastError
    }
}
