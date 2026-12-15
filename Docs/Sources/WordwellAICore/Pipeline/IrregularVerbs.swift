import NaturalLanguage

/// Base forms for irregular verbs that `NLTagger` leaves as they are ("saw", "felt") or gets wrong ("broke" → "brake").
enum IrregularVerbs {
    private static let baseForms = [
        "bidden": "bid", "bit": "bite", "bore": "bear", "bound": "bind", "broke": "break", "broken": "break",
        "burnt": "burn", "driven": "drive", "fell": "fall", "felt": "feel", "found": "find", "ground": "grind",
        "lay": "lie", "learnt": "learn", "rose": "rise", "saw": "see", "slew": "slay", "spat": "spit",
        "spoken": "speak", "sprang": "spring", "swore": "swear", "sworn": "swear", "trodden": "tread", "wound": "wind",
    ]
    /// No past form follows these: "to found a company", "will lay the table", "the ground", "her rose".
    private static let notPastCues: Set<String> = [
        "to", "will", "would", "can", "could", "may", "might", "must", "shall", "should", "do", "does", "did",
        "a", "an", "the", "my", "your", "his", "her", "its", "our", "their",
        "one", "red",  // The tagger reads "one rose" and "a red rose" as verbs.
    ]

    /// nil when the tagger's lemma should be used.
    // ponytail: a present-tense "they lay eggs" still reads as "lie"; needs tense detection to tell apart.
    static func baseForm(of surface: String, lexicalClass: NLTag?,
                         after previous: (word: String, lexicalClass: NLTag?)?) -> String? {
        // The tagger takes some nouns for verbs ("a small rose"), so an adjective before the word rules a verb out.
        guard lexicalClass == .verb, previous?.lexicalClass != .adjective,
              !notPastCues.contains(previous?.word.lowercased() ?? "") else { return nil }
        return baseForms[surface.lowercased()]
    }
}
