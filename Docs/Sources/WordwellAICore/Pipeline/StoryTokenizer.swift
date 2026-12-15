import Foundation
import NaturalLanguage

public struct StoryToken: Equatable, Sendable {
    /// UTF-16 offset/length (compatible with `NSRange` and `AVSpeechSynthesizer`).
    public let offset: Int
    public let length: Int
    public let surface: String
    /// Lowercased lemma; `surface.lowercased()` when untagged.
    public let lemma: String
    /// `NLTag.rawValue` ("Noun", "Verb", ...).
    public let lexicalClass: String?
}

/// Word tokens of a paragraph for tap targets: no punctuation, no whitespace.
public enum StoryTokenizer {
    public static func tokens(in paragraph: String) -> [StoryToken] {
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
        tagger.string = paragraph
        tagger.setLanguage(.english, range: paragraph.startIndex..<paragraph.endIndex)
        var result: [StoryToken] = []
        tagger.enumerateTags(
            in: paragraph.startIndex..<paragraph.endIndex, unit: .word, scheme: .lexicalClass,
            options: [.omitPunctuation, .omitWhitespace, .joinContractions]
        ) { classTag, range in
            let surface = String(paragraph[range])
            let ns = NSRange(range, in: paragraph)
            let previous = result.last.map { ($0.surface, $0.lexicalClass.map(NLTag.init(rawValue:))) }
            let lemma = IrregularVerbs.baseForm(of: surface, lexicalClass: classTag, after: previous)
                ?? tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue
            result.append(StoryToken(
                offset: ns.location, length: ns.length, surface: surface,
                lemma: (lemma ?? surface).lowercased(), lexicalClass: classTag?.rawValue))
            return true
        }
        return result
    }
}
