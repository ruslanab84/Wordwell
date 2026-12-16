import SwiftUI
import WordwellAICore
import WordwellDesign
import WordwellDomain

/// Reads a saved story: every word opens a card, target and saved words are underlined, the position is kept.
struct StoryReaderScreen: View {
    let id: UUID
    let stories: any StoryRepository
    let settings: any LearningSettingsRepository
    let progress: any ProgressRepository
    let player: PronunciationPlayer
    let onQuiz: () -> Void

    @State private var wordModel: ReaderWordModel
    @State private var story: Story?
    @State private var loaded = false
    /// Tokens and link-annotated text per paragraph, built on load (and after a save), never in `body`.
    @State private var tokens: [[StoryToken]] = []
    @State private var texts: [AttributedString] = []
    @State private var position: Int?
    @State private var reachedEnd = false
    @State private var scrolledDown = false
    @State private var variant: EnglishVariant = .us
    @State private var showsSettings = false
    /// Position, completion and word-save edits run one after another.
    @State private var saveTask: Task<Void, Never>?
    /// Cleared when the reader disappears, so a late save can't push the quiz over another screen.
    @State private var openingQuiz = false
    @Environment(\.colorScheme) private var inheritedColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var onScreen = false
    /// Start of the running stretch of reading; nil while the reader is covered or the app is not active.
    @State private var readingSince: Date?
    /// Finished stretches not recorded yet.
    @State private var readSeconds: TimeInterval = 0

    @AppStorage("reader.fontScale") private var fontScale = 1.0
    @AppStorage("reader.lineSpacing") private var lineSpacingSetting = "regular"
    @AppStorage("reader.theme") private var theme = "system"
    @AppStorage("reader.voiceID") private var voiceID = ""
    @AppStorage("reader.rate") private var rate = 1.0
    /// True while the shared player speaks this story; the word card may take the player over.
    @State private var audioActive = false
    /// UTF-16 start of the spoken text within `paragraphs.joined(separator: "\n\n")`.
    @State private var spokenOffset = 0
    /// Where Play continues after the word card's Listen took the player over; same units as `spokenOffset`.
    @State private var resumeOffset: Int?
    @State private var voiceMissing = false
    @ScaledMetric(relativeTo: .body) private var compactSpacing = 4.0
    @ScaledMetric(relativeTo: .body) private var regularSpacing = 8.0
    @ScaledMetric(relativeTo: .body) private var relaxedSpacing = 12.0

    init(id: UUID, stories: any StoryRepository, dictionary: any DictionaryRepository,
         library: any WordLibraryRepository, settings: any LearningSettingsRepository,
         progress: any ProgressRepository, player: PronunciationPlayer,
         onQuiz: @escaping () -> Void) {
        self.id = id
        self.stories = stories
        self.settings = settings
        self.progress = progress
        self.player = player
        self.onQuiz = onQuiz
        _wordModel = State(initialValue: ReaderWordModel(dictionary: dictionary, library: library))
    }

    private var lineSpacing: CGFloat {
        switch lineSpacingSetting {
        case "compact": compactSpacing
        case "relaxed": relaxedSpacing
        default: regularSpacing
        }
    }

