#if canImport(FoundationModels)
import Foundation
import FoundationModels

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStoryWord {
    @Guide(description: "For a target word, exactly as given in TARGET WORDS; otherwise the word as used in the story")
    var lemma: String
    @Guide(description: "Short meaning of the word in this story context, in the required explanation language")
    var contextMeaning: String
    @Guide(description: "Zero-based index of the paragraph where the word is used")
    var paragraphIndex: Int
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStoryQuestion {
    @Guide(description: "A comprehension question grounded only in the story")
    var question: String
    @Guide(description: "Exactly four answer options, only one correct", .count(4))
    var options: [String]
    @Guide(description: "Zero-based index of the single correct option", .range(0...3))
    var correctIndex: Int
    @Guide(description: "One short sentence on why the correct option is right, in the required explanation language")
    var explanation: String
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GStory {
    @Guide(description: "A short story title")
    var title: String
    @Guide(description: "The story as coherent paragraphs, each a few sentences")
    var paragraphs: [String]
    @Guide(description: "An entry for every TARGET WORD (lemma exactly as given) plus up to 5 other useful words from the story")
    var vocabulary: [GStoryWord]
    @Guide(description: "Three to five comprehension questions", .count(3...5))
    var questions: [GStoryQuestion]
}
#endif
