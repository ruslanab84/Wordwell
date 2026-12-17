import SwiftUI
import WordwellAICore
import WordwellDesign
import WordwellDomain

struct DictionaryEntryScreen: View {
    let wordID: String
    let repository: any DictionaryRepository
    let library: any WordLibraryRepository
    let settings: any LearningSettingsRepository
    let illustrations: any IllustrationBindingRepository
    let player: PronunciationPlayer
    let onSavedChange: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var phase: Phase = .loading
    @State private var isSaved = false
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var voiceUnavailable = false
    @State private var preferredVariant: EnglishVariant = .both
    @State private var illustration: IllustrationBinding?
    @State private var aiEnabled = true
    @State private var aiPhase: AIPhase = .idle
    @State private var selectedAIAction: AIAction?
    @State private var aiTask: Task<Void, Never>?
    @State private var sentenceDraft = ""
    @State private var showComparePicker = false
    @State private var compareContext: (entry: WordEntry, sense: DefinitionSense)?
    @State private var activeAIRequest: UUID?
    private let ai: any LearningAI

    init(wordID: String, repository: any DictionaryRepository, library: any WordLibraryRepository,
         settings: any LearningSettingsRepository, illustrations: any IllustrationBindingRepository,
         player: PronunciationPlayer, ai: any LearningAI, onSavedChange: @escaping () -> Void) {
        self.wordID = wordID
        self.repository = repository
        self.library = library
        self.settings = settings
        self.illustrations = illustrations
        self.player = player
        self.ai = ai
        self.onSavedChange = onSavedChange
    }

    private enum Phase {
        case loading
        case loaded(WordEntry)
        case missing
        case failed
    }

    private enum AIPhase: Equatable {
        case idle, loading, unavailable, failed
        case explanation(String)
        case examples([String])
        case improvement(SentenceImprovement)
        case comparison(WordwellAICore.WordComparison)
    }

    private enum AIAction: CaseIterable {
        case explainSimply, explainInUserLanguage, moreExamples

        var title: String {
            switch self {
            case .explainSimply: "Explain simply"
            case .explainInUserLanguage: "Explain in my language"
            case .moreExamples: "More examples"
            }
        }

        var loadingTitle: String {
            switch self {
            case .explainSimply: "Explaining simply…"
            case .explainInUserLanguage: "Explaining in my language…"
            case .moreExamples: "Finding examples…"
            }
        }

        var answerTitle: String {
            switch self {
            case .explainSimply: "Simple explanation"
            case .explainInUserLanguage: "Explanation in my language"
            case .moreExamples: "More examples"
            }
        }
    }