    private var colorScheme: ColorScheme? {
        switch theme {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }

    var body: some View {
        Group {
            if let story {
                reader(story)
            } else if loaded {
                ContentUnavailableView("Story unavailable", systemImage: "book.closed")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let story, !story.paragraphs.isEmpty {
                ToolbarItem(placement: .principal) {
                    let current = reachedEnd ? story.paragraphs.count : min((position ?? 0) + 1, story.paragraphs.count)
                    Text("\(current) / \(story.paragraphs.count)")
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                        .accessibilityLabel("Paragraph \(current) of \(story.paragraphs.count)")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reader settings", systemImage: "textformat.size") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) {
            ReaderSettingsSheet(fontScale: $fontScale, lineSpacing: $lineSpacingSetting, theme: $theme)
                .presentationDetents([.medium, .large])
                .preferredColorScheme(colorScheme)
        }
        .sheet(isPresented: Binding(get: { wordModel.card != nil }, set: { if !$0 { wordModel.close() } })) {
            ReaderWordCard(model: wordModel, variant: variant, player: player, willListen: yieldPlayer) { saved in
                applySaved(saved)
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(colorScheme)
        }
        // The app root's own preferredColorScheme wins over a pushed screen's, so the reader overrides its environment.
        .environment(\.colorScheme, colorScheme ?? inheritedColorScheme)
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        .task { await load() }
        .onAppear {
            onScreen = true
            updateReadingClock()
        }
        .onChange(of: loaded) { updateReadingClock() }
        .onChange(of: scenePhase) { _, phase in
            updateReadingClock()
            if phase == .background { recordReading() }
        }
        .onDisappear {
            onScreen = false
            updateReadingClock()
            recordReading()
            openingQuiz = false
            savePosition()
            stopAudio()
        }
        .onChange(of: wordModel.card != nil) { _, open in if open { pauseAudio() } }
        .onChange(of: rate) { restartIfSpeaking() }
        .onChange(of: voiceID) { restartIfSpeaking() }
        .onChange(of: highlight?.paragraph) { _, paragraph in
            guard let paragraph else { return }
            withAnimation { position = paragraph }
        }
    }

    private func reader(_ story: Story) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                Text(story.title)
                    .font(WordwellType.screenTitle)
                    .foregroundStyle(WordwellColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("\(story.level.rawValue) · \(story.topic) · \(story.wordCount) words")
                    .font(WordwellType.meta)
                    .foregroundStyle(WordwellColor.secondaryText)
                let targets = story.words.filter(\.isTarget).map(\.lemma)
                if !targets.isEmpty {
                    Text("Your words: " + targets.joined(separator: ", "))
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                }
                let highlight = highlight
                VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                    ForEach(texts.indices, id: \.self) { index in
                        Text(displayText(index, highlight: highlight))
                            .font(WordwellType.storyBody(scale: fontScale))
                            .lineSpacing(lineSpacing)
                            .foregroundStyle(WordwellColor.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
                // End-of-story sentinel: a tall last paragraph (AX5, large reader scale) may never be half visible.
                Color.clear
                    .frame(height: 1)
                    .accessibilityHidden(true)
                    .onScrollVisibilityChange { visible in
                        reachedEnd = visible
                        // A story that fits the screen shows its end on opening; only Finish completes it.
                        if visible, scrolledDown { markCompleted() }
                    }
                if !story.missingTargetLemmas.isEmpty {
                    WordwellBodyText("These words didn't make it into the story and stay due: "
                                     + story.missingTargetLemmas.joined(separator: ", "), secondary: true)
                }
                if story.status == .completed {
                    Label("Completed", systemImage: "checkmark")
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                    Button("Take the quiz", action: openQuiz)
                        .buttonStyle(WordwellButtonStyle(.primary))
                } else if reachedEnd {
                    Button("Finish story", action: markCompleted)
                        .buttonStyle(WordwellButtonStyle(.primary))
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition(id: $position, anchor: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, down in
            scrolledDown = down
        }
        // A position set before the ScrollView exists is ignored, so the saved one is applied once it appears.
        .onAppear { position = story.readingParagraph.map { min($0, story.paragraphs.count - 1) } }
        .onChange(of: position) { savePosition() }
        .tint(WordwellColor.ink)
        .safeAreaInset(edge: .bottom) {
            StoryAudioBar(player: player, isActive: audioActive, voiceMissing: voiceMissing,
                          rate: $rate, voiceID: $voiceID) { fromStart in
                if let resumeOffset { speak(fromOffset: resumeOffset) } else { speak(from: fromStart ? 0 : position ?? 0) }
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            openWord(url)
            return .handled
        })
    }

    /// The paragraph and local range being spoken now, mapped from the player's range in the spoken text.
    private var highlight: (paragraph: Int, range: NSRange)? {
        guard audioActive, let story, let spoken = player.spokenRange else { return nil }
        return StoryReading.locate(spoken: NSRange(location: spoken.location + spokenOffset, length: spoken.length),
                                   in: story.paragraphs)
    }

    /// Cached paragraph text, with the spoken fragment's background added on a copy (no re-tokenizing).
    private func displayText(_ index: Int, highlight: (paragraph: Int, range: NSRange)?) -> AttributedString {
        guard let highlight, highlight.paragraph == index,
              let range = Range(highlight.range, in: texts[index]) else { return texts[index] }
        var text = texts[index]
        text[range].backgroundColor = WordwellColor.border
        return text
    }

    private func speak(from paragraph: Int) {
        guard let story, story.paragraphs.indices.contains(paragraph) else { return }
        speak(fromOffset: story.paragraphs[..<paragraph].reduce(0) { $0 + ($1 as NSString).length + 2 })
    }

    private func speak(fromOffset offset: Int) {
        guard let story else { return }
        let text = (story.paragraphs.joined(separator: "\n\n") as NSString).substring(from: offset)
        spokenOffset = offset
        resumeOffset = nil
        audioActive = player.speak(text, variant: variant, rateMultiplier: rate, voiceIdentifier: voiceID.isEmpty ? nil : voiceID)
        voiceMissing = !audioActive
    }

    /// Paused: the new rate/voice simply applies on the next Play.
    private func restartIfSpeaking() {
        guard audioActive, player.state == .playing else { return }
        speak(from: highlight?.paragraph ?? position ?? 0)
    }

    private func pauseAudio() {
        guard audioActive, player.state == .playing else { return }
        player.pause()
        // Speech that has not started yet can't be paused.
        if player.state == .playing {
            yieldPlayer()
            player.stop()
        }
    }

    /// The card's Listen replaces the story in the shared player; remember the place for the next Play.
    private func yieldPlayer() {
        guard audioActive else { return }
        if player.state != .finished { resumeOffset = spokenOffset + (player.spokenRange?.location ?? 0) }
        audioActive = false
    }

    private func stopAudio() {
        guard audioActive else { return }
        audioActive = false
        player.stop()
    }

    private func load() async {
        guard story == nil else { return }
        variant = (try? await settings.profile())?.preferredEnglishVariant ?? .us
        guard var found = try? await stories.story(id: id) else { loaded = true; return }
        if found.status == .new {
            let now = Date.now
            let edit: @Sendable (inout Story) -> Void = {
                guard $0.status == .new else { return }
                $0.status = .inProgress
                $0.updatedAt = now
            }
            edit(&found)
            _ = try? await stories.update(id: id, edit)
        }
        tokens = found.paragraphs.map(StoryTokenizer.tokens(in:))
        story = found
        rebuildTexts()
        loaded = true
    }

    private func rebuildTexts() {
        guard let story else { return }
        texts = story.paragraphs.indices.map { Self.text(paragraph: $0, of: story, tokens: tokens[$0]) }
    }

    /// Words (tokens with a letter) become `wordwell-reader://word?p=&o=` links; targets and saved words are underlined.
    static func text(paragraph index: Int, of story: Story, tokens: [StoryToken]) -> AttributedString {
        let paragraph = story.paragraphs[index]
        var text = AttributedString(paragraph)
        for token in tokens where token.surface.contains(where: \.isLetter) {
            guard let range = Range(NSRange(location: token.offset, length: token.length), in: text) else { continue }
            text[range].link = URL(string: "wordwell-reader://word?p=\(index)&o=\(token.offset)")
        }
        for word in story.words where word.paragraphIndex == index && (word.isTarget || word.savedAt != nil) {
            guard let ns = StoryReading.range(of: word, in: paragraph), let range = Range(ns, in: text) else { continue }
            text[range].underlineStyle = .single
        }
        return text
    }

    private func openWord(_ url: URL) {
        guard let story, url.scheme == "wordwell-reader",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let p = items.first(where: { $0.name == "p" })?.value.flatMap(Int.init),
              let o = items.first(where: { $0.name == "o" })?.value.flatMap(Int.init),
              tokens.indices.contains(p),
              let token = tokens[p].first(where: { $0.offset == o }) else { return }
        Task { await wordModel.open(token: token, paragraphIndex: p, story: story) }
    }

    /// Runs while the story is on screen in the active app; word cards and reader settings count as reading.
    private func updateReadingClock() {
        if onScreen, story != nil, scenePhase == .active {
            if readingSince == nil { readingSince = .now }
        } else if let since = readingSince {
            readSeconds += max(Date.now.timeIntervalSince(since), 0)
            readingSince = nil
        }
    }

    private func recordReading() {
        guard let story, let seconds = StoryReading.creditedSeconds(active: readSeconds, wordCount: story.wordCount) else { return }
        readSeconds = 0
        let progress = progress
        Task { try? await progress.recordReading(ReadingEvent(durationSeconds: seconds)) }
    }

    private func savePosition() {
        guard let position, story?.readingParagraph != position else { return }
        let now = Date.now
        change {
            $0.readingParagraph = position
            $0.updatedAt = now
        }
    }

    /// Marks the saved word on the current story, so every Story write starts from the latest state.
    private func applySaved(_ saved: ReaderSavedWord) {
        let now = Date.now
        change {
            $0 = StoryReading.markSaved(
                in: $0, lemma: saved.lemma, wordID: saved.wordID, paragraphIndex: saved.paragraphIndex,
                sentence: saved.sentence, surfaceForm: saved.surfaceForm, now: now)
        }
        rebuildTexts()
    }

    /// Applies `edit` to the shown story and, in order after earlier saves, to the stored one, which may hold newer quiz results.
    private func change(_ edit: @escaping @Sendable (inout Story) -> Void) {
        guard var current = story else { return }
        edit(&current)
        story = current
        let previous = saveTask
        let id = id, stories = stories
        saveTask = Task {
            await previous?.value
            _ = try? await stories.update(id: id, edit)
        }
    }

    /// Waits for pending edits, so the quiz sees the words saved a moment ago.
    private func openQuiz() {
        guard !openingQuiz else { return }
        openingQuiz = true
        Task {
            await saveTask?.value
            if openingQuiz { onQuiz() }
        }
    }

    private func markCompleted() {
        guard story?.status != .completed, story != nil else { return }
        let now = Date.now
        change {
            $0.status = .completed
            $0.updatedAt = now
        }
    }
}
