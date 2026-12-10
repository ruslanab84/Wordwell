import Foundation

/// Generates a short graded reading story with vocabulary and comprehension questions.
/// Separate from `LearningAI`; implementations must not cache (every story is new).
public protocol StoryGeneratorService: AIProvider {
    func generate(_ request: StoryRequest) async throws -> GeneratedStory
}