    var body: some View {
        Group {
            switch phase {
            case .loading:
                ProgressView("Loading entry")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(let entry):
                entryPage(entry)
            case .missing:
                ContentUnavailableView("Word unavailable", systemImage: "book.closed")
            case .failed:
                ContentUnavailableView {
                    Label("Dictionary unavailable", systemImage: "book.closed")
                } description: {
                    Text("The entry could not be loaded.")
                } actions: {
                    Button("Try again") { Task { await load() } }
                }
            }
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Dictionary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if case .loaded = phase {
                ToolbarItem(placement: .primaryAction) {
                    Button(isSaved ? "Remove from My words" : "Save to My words",
                           systemImage: isSaved ? "bookmark.fill" : "bookmark") {
                        Task { await toggleSaved() }
                    }
                    .labelStyle(.iconOnly)
                    .disabled(isSaving)
                }
            }
        }
        .task(id: wordID) { await load() }
        .onDisappear { stopAI(); player.stop() }
        .sheet(isPresented: $showComparePicker) {
            CompareWordPicker(repository: repository, currentWordID: wordID) { other in
                if let ctx = compareContext { compare(entry: ctx.entry, sense: ctx.sense, with: other) }
            }
        }
        .alert("Could not update your library", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
    }

    private func load() async {
        stopAI()
        illustration = nil
        phase = .loading
        do {
            let entry = try await repository.entry(id: wordID)
            if let profile = try? await settings.profile() {
                preferredVariant = profile.preferredEnglishVariant
                aiEnabled = profile.aiEnabled
            }
            guard !Task.isCancelled else { return }
            if entry != nil {
                try? await library.recordViewed(wordID: wordID)
                isSaved = (try? await library.state(for: wordID)) != nil
            }
            phase = entry.map(Phase.loaded) ?? .missing
            if let entry {
                Task { await ai.prewarm(for: .explain) }
                illustration = try? await illustrations.binding(
                    lemma: entry.lemma, partOfSpeech: entry.partOfSpeech,
                    senseID: entry.senses.first?.id, context: .dictionaryEntry
                )
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }

    private func entryPage(_ entry: WordEntry) -> some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                    entryHeader(entry)

                    Divider()

                    VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                        Text("Meanings")
                            .font(WordwellType.cardHeadline)
                            .foregroundStyle(WordwellColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(entry.senses.indices, id: \.self) { index in
                            let sense = entry.senses[index]
                            HStack(alignment: .top, spacing: 14) {
                                Text("\(index + 1)")
                                    .font(WordwellType.meta.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(WordwellColor.accent)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 8) {
                                    WordwellBodyText(sense.definition)
                                    if let register = sense.register {
                                        Text(register)
                                            .font(WordwellType.meta)
                                            .foregroundStyle(WordwellColor.secondaryText)
                                    }
                                    ForEach(sense.examples.indices, id: \.self) { exampleIndex in
                                        Text("“\(sense.examples[exampleIndex])”")
                                            .font(WordwellType.body)
                                            .italic()
                                            .foregroundStyle(WordwellColor.secondaryText)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityElement(children: .combine)
                            if index < entry.senses.count - 1 { Divider() }
                        }
                    }

                    if !entry.collocations.isEmpty {
                        wordList("Collocations", words: entry.collocations)
                    }
                    if !entry.synonyms.isEmpty {
                        wordList("Related words across meanings", words: entry.synonyms)
                    }
                    if !entry.antonyms.isEmpty {
                        wordList("Opposites", words: entry.antonyms)
                    }
                    if !entry.usageNotes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionTitle("Usage notes")
                            ForEach(entry.usageNotes, id: \.self) { WordwellBodyText($0) }
                        }
                    }
                    if !entry.commonMistakes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionTitle("Common mistakes")
                            ForEach(entry.commonMistakes, id: \.self) { mistake in
                                VStack(alignment: .leading, spacing: 4) {
                                    WordwellBodyText("\(mistake.incorrect) → \(mistake.corrected)")
                                    WordwellBodyText(mistake.explanation, secondary: true)
                                }
                            }
                        }
                    }

                    if let sense = entry.senses.first {
                        AIGate { aiCoach(entry: entry, sense: sense) }
                    }

                    Link(destination: URL(string: "https://en-word.net/")!) {
                        Text("Definitions and examples: Open English Wordnet")
                            .font(WordwellType.meta)
                            .underline()
                            .foregroundStyle(WordwellColor.secondaryText)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .padding(.top, WordwellLayout.sectionGap)
                }
                .padding(.horizontal, WordwellLayout.screenPadding)
                .padding(.vertical, WordwellLayout.screenPadding)
                .frame(maxWidth: 620, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
                .textSelection(.enabled)
            }
            .onChange(of: aiPhase) { _, newPhase in
                guard newPhase != .idle else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    scrollProxy.scrollTo("ai-answer", anchor: .top)
                }
            }
        }
    }

    private func entryHeader(_ entry: WordEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let illustration {
                let artwork = BoundIllustration(binding: illustration, framed: true)
                if artwork.isUnlocked && !dynamicTypeSize.isAccessibilitySize {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            headword(entry).fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            artwork.frame(width: 112)
                        }
                        stackedHeader(entry, artwork: artwork)
                    }
                } else {
                    stackedHeader(entry, artwork: artwork)
                }
            } else {
                headword(entry)
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) { pronunciations(entry) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 10) { pronunciations(entry) }
            }
            if voiceUnavailable {
                WordwellBodyText("An English voice is unavailable on this device.", secondary: true)
            }
            if isSaved {
                Label("Saved to My words", systemImage: "checkmark")
                    .font(WordwellType.meta.weight(.semibold))
                    .foregroundStyle(WordwellColor.accent)
            }
        }
    }

    private func stackedHeader(_ entry: WordEntry, artwork: BoundIllustration) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            headword(entry)
            artwork.frame(maxWidth: artwork.isUnlocked ? 172 : 342)
        }
    }

    private func headword(_ entry: WordEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.word)
                .font(WordwellType.display(44))
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                Text(entry.partOfSpeech.rawValue).italic()
                if let level = entry.cefrLevel {
                    WordwellCEFRBadge(level: level.rawValue, band: band(for: level))
                }
            }
            .font(WordwellType.meta)
            .foregroundStyle(WordwellColor.secondaryText)
        }
    }

    @ViewBuilder
    private func pronunciations(_ entry: WordEntry) -> some View {
        if preferredVariant != .us { pronunciation("UK", ipa: entry.ipaUK, word: entry.word) }
        if preferredVariant != .uk { pronunciation("US", ipa: entry.ipaUS, word: entry.word) }
    }

    private func aiCoach(entry: WordEntry, sense: DefinitionSense) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            sectionTitle("AI Coach")
            if aiEnabled && !PremiumAccess.shared.isPremium {
                WordwellBodyText("\(PremiumAccess.shared.remaining(.ai)) of \(FreeTier.aiRequestsPerDay) free AI requests left today.",
                                 secondary: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(AIAction.allCases, id: \.self) { action in
                    let isSelected = aiPhase == .loading && selectedAIAction == action
                    Button {
                        request(action, entry: entry, sense: sense)
                    } label: {
                        HStack(spacing: 8) {
                            if isSelected {
                                ProgressView()
                                    .tint(WordwellColor.paper)
                                    .accessibilityHidden(true)
                            }
                            Text(isSelected ? action.loadingTitle : action.title)
                        }
                    }
                    .buttonStyle(WordwellButtonStyle(isSelected ? .primary : .secondary))
                    .opacity(aiPhase == .loading && !isSelected ? 0.45 : 1)
                    .disabled(aiPhase == .loading || !aiEnabled)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("Write a sentence with “\(entry.word)”", text: $sentenceDraft, axis: .vertical)
                    .font(WordwellType.body)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .frame(minHeight: WordwellLayout.minimumTouchTarget)
                    .overlay { RoundedRectangle(cornerRadius: WordwellLayout.cardRadius).strokeBorder(WordwellColor.border, lineWidth: 1) }
                    .disabled(aiPhase == .loading || !aiEnabled)
                Button("Improve my sentence") { improve(entry: entry, sense: sense) }
                    .buttonStyle(WordwellButtonStyle(.secondary))
                    .disabled(aiPhase == .loading || !aiEnabled || sentenceDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Button("Compare with another word") {
                guard PremiumAccess.shared.unlock() else { return }
                compareContext = (entry, sense)
                showComparePicker = true
            }
            .buttonStyle(WordwellButtonStyle(.secondary))
            .disabled(aiPhase == .loading || !aiEnabled)

            if !aiEnabled { WordwellBodyText("On-device AI is turned off in Settings.", secondary: true) }

            if aiPhase != .idle {
                WordwellCard {
                    VStack(alignment: .leading, spacing: 8) {
                        switch aiPhase {
                        case .idle: EmptyView()
                        case .loading:
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    sectionTitle(selectedAIAction?.answerTitle ?? "AI Coach answer")
                                    WordwellBodyText("Working on this device…", secondary: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Button { stopAI() } label: {
                                    Text("Stop")
                                        .font(WordwellType.meta)
                                        .foregroundStyle(WordwellColor.secondaryText)
                                        .frame(minWidth: WordwellLayout.minimumTouchTarget,
                                               minHeight: WordwellLayout.minimumTouchTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        case .explanation(let text):
                            sectionTitle(selectedAIAction?.answerTitle ?? "Explanation")
                            WordwellBodyText(text)
                        case .examples(let examples):
                            sectionTitle("More examples")
                            ForEach(examples.indices, id: \.self) { WordwellBodyText("“\(examples[$0])”") }
                        case .improvement(let result):
                            sectionTitle("Improved sentence")
                            if result.isAlreadyCorrect {
                                WordwellBodyText("Looks good. No changes needed.")
                            } else {
                                WordwellBodyText("“\(result.corrected)”")
                                ForEach(Array(result.issues.enumerated()), id: \.offset) { _, issue in
                                    WordwellBodyText("\(issue.fragment) → \(issue.fix): \(issue.explanation)", secondary: true)
                                }
                            }
                        case .comparison(let result):
                            sectionTitle("\(result.first) vs \(result.second)")
                            WordwellBodyText(result.coreDifference)
                            WordwellBodyText("Use \(result.first) when \(whenClause(result.useFirstWhen, word: result.first))", secondary: true)
                            WordwellBodyText("Use \(result.second) when \(whenClause(result.useSecondWhen, word: result.second))", secondary: true)
                            ForEach(Array(result.examples.enumerated()), id: \.offset) { _, example in
                                WordwellBodyText("“\(example.sentence)”")
                            }
                        case .unavailable:
                            WordwellBodyText("AI unavailable on this device. Dictionary content is shown above.", secondary: true)
                            ForEach(Array(sense.examples.prefix(2).enumerated()), id: \.offset) { WordwellBodyText("“\($0.element)”", secondary: true) }
                        case .failed:
                            WordwellBodyText("Could not prepare an AI answer. The dictionary meaning above is still available.", secondary: true)
                        }
                    }
                }
                .id("ai-answer")
            }
        }
    }

    private func improve(entry: WordEntry, sense: DefinitionSense) {
        let sentence = sentenceDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return }
        aiTask?.cancel()
        let requestID = UUID()
        activeAIRequest = requestID
        selectedAIAction = nil
        aiPhase = .loading
        aiTask = Task {
            guard let profile = try? await settings.profile(), profile.aiEnabled else {
                if activeAIRequest == requestID { aiPhase = .unavailable }
                return
            }
            guard PremiumAccess.shared.canUse(.ai) else {
                if activeAIRequest == requestID { aiPhase = .idle }
                return
            }
            let learner = LearnerProfile(
                level: WordwellAICore.CEFRLevel(rawValue: (entry.cefrLevel ?? profile.cefrLevel).rawValue) ?? .b1,
                nativeLanguageCode: profile.explanationLanguage
            )
            do {
                let result = try await ai.improve(sentence: sentence, target: entry.aiContext(senseID: sense.id), learner: learner)
                try Task.checkCancellation()
                PremiumAccess.shared.consume(.ai)
                if activeAIRequest == requestID { aiPhase = .improvement(result) }
            } catch is CancellationError {
                if activeAIRequest == requestID { aiPhase = .idle }
            } catch let error as AIError {
                guard activeAIRequest == requestID else { return }
                switch error {
                case .unavailable, .unsupportedLanguage: aiPhase = .unavailable
                case .cancelled: aiPhase = .idle
                default: aiPhase = .failed
                }
            } catch {
                if activeAIRequest == requestID { aiPhase = .failed }
            }
        }
    }

    private func compare(entry: WordEntry, sense: DefinitionSense, with other: WordSummary) {
        aiTask?.cancel()
        let requestID = UUID()
        activeAIRequest = requestID
        selectedAIAction = nil
        aiPhase = .loading
        aiTask = Task {
            guard let profile = try? await settings.profile(), profile.aiEnabled else {
                if activeAIRequest == requestID { aiPhase = .unavailable }
                return
            }
            let learner = LearnerProfile(
                level: WordwellAICore.CEFRLevel(rawValue: (entry.cefrLevel ?? profile.cefrLevel).rawValue) ?? .b1,
                nativeLanguageCode: profile.explanationLanguage
            )
            do {
                guard let otherEntry = try await repository.entry(id: other.id) else {
                    if activeAIRequest == requestID { aiPhase = .failed }
                    return
                }
                let result = try await ai.compare(entry.aiContext(senseID: sense.id), otherEntry.aiContext(), learner: learner)
                try Task.checkCancellation()
                if activeAIRequest == requestID { aiPhase = .comparison(result) }
            } catch is CancellationError {
                if activeAIRequest == requestID { aiPhase = .idle }
            } catch let error as AIError {
                guard activeAIRequest == requestID else { return }
                switch error {
                case .unavailable, .unsupportedLanguage: aiPhase = .unavailable
                case .cancelled: aiPhase = .idle
                default: aiPhase = .failed
                }
            } catch {
                if activeAIRequest == requestID { aiPhase = .failed }
            }
        }
    }

    private func request(_ action: AIAction, entry: WordEntry, sense: DefinitionSense) {
        aiTask?.cancel()
        let requestID = UUID()
        activeAIRequest = requestID
        selectedAIAction = action
        aiPhase = .loading
        aiTask = Task {
            guard var profile = try? await settings.profile() else {
                if activeAIRequest == requestID { aiPhase = .failed }
                return
            }
            guard profile.aiEnabled else {
                if activeAIRequest == requestID { aiPhase = .unavailable }
                return
            }
            guard activeAIRequest == requestID, !Task.isCancelled else { return }
            guard PremiumAccess.shared.canUse(.ai) else { aiPhase = .idle; return }
            if let level = entry.cefrLevel { profile.cefrLevel = level }
            let learner = LearnerProfile(
                level: WordwellAICore.CEFRLevel(rawValue: profile.cefrLevel.rawValue) ?? .b1,
                nativeLanguageCode: profile.explanationLanguage
            )
            // Explain prompt asks the model to pick the most useful sense; give it all of them
            // (first sense of "browser" is the rare "casual viewer" one, not the web program).
            let word = entry.aiContext(senseID: action == .moreExamples ? sense.id : nil)
            let language = action == .explainInUserLanguage ? profile.explanationLanguage : nil
            do {
                switch action {
                case .explainSimply, .explainInUserLanguage:
                    let result = try await ai.explain(word, learner: learner, languageCode: language)
                    try Task.checkCancellation()
                    PremiumAccess.shared.consume(.ai)
                    if activeAIRequest == requestID { aiPhase = .explanation(result.explanation) }
                case .moreExamples:
                    let result = try await ai.examples(for: word, learner: learner, count: 2)
                    try Task.checkCancellation()
                    PremiumAccess.shared.consume(.ai)
                    if activeAIRequest == requestID { aiPhase = .examples(result.map(\.text)) }
                }
            } catch is CancellationError {
                if activeAIRequest == requestID { aiPhase = .idle }
            } catch let error as AIError {
                guard activeAIRequest == requestID else { return }
                switch error {
                case .unavailable, .unsupportedLanguage: aiPhase = .unavailable
                case .cancelled: aiPhase = .idle
                default: aiPhase = .failed
                }
            } catch {
                if activeAIRequest == requestID { aiPhase = .failed }
            }
        }
    }

    private func stopAI() {
        aiTask?.cancel()
        activeAIRequest = nil
        selectedAIAction = nil
        aiPhase = .idle
    }

    private func toggleSaved() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            if isSaved {
                try await library.remove(wordID: wordID)
            } else {
                try await library.save(wordID: wordID)
            }
            isSaved.toggle()
            onSavedChange()
        } catch {
            saveFailed = true
        }
    }

    private func pronunciation(_ variant: String, ipa: String?, word: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                voiceUnavailable = !player.speak(word, variant: variant == "UK" ? .uk : .us)
            } label: {
                Label(variant, systemImage: "speaker.wave.2")
            }
            .buttonStyle(WordwellButtonStyle(.secondary))
            .accessibilityLabel(variant == "UK" ? "Play British pronunciation" : "Play American pronunciation")
            if let ipa {
                Text("/\(ipa)/")
                    .font(WordwellType.meta)
                    .foregroundStyle(WordwellColor.secondaryText)
            }
        }
    }

    private func wordList(_ title: String, words: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            sectionTitle(title)
            WordwellBodyText(words.joined(separator: " · "))
        }
    }

    /// Model sometimes repeats the "Use X when" lead-in the UI already adds; strip it.
    private func whenClause(_ text: String, word: String) -> String {
        let pattern = "^\\s*use\\s+\(NSRegularExpression.escapedPattern(for: word))\\s+when\\s+"
        return text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(WordwellType.sectionLabel)
            .foregroundStyle(WordwellColor.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func band(for level: WordwellDomain.CEFRLevel) -> WordwellCEFRBand {
        switch level {
        case .a1, .a2: .beginner
        case .b1, .b2: .intermediate
        case .c1, .c2: .advanced
        }
    }
}
