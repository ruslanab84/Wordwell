import SwiftUI
import WordwellAICore
import WordwellDesign
import WordwellDomain

/// Reads a saved story: every word opens a card, target and saved words are underlined, the position is kept.
struct StoryReaderScreen: View {
    let id: UUID
    let stories: any StoryRepository
    let settings: any LearningSettingsRepository
    let player: PronunciationPlayer

    @State private var wordModel: ReaderWordModel
    @State private var story: Story?
    @State private var loaded = false
    /// Tokens and link-annotated text per paragraph, built on load (and after a save), never in `body`.
    @State private var tokens: [[StoryToken]] = []
    @State private var texts: [AttributedString] = []
    @State private var position: Int?
    @State private var reachedEnd = false
    @State private var variant: EnglishVariant = .us
    @State private var showsSettings = false
    /// Position and completion saves run one after another, each writing the latest story.
    @State private var saveTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var inheritedColorScheme

    @AppStorage("reader.fontScale") private var fontScale = 1.0
    @AppStorage("reader.lineSpacing") private var lineSpacingSetting = "regular"
    @AppStorage("reader.theme") private var theme = "system"
    @ScaledMetric(relativeTo: .body) private var compactSpacing = 4.0
    @ScaledMetric(relativeTo: .body) private var regularSpacing = 8.0
    @ScaledMetric(relativeTo: .body) private var relaxedSpacing = 12.0

    init(id: UUID, stories: any StoryRepository, dictionary: any DictionaryRepository,
         library: any WordLibraryRepository, settings: any LearningSettingsRepository, player: PronunciationPlayer) {
        self.id = id
        self.stories = stories
        self.settings = settings
        self.player = player
        _wordModel = State(initialValue: ReaderWordModel(dictionary: dictionary, library: library, stories: stories))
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
            ReaderWordCard(model: wordModel, variant: variant, player: player) { updated in
                story = updated
                rebuildTexts()
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(colorScheme)
        }
        // The app root's own preferredColorScheme wins over a pushed screen's, so the reader overrides its environment.
        .environment(\.colorScheme, colorScheme ?? inheritedColorScheme)
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        .task { await load() }
        .onDisappear { savePosition() }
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
                VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                    ForEach(texts.indices, id: \.self) { index in
                        Text(texts[index])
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
                        if visible { markCompleted() }
                    }
                if !story.missingTargetLemmas.isEmpty {
                    WordwellBodyText("These words didn't make it into the story and stay due: "
                                     + story.missingTargetLemmas.joined(separator: ", "), secondary: true)
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition(id: $position, anchor: .top)
        // A position set before the ScrollView exists is ignored, so the saved one is applied once it appears.
        .onAppear { position = story.readingParagraph.map { min($0, story.paragraphs.count - 1) } }
        .onChange(of: position) { savePosition() }
        .tint(WordwellColor.ink)
        .environment(\.openURL, OpenURLAction { url in
            openWord(url)
            return .handled
        })
    }

    private func load() async {
        guard story == nil else { return }
        variant = (try? await settings.profile())?.preferredEnglishVariant ?? .us
        guard var found = try? await stories.story(id: id) else { loaded = true; return }
        if found.status == .new {
            found.status = .inProgress
            found.updatedAt = .now
            try? await stories.save(found)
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

    private func savePosition() {
        guard var current = story, let position, current.readingParagraph != position else { return }
        current.readingParagraph = position
        current.updatedAt = .now
        story = current
        persist()
    }

    private func persist() {
        let previous = saveTask
        saveTask = Task {
            await previous?.value
            if let story { try? await stories.save(story) }
        }
    }

    private func markCompleted() {
        guard var current = story, current.status != .completed else { return }
        current.status = .completed
        current.updatedAt = .now
        story = current
        persist()
    }
}
