import SwiftUI
import WordwellDesign
import WordwellDomain

/// Compact word card shown over the story: WordNet facts, the labelled AI meaning, the story sentence and Save.
struct ReaderWordCard: View {
    let model: ReaderWordModel
    let variant: EnglishVariant
    let player: PronunciationPlayer
    /// Called before Listen takes the shared player over.
    let willListen: () -> Void
    let onSaved: (ReaderSavedWord) -> Void

    @State private var isSaving = false
    @State private var voiceUnavailable = false

    var body: some View {
        if let card = model.card {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.entry?.word ?? card.lemma)
                            .font(WordwellType.cardHeadline)
                            .foregroundStyle(WordwellColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        if let entry = card.entry {
                            Text(entry.partOfSpeech.rawValue)
                                .font(WordwellType.meta)
                                .foregroundStyle(WordwellColor.secondaryText)
                            if let ipa = variant == .uk ? entry.ipaUK : entry.ipaUS {
                                Text("/\(ipa)/")
                                    .font(WordwellType.meta)
                                    .foregroundStyle(WordwellColor.secondaryText)
                            }
                        }
                    }

                    if let definition = card.entry?.senses.first?.definition {
                        WordwellBodyText(definition)
                    } else {
                        WordwellBodyText("Not in the dictionary", secondary: true)
                    }

                    if let meaning = card.contextMeaning {
                        section("AI explanation", meaning)
                    }
                    section("From the story", card.sentence)

                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            willListen()
                            voiceUnavailable = !player.speak(card.lemma, variant: variant)
                        } label: {
                            Label("Listen", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(WordwellButtonStyle(.secondary))
                        .accessibilityLabel("Listen to \(card.lemma)")
                        if voiceUnavailable {
                            WordwellBodyText("No English voice installed", secondary: true)
                        }

                        Button {
                            Task {
                                isSaving = true
                                if let updated = await model.save() { onSaved(updated) }
                                isSaving = false
                            }
                        } label: {
                            Label(card.isSaved ? "Saved" : "Save to Vocabulary",
                                  systemImage: card.isSaved ? "bookmark.fill" : "bookmark")
                        }
                        .buttonStyle(WordwellButtonStyle(card.isSaved ? .secondary : .primary))
                        .disabled(card.entry == nil || card.isSaved || isSaving)
                        // The shared button style has no disabled look; a word without an entry can't be saved.
                        .opacity(card.entry == nil ? 0.4 : 1)
                        if let error = model.saveError {
                            WordwellBodyText(error, secondary: true)
                        }
                    }
                }
                .padding(WordwellLayout.screenPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(WordwellColor.paper)
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(WordwellType.sectionLabel)
                .foregroundStyle(WordwellColor.secondaryText)
                .accessibilityAddTraits(.isHeader)
            WordwellBodyText(text)
        }
    }
}
