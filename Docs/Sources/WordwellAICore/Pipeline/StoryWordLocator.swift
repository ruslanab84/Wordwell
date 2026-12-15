import Foundation
import NaturalLanguage

public struct StoryWordMatch: Sendable, Hashable {
    public let lemma: String
    public let paragraphIndex: Int
    /// Exact sentence text from the paragraph (surrounding whitespace trimmed).
    public let sentence: String
    /// Exact substring of `sentence`, original casing, without surrounding punctuation.
    public let surfaceForm: String
}

/// On-device lookup of target lemmas (any inflection) in generated story text.
public enum StoryWordLocator {
    /// Key is the lemma as passed in; lemmas not found are absent. First occurrence wins.
    public static func locate(lemmas: [String], in paragraphs: [String]) -> [String: StoryWordMatch] {
        var found: [String: StoryWordMatch] = [:]
        let wanted = lemmas.map { ($0, $0.lowercased().split(separator: " ").map(String.init)) }
            .filter { !$0.1.isEmpty }

        for (index, paragraph) in paragraphs.enumerated() {
            for sentenceRange in sentenceRanges(in: paragraph) {
                let sentence = String(paragraph[sentenceRange])
                let tokens = tokens(in: sentence)
                for (lemma, parts) in wanted where found[lemma] == nil {
                    guard let surface = firstRun(of: parts, in: tokens, sentence: sentence) else { continue }
                    found[lemma] = StoryWordMatch(
                        lemma: lemma, paragraphIndex: index, sentence: sentence, surfaceForm: surface)
                }
            }
        }
        return found
    }

    private struct Token {
        let range: Range<String.Index>
        let keys: Set<String>  // lowercased lemma and lowercased token itself
    }

    private static func sentenceRanges(in text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).compactMap { range in
            let s = text[range]
            guard let first = s.firstIndex(where: { !$0.isWhitespace }),
                  let last = s.lastIndex(where: { !$0.isWhitespace }) else { return nil }
            return first..<s.index(after: last)
        }
    }

    private static func tokens(in sentence: String) -> [Token] {
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
        tagger.string = sentence
        var result: [Token] = []
        var previous: (word: String, lexicalClass: NLTag?)?
        tagger.enumerateTags(
            in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lemma,
            options: [.omitPunctuation, .omitWhitespace]
        ) { tag, range in
            let surface = String(sentence[range])
            let lexicalClass = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass).0
            let irregular = IrregularVerbs.baseForm(of: surface, lexicalClass: lexicalClass, after: previous)
            previous = (surface, lexicalClass)
            var keys: Set<String> = [surface.lowercased()]
            if let lemma = irregular ?? tag?.rawValue { keys.insert(lemma.lowercased()) }
            result.append(Token(range: range, keys: keys))
            return true
        }
        return result
    }

    private static func firstRun(of parts: [String], in tokens: [Token], sentence: String) -> String? {
        guard tokens.count >= parts.count else { return nil }
        for start in 0...(tokens.count - parts.count)
        where zip(parts, tokens[start...]).allSatisfy({ $1.keys.contains($0) }) {
            return String(sentence[tokens[start].range.lowerBound..<tokens[start + parts.count - 1].range.upperBound])
        }
        return nil
    }
}
