#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStoryWord {
    @Guide(description: "For a target word, exactly as given in TARGET WORDS; otherwise the word as used in the story")
    var lemma: String
    @Guide(description: "Definition in at most 10 words as used in this story, only in the required explanation language")
    var contextMeaning: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStoryQuestion {
    @Guide(description: "A comprehension question grounded only in the story")
    var question: String
    // Answers, not indices: the model miscounts option positions, so code shuffles and computes the index.
    @Guide(description: "The single correct answer, a short phrase")
    var correctAnswer: String
    @Guide(description: "Three clearly wrong answers, similar in length to the correct one", .count(3))
    var wrongAnswers: [String]
    @Guide(description: "One short sentence on why the correct answer is right, in the required explanation language")
    var explanation: String
}

/// Everything about a finished story except its text, which is generated first as plain text.
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStoryStudy {
    @Guide(description: "A short story title")
    var title: String
    @Guide(description: "An entry for every TARGET WORD (lemma exactly as given) plus up to 5 other useful words from the story", .maximumCount(8))
    var vocabulary: [GStoryWord]
    @Guide(description: "Three to five comprehension questions", .count(3...5))
    var questions: [GStoryQuestion]
}
#endif
