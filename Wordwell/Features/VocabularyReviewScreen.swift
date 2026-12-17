import SwiftUI
import WordwellDesign
import WordwellDomain

struct VocabularyReviewScreen: View {
    let dictionary: any DictionaryRepository
    let library: any WordLibraryRepository
    let progress: any ProgressRepository
    let illustrations: any IllustrationBindingRepository

    @Environment(\.dismiss) private var dismiss
    @State private var words: [WordEntry] = []
    @State private var wordIllustrations: [String: IllustrationBinding] = [:]
    @State private var index = 0
    @State private var revealed = false
    @State private var startedAt = Date.now
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var saveFailed = false
    @State private var isSaving = false
    @State private var hasSavedWords = false
    @State private var sessionCharged = false

    var body: some View {
        Group {
            if isLoading {
                ProgressView("Preparing review")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loadFailed {
                ContentUnavailableView {
                    Label("Review unavailable", systemImage: "book.closed")
                } description: {
                    Text("Your saved words could not be loaded.")
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            } else if words.isEmpty {
                ContentUnavailableView(
                    hasSavedWords ? "All caught up" : "No saved words yet",
                    systemImage: "book.closed",
                    description: Text(hasSavedWords
                        ? "Your saved words are not due for review yet."
                        : "Find a word in Search and save it to start practicing.")
                )
            } else if index == words.count {
                completion
            } else {
                review(words[index])
            }
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Vocabulary review")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .disabled(isSaving)
            }
        }
        .task { await load() }
        .alert("Could not save review", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again. Your answer was not counted.")
        }
    }

    private func review(_ entry: WordEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Word \(index + 1) of \(words.count)")
                        .font(WordwellType.meta.monospacedDigit())
                        .foregroundStyle(WordwellColor.secondaryText)
                    ProgressView(value: Double(index + 1), total: Double(words.count))
                        .tint(WordwellColor.accent)
                        .accessibilityHidden(true)
                }

                Text("Recall the meaning")
                    .font(WordwellType.screenTitle)
                    .foregroundStyle(WordwellColor.ink)
                    .accessibilityAddTraits(.isHeader)

                WordwellCard {
                    VStack(spacing: 12) {
                        if let illustration = wordIllustrations[entry.id] {
                            BoundIllustration(binding: illustration, framed: true)
                                .frame(width: 148)
                        }
                        Text(entry.word)
                            .font(WordwellType.headword)
                            .foregroundStyle(WordwellColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(entry.partOfSpeech.rawValue)
                            .font(WordwellType.meta.italic())
                            .foregroundStyle(WordwellColor.secondaryText)

                        Divider()
                        if revealed {
                            ForEach(entry.senses.prefix(2)) { sense in
                                WordwellBodyText(sense.definition)
                                if let example = sense.examples.first {
                                    WordwellBodyText("“\(example)”", secondary: true)
                                }
                            }
                        } else {
                            WordwellBodyText("Think of a definition before revealing the answer.", secondary: true)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }

                if revealed {
                    Text("How well did you remember it?")
                        .font(WordwellType.body)
                        .foregroundStyle(WordwellColor.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .id(entry.id)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            reviewActions
                .padding(.horizontal, WordwellLayout.screenPadding)
                .padding(.vertical, 12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .background(WordwellColor.paper)
        }
    }

    private var reviewActions: some View {
        Group {
            if revealed {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { ratingButtons }
                    VStack(spacing: 8) { ratingButtons }
                }
            } else {
                Button {
                    revealed = true
                } label: {
                    Text("Show meaning").frame(maxWidth: .infinity)
                }
                .buttonStyle(WordwellButtonStyle(.accent))
            }
        }
        .disabled(isSaving)
    }

    @ViewBuilder
    private var ratingButtons: some View {
        Button { Task { await submit(1) } } label: {
            Label("Again", systemImage: "arrow.uturn.backward")
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(WordwellButtonStyle(.secondary))

        Button { Task { await submit(4) } } label: {
            Label("Got it", systemImage: "checkmark")
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(WordwellButtonStyle(.accent))
    }

    private var completion: some View {
        VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
            Text("Review complete")
                .font(WordwellType.screenTitle)
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)
            WordwellBodyText("You reviewed \(words.count) \(words.count == 1 ? "word" : "words") today.")
            Button("Done") { dismiss() }
                .buttonStyle(WordwellButtonStyle(.primary))
        }
        .padding(WordwellLayout.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func load() async {
        isLoading = true
        loadFailed = false
        do {
            let queue = try await VocabularyReviewQueue.load(dictionary: dictionary, library: library, progress: progress)
            hasSavedWords = queue.hasSavedWords
            let due = queue.words
            var bindings: [String: IllustrationBinding] = [:]
            for entry in due {
                bindings[entry.id] = try? await illustrations.binding(
                    lemma: entry.lemma, partOfSpeech: entry.partOfSpeech,
                    senseID: entry.senses.first?.id, context: .review
                )
            }
            guard !Task.isCancelled else { return }
            // Charge the free session only when there is something to review.
            if !due.isEmpty && !sessionCharged {
                guard PremiumAccess.shared.consume(.practice) else {
                    dismiss()
                    return
                }
                sessionCharged = true
            }
            words = due
            wordIllustrations = bindings
            index = 0
            revealed = false
            startedAt = .now
        } catch {
            guard !Task.isCancelled else { return }
            loadFailed = true
        }
        isLoading = false
    }

    private func submit(_ quality: Int) async {
        guard !isSaving, index < words.count else { return }
        isSaving = true
        defer { isSaving = false }
        // ponytail: cap time per card so leaving the app open cannot inflate today's practice by hours.
        let seconds = min(max(Int(Date.now.timeIntervalSince(startedAt)), 1), 300)
        let event = ReviewEvent(id: UUID(), wordID: words[index].id, reviewedAt: .now,
                                answerQuality: quality, durationSeconds: seconds)
        do {
            try await progress.recordReview(event)
            index += 1
            revealed = false
            startedAt = .now
        } catch {
            saveFailed = true
        }
    }
}

struct VocabularyReviewQueue {
    let words: [WordEntry]
    let hasSavedWords: Bool

    static func load(
        dictionary: any DictionaryRepository,
        library: any WordLibraryRepository,
        progress: any ProgressRepository
    ) async throws -> Self {
        let saved = try await library.allSavedWords()
        let now = Date.now
        var due: [WordEntry] = []
        for state in saved {
            try Task.checkCancellation()
            let mastery = try await progress.mastery(for: state.wordID)
            guard (mastery?.nextReviewAt ?? .distantPast) <= now else { continue }
            if let entry = try await dictionary.entry(id: state.wordID), !entry.senses.isEmpty {
                due.append(entry)
            }
            if due.count == 10 { break }
        }
        return Self(words: due, hasSavedWords: !saved.isEmpty)
    }
}
