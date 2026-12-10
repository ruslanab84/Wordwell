import Foundation

public struct StoryRequest: Sendable, Hashable {
    public var topic: String
    public var level: CEFRLevel
    public var wordRange: ClosedRange<Int>
    public var targetLemmas: [String]
    /// BCP-47 code for explanations (context meanings, answer explanations); nil = English.
    public var explanationLanguageCode: String?

    public init(topic: String, level: CEFRLevel, wordRange: ClosedRange<Int>, targetLemmas: [String], explanationLanguageCode: String? = nil) {
        self.topic = topic
        self.level = level
        self.wordRange = wordRange
        self.targetLemmas = targetLemmas
        self.explanationLanguageCode = explanationLanguageCode
    }
}

public struct GeneratedStoryWord: Sendable, Hashable {
    public var lemma: String
    public var contextMeaning: String
    public var paragraphIndex: Int

    public init(lemma: String, contextMeaning: String, paragraphIndex: Int) {
        self.lemma = lemma
        self.contextMeaning = contextMeaning
        self.paragraphIndex = paragraphIndex
    }
}

public struct GeneratedStoryQuestion: Sendable, Hashable {
    public var question: String
    public var options: [String]
    public var correctIndex: Int
    public var explanation: String

    public init(question: String, options: [String], correctIndex: Int, explanation: String) {
        self.question = question
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
    }
}

public struct GeneratedStory: Sendable, Hashable {
    public var title: String
    public var paragraphs: [String]
    public var vocabulary: [GeneratedStoryWord]
    public var questions: [GeneratedStoryQuestion]

    public init(title: String, paragraphs: [String], vocabulary: [GeneratedStoryWord], questions: [GeneratedStoryQuestion]) {
        self.title = title
        self.paragraphs = paragraphs
        self.vocabulary = vocabulary
        self.questions = questions
    }
}
