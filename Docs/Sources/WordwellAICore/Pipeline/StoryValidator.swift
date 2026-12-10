import Foundation
import NaturalLanguage

/// Structural checks only. Word count tolerates ±20% because the model cannot count words exactly.
public struct StoryValidator: Sendable {
    public init() {}

    public func validate(_ story: GeneratedStory, for request: StoryRequest) throws -> GeneratedStory {
        let title = story.title.trimmed
        let paragraphs = story.paragraphs.map(\.trimmed)
        guard !title.isEmpty else { throw AIError.invalidResponse("empty title") }
        guard !paragraphs.isEmpty, !paragraphs.contains(where: \.isEmpty) else { throw AIError.invalidResponse("empty paragraph") }

        let words = paragraphs.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
        let tolerated = Int(Double(request.wordRange.lowerBound) * 0.8)...Int(Double(request.wordRange.upperBound) * 1.2)
        guard tolerated.contains(words) else { throw AIError.invalidResponse("story length \(words) outside \(tolerated)") }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(paragraphs.joined(separator: " "))
        guard recognizer.dominantLanguage == .english else { throw AIError.invalidResponse("story is not English") }

        let questions = try story.questions.map(validate)
        guard (3...5).contains(questions.count) else { throw AIError.invalidResponse("need 3-5 questions") }

        let vocabulary = story.vocabulary.compactMap { word -> GeneratedStoryWord? in
            let lemma = word.lemma.trimmed
            guard !lemma.isEmpty, paragraphs.indices.contains(word.paragraphIndex) else { return nil }
            return GeneratedStoryWord(lemma: lemma, contextMeaning: word.contextMeaning.trimmed, paragraphIndex: word.paragraphIndex)
        }
        return GeneratedStory(title: title, paragraphs: paragraphs, vocabulary: vocabulary, questions: questions)
    }

    private func validate(_ question: GeneratedStoryQuestion) throws -> GeneratedStoryQuestion {
        let text = question.question.trimmed
        let explanation = question.explanation.trimmed
        let options = question.options.map(\.trimmed)
        guard !text.isEmpty, !explanation.isEmpty else { throw AIError.invalidResponse("empty question text") }
        guard options.count == 4, !options.contains(where: \.isEmpty),
              Set(options.map { $0.lowercased() }).count == 4 else { throw AIError.invalidResponse("need 4 distinct options") }
        guard (0..<4).contains(question.correctIndex) else { throw AIError.invalidResponse("bad correct index") }
        return GeneratedStoryQuestion(question: text, options: options, correctIndex: question.correctIndex, explanation: explanation)
    }
}
