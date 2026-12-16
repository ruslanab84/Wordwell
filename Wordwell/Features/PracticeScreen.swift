import SwiftUI
import WordwellAICore
import WordwellDesign
import WordwellData
import WordwellDomain

struct PracticeScreen: View {
    let progress: any ProgressRepository
    let onStartReview: () -> Void
    let onStartSpeaking: () -> Void
    let onStartListening: () -> Void
    let onStartQuiz: () -> Void
    let onStartSkillsCheck: () -> Void
    let onStartConversation: () -> Void
    let onStartImproveSentence: () -> Void
    let onStartQuizMe: () -> Void
    let onStartReadingStudio: () -> Void
    let onStartGrammar: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.aiDeviceStatus) private var aiStatus
    @State private var summary: PracticeSummary?
    @State private var activityUnavailable = false
    @State private var hasSkillsCheckDraft = false
    @State private var latestSkillsCheck: SkillsCheckResult?
    private let premium = PremiumAccess.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                ScreenHeader(title: "Practice", subtitle: "Small steps, real progress every day") {
                    Image("PracticeArtwork")
                        .resizable()
                        .renderingMode(.template)
                        .scaledToFit()
                        .frame(width: 140, height: 110)
                        .foregroundStyle(WordwellColor.lineArt)
                }

                Text("Today’s practice")
                    .font(WordwellType.cardHeadline)
                    .foregroundStyle(WordwellColor.ink)
                    .accessibilityAddTraits(.isHeader)

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 8) { stats }
                } else {
                    HStack(alignment: .top, spacing: 8) { stats }
                        .fixedSize(horizontal: false, vertical: true)
                }

                if activityUnavailable {
                    WordwellBodyText("Today’s activity could not be loaded.", secondary: true)
                }

                if !premium.isPremium {
                    let left = premium.remaining(.practice)
                    WordwellBodyText(left == 0 ? "No free sessions left today. Review, listening, and quizzes are unlimited with Premium."
                                               : "\(left) of \(FreeTier.practiceSessionsPerDay) free sessions left today.",
                                     secondary: true)
                }

                Button { if premium.canUse(.practice) { onStartReview() } } label: {
                    WordwellListRow(title: "Vocabulary review", detail: "Revisit saved words and strengthen your memory") {
                        Image(systemName: "book.closed")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Start reviewing saved words")

                Button(action: onStartSpeaking) {
                    WordwellListRow(title: "Speaking", detail: "Topic of the day from your words") {
                        Image(systemName: "mic")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Start a speaking session")
                if aiStatus.showsAI {
                    Button(action: onStartConversation) {
                        WordwellListRow(title: "Conversation", detail: "Role-play a real situation with on-device AI") {
                            Image(systemName: "bubble.left.and.bubble.right")
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Pick a scene and chat in English")
                    Button(action: onStartImproveSentence) {
                        WordwellListRow(title: "Improve my sentence", detail: "Write a sentence and get on-device corrections") {
                            Image(systemName: "pencil.and.outline")
                        }
                    }
                    .buttonStyle(.plain)
                    Button(action: onStartQuizMe) {
                        WordwellListRow(title: "Quiz Me", detail: "On-device questions on your weak words") {
                            Image(systemName: "questionmark.bubble")
                        }
                    }
                    .buttonStyle(.plain)
                    Button(action: onStartReadingStudio) {
                        WordwellListRow(title: "Reading Studio", detail: "Stories from your words") {
                            Image(systemName: "book.pages")
                        }
                    }
                    .buttonStyle(.plain)
                }
                Button { if premium.consume(.practice) { onStartListening() } } label: {
                    WordwellListRow(title: "Listening", detail: "Hear words and choose what you heard") {
                        Image(systemName: "headphones")
                    }
                }
                .buttonStyle(.plain)
                Button { if premium.consume(.practice) { onStartQuiz() } } label: {
                    WordwellListRow(title: "Quick quiz", detail: "Test your understanding") {
                        Image(systemName: "list.bullet.rectangle")
                    }
                }
                .buttonStyle(.plain)
                Button(action: onStartGrammar) {
                    WordwellListRow(title: "Grammar practice", detail: "Exercises for the lesson you know least") {
                        Image(systemName: "text.book.closed")
                    }
                }
                .buttonStyle(.plain)

                Button(action: onStartSkillsCheck) {
                    WordwellListRow(title: "English Skills Check",
                                    detail: hasSkillsCheckDraft ? "Continue your four-part session" : "Read, listen, write, and speak · about \(SkillsCheckPack.standard.suggestedMinutes.reduce(0, +)) minutes") {
                        Image(systemName: "checklist")
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint(hasSkillsCheckDraft ? "Continue your saved session" : "Start a four-part skills check")

                if let latestSkillsCheck, premium.isPremium {
                    WordwellBodyText("Latest check: \(latestSkillsCheck.readingCorrect)/5 reading · " +
                                     (latestSkillsCheck.listeningCorrect.map { "\($0)/5 listening" } ?? "listening unavailable") +
                                     (latestSkillsCheck.writingLevel.map { " · writing \($0)" } ?? "") +
                                     (latestSkillsCheck.speakingLevel.map { " · speaking \($0)" } ?? ""),
                                     secondary: true)
                }

                Text("A little progress each day adds up.")
                    .font(WordwellType.display(16, weight: .regular, relativeTo: .body))
                    .italic()
                    .foregroundStyle(WordwellColor.secondaryText)
                    .padding(.top, 10)
            }
            .padding(.horizontal, WordwellLayout.screenPadding)
            .padding(.vertical, WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .onAppear {
            hasSkillsCheckDraft = SkillsCheckDraftStore().load() != nil
            Task { await loadSummary() }
        }
    }

    @ViewBuilder
    private var stats: some View {
        WordwellStatBox(value: summary.map { String($0.dayStreak) } ?? "–", label: "day streak") {
            Image(systemName: "flame")
        }
        WordwellStatBox(value: summary.map { String($0.minutesToday) } ?? "–", label: "minutes today") {
            Image(systemName: "clock")
        }
        WordwellStatBox(value: summary.map { String($0.wordsReviewedToday) } ?? "–", label: "words reviewed") {
            Image(systemName: "book")
        }
    }

    private func loadSummary() async {
        latestSkillsCheck = try? await progress.latestSkillsCheck()
        do {
            summary = try await progress.practiceSummary()
            activityUnavailable = false
        } catch {
            activityUnavailable = true
        }
    }
}
