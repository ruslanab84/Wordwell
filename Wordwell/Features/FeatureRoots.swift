import SwiftUI
import WordwellData
import WordwellDesign
import WordwellDomain

struct HomeScreen: View {
    let dictionary: any DictionaryRepository
    let library: any WordLibraryRepository
    let progress: any ProgressRepository
    let illustrations: any IllustrationBindingRepository
    let featuredWord: WordEntry?
    let isLoadingFeaturedWord: Bool
    let featuredReason: String?
    let showsVocabularyReview: Bool
    let libraryRevision: Int
    let onOpenWord: (String) -> Void
    let onSearch: () -> Void
    let onReview: () -> Void
    let onPractice: () -> Void
    let onGrammar: (String) -> Void
    let onReadingStudio: () -> Void

    @State private var review: VocabularyReviewQueue?
    @State private var reviewFailed = false
    @State private var featuredIllustration: IllustrationBinding?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.aiDeviceStatus) private var aiStatus
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let premium = PremiumAccess.shared

    private struct ReviewRequest: Equatable {
        let scenePhase: ScenePhase
        let showsReview: Bool
        let libraryRevision: Int
    }

    private var nextLesson: GrammarLesson? {
        let id = GrammarProgressStore().nextLessonID(freeOnly: !premium.isPremium)
        return GrammarCatalog.all.first { $0.id == id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                header
                search
                reviewCard
                featured
                VStack(spacing: 0) {
                    if let nextLesson {
                        Button { onGrammar(nextLesson.id) } label: {
                            WordwellListRow(title: "Continue grammar", detail: "\(nextLesson.title) · \(nextLesson.cefr.label)") {
                                Image(systemName: "text.book.closed")
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    if aiStatus.showsAI {
                        Button(action: onReadingStudio) {
                            WordwellListRow(title: "Reading Studio", detail: "A short story with your words") {
                                Image(systemName: "book.pages")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Today")
        .toolbarVisibility(.hidden, for: .navigationBar)
        .task(id: ReviewRequest(scenePhase: scenePhase, showsReview: showsVocabularyReview, libraryRevision: libraryRevision)) {
            guard scenePhase == .active, !showsVocabularyReview else { return }
            await loadReview()
        }
        .task(id: featuredWord?.id) {
            featuredIllustration = nil
            guard let featuredWord else { return }
            let binding = try? await illustrations.binding(
                lemma: featuredWord.lemma, partOfSpeech: featuredWord.partOfSpeech,
                senseID: featuredWord.senses.first?.id, context: .dictionaryEntry
            )
            guard !Task.isCancelled else { return }
            featuredIllustration = binding
        }
    }

    private var header: some View {
        HStack {
            Text("Today")
                .font(WordwellType.display(44))
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            RouteLink(route: .profile) {
                Image(systemName: "person.crop.circle")
                    .font(.title2)
                    .frame(width: 44, height: 44)
                    .background(WordwellColor.surface, in: Circle())
                    .overlay { Circle().strokeBorder(WordwellColor.border) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(WordwellColor.accent)
            .accessibilityLabel("Profile")
        }
    }

    private var search: some View {
        Button(action: onSearch) {
            Label("Search the dictionary", systemImage: "magnifyingglass")
                .font(WordwellType.body)
                .foregroundStyle(WordwellColor.secondaryText)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(WordwellColor.surface, in: .rect(cornerRadius: WordwellLayout.cardRadius))
                .overlay { RoundedRectangle(cornerRadius: WordwellLayout.cardRadius).strokeBorder(WordwellColor.border) }
        }
        .buttonStyle(.plain)
    }

    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Vocabulary review")
                .font(WordwellType.sectionLabel)
                .foregroundStyle(WordwellColor.accent)

            if reviewFailed {
                WordwellBodyText("Your review queue could not be loaded.", secondary: true)
                Button("Try again") { Task { await loadReview() } }
                    .buttonStyle(WordwellButtonStyle(.secondary))
            } else if let review {
                if review.words.isEmpty {
                    Text(review.hasSavedWords ? "All caught up" : "Start with a word")
                        .font(WordwellType.display(29, weight: .semibold, relativeTo: .title))
                        .foregroundStyle(WordwellColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    WordwellBodyText(review.hasSavedWords ? "Your saved words will appear here when they’re due."
                                                          : "Save a word from the dictionary to review it here.", secondary: true)
                    if review.hasSavedWords {
                        Button("See practice options", action: onPractice)
                            .buttonStyle(WordwellButtonStyle(.secondary))
                    }
                } else {
                    Text(review.words.count == 1 ? "1 word due" : "\(review.words.count) words due")
                        .font(WordwellType.display(29, weight: .semibold, relativeTo: .title))
                        .foregroundStyle(WordwellColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Button(action: onReview) {
                        Label("Start review", systemImage: "arrow.right")
                    }
                    .buttonStyle(WordwellButtonStyle(.accent))
                }
            } else {
                ProgressView("Preparing review")
                    .font(WordwellType.body)
                    .tint(WordwellColor.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WordwellColor.accentSurface, in: .rect(cornerRadius: WordwellLayout.cardRadius))
    }

    private var featured: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(featuredReason == nil ? "Word of the day" : "New word for you")
                .font(WordwellType.cardHeadline)
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)

            if isLoadingFeaturedWord {
                WordwellCard { ProgressView("Loading word") }
            } else if let featuredWord {
                Button { onOpenWord(featuredWord.id) } label: {
                    WordwellCard {
                        let illustration = featuredIllustration.map { BoundIllustration(binding: $0, framed: true) }
                        if let illustration, illustration.isUnlocked {
                            if dynamicTypeSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 12) {
                                    featuredText(featuredWord)
                                    illustration.frame(maxWidth: 180)
                                }
                            } else {
                                HStack(spacing: 12) {
                                    featuredText(featuredWord)
                                    illustration.frame(width: 112)
                                }
                            }
                        } else {
                            featuredText(featuredWord)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Read the dictionary entry")
            } else {
                WordwellBodyText("The dictionary is unavailable right now.", secondary: true)
            }
        }
    }

    private func featuredText(_ word: WordEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(word.word)
                .font(WordwellType.headword)
                .foregroundStyle(WordwellColor.ink)
            if let featuredReason {
                WordwellBodyText(featuredReason, secondary: true)
            }
            if let definition = word.senses.first?.definition {
                WordwellBodyText(definition, secondary: true)
            }
            Image(systemName: "arrow.right")
                .foregroundStyle(WordwellColor.accent)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadReview() async {
        do {
            let queue = try await VocabularyReviewQueue.load(dictionary: dictionary, library: library, progress: progress)
            guard !Task.isCancelled else { return }
            review = queue
            reviewFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            reviewFailed = true
        }
    }
}
