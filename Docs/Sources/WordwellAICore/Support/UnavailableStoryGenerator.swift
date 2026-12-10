import Foundation

/// Null provider: reports unavailability and never fabricates a story.
public struct UnavailableStoryGenerator: StoryGeneratorService {
    public let reason: AIUnavailabilityReason
    public let identifier = "unavailable"
    public let promptVersion = "none"

    public init(reason: AIUnavailabilityReason) {
        self.reason = reason
    }

    public func availability(languageCode: String?) async -> AIAvailability { .unavailable(reason) }
    public func prewarm(for task: AITask) async {}

    public func generate(_ request: StoryRequest) async throws -> GeneratedStory {
        throw AIError.unavailable(reason)
    }
}
