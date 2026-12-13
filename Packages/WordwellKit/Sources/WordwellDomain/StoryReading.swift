import Foundation

/// Pure reading rules: tap lookup, save marking, spoken-range mapping. Foundation only.
public enum StoryReading {
    /// UTF-16 range of `word.surfaceForm` inside `word.sentence` within `paragraph`:
    /// whole-word match first, then plain substring; nil if either isn't found.
    public static func range(of word: StoryWord, in paragraph: String) -> NSRange? {
        let text = paragraph as NSString
        let sentence = text.range(of: word.sentence)
        guard sentence.location != NSNotFound, !word.surfaceForm.isEmpty else { return nil }
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: word.surfaceForm) + "\\b"
        let whole = text.range(of: pattern, options: .regularExpression, range: sentence)
        if whole.location != NSNotFound { return whole }
        let plain = text.range(of: word.surfaceForm, range: sentence)
        return plain.location == NSNotFound ? nil : plain
    }

    /// The story word whose form covers the UTF-16 `offset` of the paragraph.
    public static func storyWord(at offset: Int, paragraphIndex: Int, in story: Story) -> StoryWord? {
        guard story.paragraphs.indices.contains(paragraphIndex) else { return nil }
        let paragraph = story.paragraphs[paragraphIndex]
        return story.words.first { word in
            guard word.paragraphIndex == paragraphIndex, let r = range(of: word, in: paragraph) else { return false }
            return offset >= r.location && offset < r.location + r.length
        }
    }

    /// Trimmed sentence of `paragraph` containing the UTF-16 `offset`; the whole paragraph if none matches.
    public static func sentence(containing offset: Int, in paragraph: String) -> String {
        var found: String?
        paragraph.enumerateSubstrings(in: paragraph.startIndex..<paragraph.endIndex, options: .bySentences) { sub, _, enclosing, stop in
            if NSRange(enclosing, in: paragraph).contains(offset) {
                found = sub
                stop = true
            }
        }
        return (found ?? paragraph).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Marks the word saved: updates the story word with the same lemma (case-insensitive) or appends a non-target one.
    public static func markSaved(
        in story: Story, lemma: String, wordID: String, paragraphIndex: Int,
        sentence: String, surfaceForm: String, now: Date
    ) -> Story {
        var story = story
        if let i = story.words.firstIndex(where: { $0.lemma.caseInsensitiveCompare(lemma) == .orderedSame }) {
            if story.words[i].wordID == nil { story.words[i].wordID = wordID }
            if story.words[i].savedAt == nil { story.words[i].savedAt = now }
        } else {
            story.words.append(StoryWord(
                lemma: lemma, wordID: wordID, paragraphIndex: paragraphIndex,
                sentence: sentence, surfaceForm: surfaceForm, isTarget: false, savedAt: now))
        }
        story.updatedAt = now
        return story
    }

    /// Writes the story sentence as `personalExample` only when the user has none.
    public static func withExampleIfEmpty(_ state: UserWordState, sentence: String) -> UserWordState {
        guard (state.personalExample ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return state }
        var state = state
        state.personalExample = sentence
        return state
    }

    /// Maps a range in `paragraphs.joined(separator: "\n\n")` to (paragraph, local range); nil on a separator or out of bounds.
    public static func locate(spoken range: NSRange, in paragraphs: [String]) -> (paragraph: Int, range: NSRange)? {
        var start = 0
        for (i, p) in paragraphs.enumerated() {
            let length = (p as NSString).length
            if range.location >= start && range.location < start + length {
                let local = range.location - start
                return (i, NSRange(location: local, length: min(range.length, length - local)))
            }
            start += length + 2
        }
        return nil
    }
}
