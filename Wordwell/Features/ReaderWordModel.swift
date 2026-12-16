import Foundation
import Observation
import WordwellAICore
import WordwellDomain

struct ReaderWordCardState {
    let surface: String
    let lemma: String
    let entry: WordEntry?
    let contextMeaning: String?
    let sentence: String
    let paragraphIndex: Int
    var isSaved: Bool
}

/// What the screen needs to mark a saved word in its own (current) story.
struct ReaderSavedWord {
    let lemma: String
    let wordID: WordEntry.ID
    let paragraphIndex: Int
    let sentence: String
    let surfaceForm: String
}

/// Word card behind a tap in the story reader: dictionary lookup and saving with the story sentence.
@MainActor
@Observable
final class ReaderWordModel {
    private(set) var card: ReaderWordCardState?
    private(set) var saveError: String?

    @ObservationIgnored private let dictionary: any DictionaryRepository
    @ObservationIgnored private let library: any WordLibraryRepository
    /// Bumped per tap so a slower lookup for an earlier tap can't replace the newer card.
    @ObservationIgnored private var openGeneration = 0

    init(dictionary: any DictionaryRepository, library: any WordLibraryRepository) {
        self.dictionary = dictionary
        self.library = library
    }

    func open(token: StoryToken, paragraphIndex: Int, story: Story) async {
        openGeneration += 1
        let generation = openGeneration
        let storyWord = StoryReading.storyWord(at: token.offset, paragraphIndex: paragraphIndex, in: story)
        var entry: WordEntry?
        if let id = storyWord?.wordID { entry = try? await dictionary.entry(id: id) }
        if entry == nil {
            let lemma = storyWord?.lemma ?? token.lemma
            // NLTag raw values ("Noun", "Verb", …) lowercase to PartOfSpeech raw values; others have no mapping.
            if let pos = token.lexicalClass.flatMap({ PartOfSpeech(rawValue: $0.lowercased()) }) {
                entry = try? await dictionary.entry(lemma: lemma, partOfSpeech: pos)
            } else {
                entry = try? await dictionary.entry(lemma: lemma)
            }
        }
        if entry == nil { entry = try? await dictionary.entry(lemma: token.surface.lowercased()) }

        var isSaved = storyWord?.savedAt != nil
        if !isSaved, let entry { isSaved = (try? await library.state(for: entry.id)) != nil }

        guard generation == openGeneration else { return }
        saveError = nil
        card = ReaderWordCardState(
            surface: storyWord?.surfaceForm ?? token.surface,
            lemma: storyWord?.lemma ?? entry?.lemma ?? token.lemma,
            entry: entry,
            contextMeaning: storyWord?.contextMeaning,
            sentence: storyWord?.sentence
                ?? StoryReading.sentence(containing: token.offset, in: story.paragraphs[paragraphIndex]),
            paragraphIndex: paragraphIndex,
            isSaved: isSaved)
    }

    func close() {
        openGeneration += 1
        card = nil
    }

    /// Saves the word with its story sentence as the example (only if the user has none).
    /// Library work only: the screen is the sole writer of the Story.
    func save() async -> ReaderSavedWord? {
        guard let card, let entry = card.entry, !card.isSaved else { return nil }
        saveError = nil
        do {
            try await library.save(wordID: entry.id)
            if let state = try await library.state(for: entry.id) {
                try await library.update(StoryReading.withExampleIfEmpty(state, sentence: card.sentence))
            }
            self.card?.isSaved = true
            return ReaderSavedWord(
                lemma: card.lemma, wordID: entry.id, paragraphIndex: card.paragraphIndex,
                sentence: card.sentence, surfaceForm: card.surface)
        } catch {
            saveError = "Couldn't save this word. Try again."
            return nil
        }
    }
}
