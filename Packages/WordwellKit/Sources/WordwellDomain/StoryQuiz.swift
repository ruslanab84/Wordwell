import Foundation

/// A candidate wrong answer for a story word question.
public struct StoryWordOption: Hashable, Sendable {
    public var word: String
    public var partOfSpeech: PartOfSpeech

    public init(word: String, partOfSpeech: PartOfSpeech) {
        self.word = word
        self.partOfSpeech = partOfSpeech
    }
}

public struct StoryWordQuestion: Identifiable, Hashable, Sendable {
    public var wordID: String
    public var lemma: String
    /// The story sentence with the word replaced by `StoryQuiz.gap`.
    public var prompt: String
    public var hint: String
    public var options: [String]
    public var correctIndex: Int
    /// The original sentence, shown after answering.
    public var sentence: String
    public var id: String { wordID }

    public init(
        wordID: String, lemma: String, prompt: String, hint: String,
        options: [String], correctIndex: Int, sentence: String
    ) {
        self.wordID = wordID
        self.lemma = lemma
        self.prompt = prompt
        self.hint = hint
        self.options = options
        self.correctIndex = correctIndex
        self.sentence = sentence
    }
}

public enum StoryQuiz {
    public static let gap = "_____"

    public static func comprehension(in story: Story) -> [StoryComprehensionQuestion] {
        story.questions.filter {
            $0.options.count == 4 && Set($0.options).count == 4 && $0.options.indices.contains($0.correctIndex)
        }
    }

    public static func words(in story: Story, savedIDs: Set<String>) -> [StoryWord] {
        var seen = Set<String>()
        return story.words.filter { word in
            guard word.isTarget || word.savedAt != nil,
                  let id = word.wordID, savedIDs.contains(id) else { return false }
            return seen.insert(id).inserted
        }
    }

    public static func question(for word: StoryWord, entry: WordEntry, pool: [StoryWordOption]) -> StoryWordQuestion? {
        guard let id = word.wordID,
              let form = wholeWord(word.surfaceForm), matches(form, word.sentence),
              let definition = entry.senses.first?.definition, !definition.isEmpty,
              let mask = wholeWord(word.surfaceForm, entry.word, inflected: true)
        else { return nil }

        let excluded = Set(([entry.word] + entry.synonyms).map { $0.lowercased() })
        var seen = Set<String>()
        var wrong: [String] = []
        for option in pool where option.partOfSpeech == entry.partOfSpeech {
            let key = option.word.lowercased()
            if excluded.contains(key) || !seen.insert(key).inserted { continue }
            // A word the sentence or the hint already uses (in any simple inflection) would give the answer away or fit it.
            if let regex = wholeWord(option.word, inflected: true),
               matches(regex, word.sentence) || matches(regex, definition) { continue }
            wrong.append(option.word)
            if wrong.count == 3 { break }
        }
        guard wrong.count == 3 else { return nil }

        var options = wrong
        let correctIndex = Int.random(in: 0...3)
        options.insert(entry.word, at: correctIndex)
        return StoryWordQuestion(
            wordID: id, lemma: word.lemma, prompt: masked(word.sentence, with: mask),
            hint: masked(definition, with: mask),
            options: options, correctIndex: correctIndex, sentence: word.sentence)
    }

    /// Marks every occurrence of the word as checked; true only if none was checked before.
    public static func claim(wordID: String, in story: inout Story, now: Date) -> Bool {
        let indices = story.words.indices.filter { story.words[$0].wordID == wordID }
        guard !indices.isEmpty, indices.allSatisfy({ story.words[$0].checkedAt == nil }) else { return false }
        for i in indices { story.words[i].checkedAt = now }
        return true
    }

    public static func release(wordID: String, in story: inout Story) {
        for i in story.words.indices where story.words[i].wordID == wordID { story.words[i].checkedAt = nil }
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func masked(_ text: String, with regex: NSRegularExpression) -> String {
        regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text),
            withTemplate: NSRegularExpression.escapedTemplate(for: gap))
    }

    /// Whole-word, case-insensitive match of any of `forms`. `inflected` also accepts regular endings on the first
    /// and the last word of a form ("gives up", "ice creams"); words between them stay as written.
    private static func wholeWord(_ forms: String..., inflected: Bool = false) -> NSRegularExpression? {
        // Longest first so a shorter form never masks part of a longer one.
        let alternatives = Set(forms).sorted { $0.count > $1.count }.compactMap { form -> String? in
            let words = form.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { return nil }
            return words.indices.map { i in
                inflected && (i == 0 || i == words.count - 1)
                    ? regularForms(of: words[i]) : NSRegularExpression.escapedPattern(for: words[i])
            }.joined(separator: "\\s+")
        }
        guard !alternatives.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: "\\b(?:\(alternatives.joined(separator: "|")))\\b",
                                        options: .caseInsensitive)
    }

    /// Pattern for a word with its regular endings, spelling changes included: run/running, carry/carries, hope/hoped.
    /// It also accepts some forms that don't exist ("openned"), which no text contains.
    // ponytail: irregular forms (ran, wives) are matched only when the story itself uses them.
    private static func regularForms(of word: String) -> String {
        func escaped(_ text: some StringProtocol) -> String { NSRegularExpression.escapedPattern(for: String(text)) }
        let whole = escaped(word), lower = word.lowercased()
        var forms = ["\(whole)(?:ing|es|ed|s)?"]
        if let last = lower.last, last.isLetter, word.count > 2 {
            if lower.hasSuffix("ie") { forms.append("\(escaped(word.dropLast(2)))ying") }
            if last == "e" {
                // Short "ee" words would reach unrelated ones: see/seed, bee/being.
                if !lower.hasSuffix("ee") { forms.append("\(escaped(word.dropLast()))ing") }
                if !lower.hasSuffix("ee") || word.count > 3 { forms.append("\(whole)d") }
            } else if last == "y" {
                forms.append("\(escaped(word.dropLast()))(?:ies|ied)")
            } else if !"aiou".contains(last) {
                forms.append("\(whole)\(last)(?:ing|ed|es)")
            }
        }
        return "(?:\(forms.joined(separator: "|")))"
    }
}

public struct StoryStats: Equatable, Sendable {
    public var storiesCompleted: Int
    public var wordsRead: Int
    /// Share of correct comprehension answers over each story's first attempt; nil = no attempts.
    public var comprehensionPercent: Int?

    public init(storiesCompleted: Int, wordsRead: Int, comprehensionPercent: Int?) {
        self.storiesCompleted = storiesCompleted
        self.wordsRead = wordsRead
        self.comprehensionPercent = comprehensionPercent
    }

    public init(stories: [Story]) {
        let completed = stories.filter { $0.status == .completed }
        storiesCompleted = completed.count
        wordsRead = completed.reduce(0) { $0 + $1.wordCount }
        let first = stories.compactMap { $0.attempts?.first }
        let total = first.reduce(0) { $0 + $1.comprehensionTotal }
        comprehensionPercent = total == 0 ? nil
            : Int((Double(first.reduce(0) { $0 + $1.comprehensionCorrect }) / Double(total) * 100).rounded())
    }
}
