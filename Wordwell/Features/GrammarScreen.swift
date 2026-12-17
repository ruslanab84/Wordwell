import SwiftUI
import WordwellAICore
import WordwellAIFoundationModels
import WordwellData
import WordwellDesign
import WordwellDomain

struct GrammarScreen: View {
    let settings: any LearningSettingsRepository
    @State private var level: GrammarCEFR?
    @State private var query = ""
    @State private var reviewDue = 0

    private var results: [GrammarLesson] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return GrammarCatalog.all.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.summary.localizedCaseInsensitiveContains(q)
        }
    }

    private var categories: [GrammarCategory] {
        GrammarCategory.allCases.filter { !GrammarCatalog.lessons(in: $0, level: level).isEmpty }
    }

    var body: some View {
        FeaturePage(title: "Grammar", subtitle: "Clear explanations, examples, and pictures") {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                if results.isEmpty {
                    WordwellBodyText("No lessons match “\(query)”.", secondary: true)
                }
                ForEach(results) { lesson in
                    RouteLink(route: AppRoute.grammarLesson(id: lesson.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lesson.title)
                                .font(WordwellType.body.weight(.semibold))
                                .foregroundStyle(WordwellColor.ink)
                            Text(lesson.summary)
                                .font(WordwellType.meta)
                                .foregroundStyle(WordwellColor.secondaryText)
                        }
                        .frame(maxWidth: .infinity, minHeight: WordwellLayout.minimumTouchTarget, alignment: .leading)
                        .padding(.vertical, WordwellLayout.rowPadding)
                        .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            } else {
            Picker("Level", selection: $level) {
                Text("All").tag(GrammarCEFR?.none)
                ForEach(GrammarCEFR.allCases, id: \.self) { Text($0.label).tag(GrammarCEFR?.some($0)) }
            }
            .pickerStyle(.segmented)

            if reviewDue > 0 {
                RouteLink(route: .grammarReview) {
                    WordwellListRow(title: "Review mistakes",
                                    detail: "\(reviewDue) \(reviewDue == 1 ? "question" : "questions") due") {
                        Image(systemName: "arrow.counterclockwise")
                    }
                }
                .buttonStyle(.plain)
            }

            // Value links only: a closure link in a path-bound stack stays above every later path entry.
            NavigationLink(value: AppRoute.grammarMistakes) {
                WordwellListRow(title: "Common mistakes",
                                detail: "Quick fixes from every lesson, searchable") {
                    Image(systemName: "exclamationmark.bubble")
                }
            }
            .buttonStyle(.plain)

            NavigationLink(value: AppRoute.collocations) {
                WordwellListRow(title: "Collocations",
                                detail: "\(CollocationCatalog.all.count) word partners · make a decision, heavy rain") {
                    Image(systemName: "link.badge.plus")
                }
            }
            .buttonStyle(.plain)

            ForEach(categories) { category in
                NavigationLink(value: AppRoute.grammarCategory(category, level: level)) {
                    let count = GrammarCatalog.lessons(in: category, level: level).count
                    WordwellListRow(title: category.rawValue,
                                    detail: "\(count) \(count == 1 ? "lesson" : "lessons") · \(category.summary)") {
                        Image(systemName: category.symbol)
                    }
                }
                .buttonStyle(.plain)
            }
            }
        }
        .searchable(text: $query, prompt: "Search lessons")
        .onAppear { reviewDue = GrammarReviewStore().due().count }
    }
}

/// Entry point for `AppRoute.grammarLesson`.
struct GrammarLessonRoute: View {
    let id: String
    let settings: any LearningSettingsRepository

    var body: some View {
        if let lesson = GrammarCatalog.all.first(where: { $0.id == id }) {
            GrammarLessonScreen(lesson: lesson, settings: settings)
        } else {
            ContentUnavailableView("Lesson unavailable", systemImage: "text.book.closed")
        }
    }
}

struct GrammarMistakesScreen: View {
    let settings: any LearningSettingsRepository
    @State private var query = ""

    private var lessons: [GrammarLesson] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? GrammarCatalog.all : GrammarCatalog.all.filter {
            let m = $0.mistake
            return [m.wrong, m.right, m.why, $0.title].contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        FeaturePage(title: "Common mistakes", subtitle: "Tap a mistake to open its lesson") {
            ForEach(lessons) { lesson in
                RouteLink(route: AppRoute.grammarLesson(id: lesson.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lesson.title)
                            .font(WordwellType.body.weight(.semibold))
                            .foregroundStyle(WordwellColor.ink)
                        GrammarMistakeView(mistake: lesson.mistake)
                    }
                    .frame(maxWidth: .infinity, minHeight: WordwellLayout.minimumTouchTarget, alignment: .leading)
                    .padding(.vertical, WordwellLayout.rowPadding)
                    .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
        }
        .searchable(text: $query, prompt: "Search mistakes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct GrammarCategoryScreen: View {
    let category: GrammarCategory
    let level: GrammarCEFR?
    let settings: any LearningSettingsRepository
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        FeaturePage(title: category.rawValue, subtitle: category.summary) {
            WordwellCard {
                WordwellBodyText(category.overview)
            }

            Text("Explore the lessons")
                .font(WordwellType.cardHeadline)
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)

            ForEach(Array(GrammarCatalog.lessons(in: category, level: level).enumerated()), id: \.element.id) { _, lesson in
                RouteLink(route: AppRoute.grammarLesson(id: lesson.id)) {
                    HStack(spacing: 12) {
                        Image(systemName: category.symbol)
                            .frame(width: 24, height: 24)
                            .foregroundStyle(WordwellColor.lineArt)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            if dynamicTypeSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 4) { lessonHeading(lesson) }
                            } else {
                                HStack(alignment: .firstTextBaseline, spacing: 8) { lessonHeading(lesson) }
                            }
                            Text(lesson.summary)
                                .font(WordwellType.meta)
                                .foregroundStyle(WordwellColor.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if !lesson.isFree && !PremiumAccess.shared.isPremium {
                            Image(systemName: "lock")
                                .foregroundStyle(WordwellColor.mutedIcon)
                                .accessibilityLabel("Premium lesson")
                        }
                        if GrammarProgressStore().isDone(lesson.id) {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(WordwellColor.ink)
                                .accessibilityLabel("Practice completed")
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WordwellColor.mutedIcon)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, WordwellLayout.rowPadding)
                    .frame(minHeight: WordwellLayout.minimumTouchTarget)
                    .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func lessonHeading(_ lesson: GrammarLesson) -> some View {
        let unit = (GrammarCatalog.lessons(in: category).firstIndex { $0.id == lesson.id } ?? 0) + 1
        Text("\(unit). \(lesson.title)")
            .font(WordwellType.body)
            .foregroundStyle(WordwellColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        levelBadge(for: lesson.cefr)
    }
}

private struct GrammarLessonScreen: View {
    let lesson: GrammarLesson
    let settings: any LearningSettingsRepository
    @State private var aiAccess: AIAccess = .checking
    @State private var aiPhase: AIPhase = .idle
    @State private var aiTask: Task<Void, Never>?

    private enum AIAccess { case checking, ready, disabled, unavailable, failed }
    private enum AIPhase: Equatable { case idle, loading, answer(String), unavailable, failed }

    var body: some View {
        Group {
            if lesson.isFree || PremiumAccess.shared.isPremium {
                content
            } else {
                FeaturePage(title: lesson.title, subtitle: lesson.summary) {
                    levelBadge(for: lesson.cefr)
                    PremiumLockedCard(title: "This lesson is part of Verbalex Premium",
                                      detail: "All A1 lessons are free. Premium unlocks every level.")
                }
            }
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Lesson")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                VStack(alignment: .leading, spacing: 10) {
                    levelBadge(for: lesson.cefr)
                    Text(lesson.title)
                        .font(WordwellType.display(38))
                        .foregroundStyle(WordwellColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    WordwellBodyText(lesson.summary, secondary: true)
                }

                WordwellCard {
                    VStack(spacing: 8) {
                        GrammarPicture(diagram: lesson.diagram, caption: lesson.diagramCaption)
                        WordwellBodyText(lesson.diagramCaption, secondary: true)
                            .multilineTextAlignment(.center)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity)
                }

                section("Examples") {
                    ForEach(lesson.examples.indices, id: \.self) { index in
                        let example = lesson.examples[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text(example.sentence)
                                .font(WordwellType.body.weight(.semibold))
                                .foregroundStyle(WordwellColor.ink)
                            Text(example.meaning)
                                .font(WordwellType.meta)
                                .foregroundStyle(WordwellColor.secondaryText)
                        }
                        .padding(.vertical, 4)
                        if index < lesson.examples.count - 1 { Divider() }
                    }
                }
                Divider()
                section("How to form it") { WordwellBodyText(lesson.form) }
                section("When to use it") { WordwellBodyText(lesson.use) }
                WordwellCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Common mistake")
                            .font(WordwellType.sectionLabel)
                            .foregroundStyle(WordwellColor.secondaryText)
                        GrammarMistakeView(mistake: lesson.mistake)
                    }
                }
                related
                AIGate { aiExplanation.task { await loadAIAccess() } }
                if lesson.id == "phrasal-verbs" {
                    PhrasalVerbGallery()
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !lesson.exercises.isEmpty {
                NavigationLink(value: AppRoute.grammarPractice(id: lesson.id)) {
                    Text("Practice this lesson").frame(maxWidth: .infinity)
                }
                .buttonStyle(WordwellButtonStyle(.accent))
                .padding(.horizontal, WordwellLayout.screenPadding)
                .padding(.vertical, 12)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
                .background(WordwellColor.paper)
            }
        }
        .onDisappear { stopAI() }
    }

    @ViewBuilder
    private var related: some View {
        let ids = GrammarCatalog.related[lesson.id] ?? []
        let lessons = ids.compactMap { id in GrammarCatalog.all.first { $0.id == id } }
        if !lessons.isEmpty {
            section("Related lessons") {
                ForEach(lessons) { other in
                    NavigationLink(value: AppRoute.grammarLesson(id: other.id)) {
                        HStack {
                            Text(other.title)
                                .font(WordwellType.body)
                                .foregroundStyle(WordwellColor.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(WordwellColor.mutedIcon)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: WordwellLayout.minimumTouchTarget)
                        .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var aiExplanation: some View {
        VStack(alignment: .leading, spacing: 12) {
            section("AI explanation") {
                switch aiAccess {
                case .checking:
                    ProgressView("Checking AI availability")
                case .ready:
                    WordwellPrivacyCue()
                    Button(aiPhase == .loading ? "Explaining…" : "Explain with AI") { requestAI() }
                        .buttonStyle(WordwellButtonStyle(.secondary))
                        .disabled(aiPhase == .loading)
                case .disabled:
                    WordwellBodyText("On-device AI is turned off in Settings.", secondary: true)
                case .unavailable:
                    WordwellBodyText("AI is unavailable on this device. The lesson above is still available.", secondary: true)
                case .failed:
                    WordwellBodyText("AI settings could not be loaded.", secondary: true)
                }
            }
            switch aiPhase {
            case .idle: EmptyView()
            case .loading:
                WordwellCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            ProgressView()
                            WordwellBodyText("Preparing an explanation on this device…", secondary: true)
                        }
                        Button("Stop") { stopAI() }
                            .buttonStyle(WordwellButtonStyle(.secondary))
                    }
                }
            case .answer(let answer):
                WordwellCard { WordwellBodyText(answer) }
            case .unavailable:
                WordwellBodyText("AI is unavailable right now. Please try again later.", secondary: true)
            case .failed:
                WordwellBodyText("Could not prepare an AI explanation. Please try again.", secondary: true)
            }
        }
    }

    private func loadAIAccess() async {
        guard let profile = try? await settings.profile() else { aiAccess = .failed; return }
        guard profile.aiEnabled else { aiAccess = .disabled; return }
        aiAccess = GrammarAI.availability().isAvailable ? .ready : .unavailable
    }

    private func requestAI() {
        stopAI()
        aiPhase = .loading
        aiTask = Task {
            await loadAIAccess()
            guard aiAccess == .ready, !Task.isCancelled else { aiPhase = .idle; return }
            guard PremiumAccess.shared.unlock() else { aiPhase = .idle; return }
            let language = try? await settings.profile().explanationLanguage
            let context = GrammarLessonContext(
                id: lesson.id, title: lesson.title, level: lesson.cefr.label,
                use: lesson.use, form: lesson.form,
                examples: lesson.examples.map { "\($0.sentence) — \($0.meaning)" },
                commonMistake: lesson.commonMistake
            )
            do {
                let answer = try await GrammarAI.explain(context, languageCode: language)
                try Task.checkCancellation()
                aiPhase = .answer(answer)
            } catch is CancellationError {
                aiPhase = .idle
            } catch let error as AIError {
                switch error {
                case .unavailable, .unsupportedLanguage: aiPhase = .unavailable
                case .cancelled: aiPhase = .idle
                default: aiPhase = .failed
                }
            } catch {
                aiPhase = .failed
            }
        }
    }

    private func stopAI() {
        aiTask?.cancel()
        aiTask = nil
        aiPhase = .idle
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(WordwellType.cardHeadline)
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

/// Wrong / right / why. Meaning is carried by icon and label, not colour.
struct CollocationsScreen: View {
    @State private var query = ""

    private var items: [Collocation] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? CollocationCatalog.all : CollocationCatalog.all.filter {
            [$0.phrase, $0.example, $0.group].contains { $0.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        FeaturePage(title: "Collocations", subtitle: "Words that naturally go together") {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(CollocationCatalog.groups, id: \.self) { group in
                    let rows = CollocationCatalog.all.filter { $0.group == group }
                    RouteLink(route: .collocationGroup(group)) {
                        WordwellListRow(title: group.capitalized,
                                        detail: "\(rows.count) · \(rows.prefix(2).map(\.phrase).joined(separator: ", "))") {
                            Image(systemName: "link")
                        }
                    }
                    .buttonStyle(.plain)
                }
            } else {
                let shown = items
                if shown.isEmpty {
                    WordwellBodyText("No collocations match “\(query)”.", secondary: true)
                }
                ForEach(shown) { CollocationRow(item: $0) }
            }
        }
        .searchable(text: $query, prompt: "Search collocations")
    }
}

struct CollocationGroupScreen: View {
    let group: String
    let items: [Collocation]

    var body: some View {
        FeaturePage(title: group.capitalized, subtitle: "\(items.count) collocations") {
            ForEach(items) { CollocationRow(item: $0) }
        }
    }
}

private struct CollocationRow: View {
    let item: Collocation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.phrase)
                .font(WordwellType.body.weight(.semibold))
                .foregroundStyle(WordwellColor.ink)
            Text(item.example)
                .font(WordwellType.body)
                .foregroundStyle(WordwellColor.ink)
            if let more = item.example2 {
                Text(more)
                    .font(WordwellType.meta)
                    .foregroundStyle(WordwellColor.secondaryText)
            }
            if let wrong = item.wrong {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityLabel("Not")
                    Text(wrong).strikethrough()
                }
                .font(WordwellType.meta)
                .foregroundStyle(WordwellColor.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, minHeight: WordwellLayout.minimumTouchTarget, alignment: .leading)
        .padding(.vertical, WordwellLayout.rowPadding)
        .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }
}

private struct GrammarMistakeView: View {
    let mistake: GrammarMistake

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            line("xmark", "Wrong", mistake.wrong, strike: true)
            line("checkmark", "Right", mistake.right, strike: false)
            Text(mistake.why)
                .font(WordwellType.meta)
                .foregroundStyle(WordwellColor.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func line(_ symbol: String, _ label: String, _ text: String, strike: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 16)
                .accessibilityLabel(label)
            Text(text)
                .font(WordwellType.body.weight(strike ? .regular : .semibold))
                .strikethrough(strike)
                .foregroundStyle(WordwellColor.ink)
        }
    }
}

struct GrammarPracticeRoute: View {
    let id: String
    let settings: any LearningSettingsRepository

    var body: some View {
        Group {
            if let lesson = GrammarCatalog.all.first(where: { $0.id == id }), !lesson.exercises.isEmpty {
                FeaturePage(title: lesson.title, subtitle: "Practice") {
                    if lesson.isFree || PremiumAccess.shared.isPremium {
                        let items = lesson.exercises.indices.map { GrammarReviewItem(lessonID: id, index: $0) }
                        WordwellCard { GrammarQuiz(items: items, isReview: false, settings: settings) }
                    } else {
                        PremiumLockedCard(title: "These exercises are part of Verbalex Premium",
                                          detail: "All A1 lessons are free. Premium unlocks every level.")
                    }
                }
            } else {
                ContentUnavailableView("Exercises unavailable", systemImage: "pencil.line")
            }
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Grammar practice")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
    }
}

struct GrammarReviewScreen: View {
    let settings: any LearningSettingsRepository
    @State private var items = GrammarReviewStore().due()

    var body: some View {
        FeaturePage(title: "Review mistakes", subtitle: "Questions you missed come back after 1, 3 and 7 days") {
            if items.isEmpty {
                WordwellBodyText("Nothing to review right now.", secondary: true)
            } else {
                WordwellCard { GrammarQuiz(items: items, isReview: true, settings: settings) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Multiple-choice run over practice questions. Wrong answers join the review queue;
/// in review mode every answer moves the question along (or back) in the queue.
private struct GrammarQuiz: View {
    let items: [GrammarReviewItem]
    let isReview: Bool
    let settings: any LearningSettingsRepository
    private let progress = GrammarProgressStore()
    private let review = GrammarReviewStore()
    @State private var index = 0
    @State private var picked: Int?
    @State private var score = 0
    @State private var finished = false
    @State private var typed = ""
    /// Wrong typed answer (nil while unanswered or answered by choice).
    @State private var typedWrong: String?
    @AppStorage("grammar.practice.typing") private var typing = false

    private var answered: Bool { picked != nil || typedWrong != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Answer by", selection: $typing) {
                Text("Choose").tag(false)
                Text("Type").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(answered)
            if finished {
                summary
            } else if let exercise = items[index].exercise {
                question(exercise, lesson: GrammarCatalog.all.first { $0.id == items[index].lessonID })
            }
        }
    }

    @ViewBuilder
    private func question(_ item: GrammarExercise, lesson: GrammarLesson?) -> some View {
        Text("Question \(index + 1) of \(items.count)")
            .font(WordwellType.meta)
            .foregroundStyle(WordwellColor.secondaryText)
        if isReview, let lesson {
            Text(lesson.title)
                .font(WordwellType.meta)
                .foregroundStyle(WordwellColor.secondaryText)
        }
        Text(item.prompt)
            .font(WordwellType.body.weight(.semibold))
            .foregroundStyle(WordwellColor.ink)
        if typing && item.prompt.contains("___") {
            typedAnswer(item)
        } else {
        ForEach(item.options.indices, id: \.self) { option in
            Button { choose(option, in: item) } label: {
                HStack {
                    Text(item.options[option])
                    Spacer()
                    if let picked, option == item.answer || option == picked {
                        Image(systemName: option == item.answer ? "checkmark" : "xmark")
                            .accessibilityLabel(option == item.answer ? "Correct answer" : "Wrong answer")
                    }
                }
                .font(WordwellType.body)
                .foregroundStyle(WordwellColor.ink)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: WordwellLayout.minimumTouchTarget, alignment: .leading)
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(WordwellColor.ink, lineWidth: picked != nil && option == item.answer ? 2 : 1)
                }
            }
            .buttonStyle(.plain)
            .disabled(picked != nil)
        }
        }
        if answered {
            WordwellBodyText(item.explanation, secondary: true)
            if let chosen = typedWrong ?? picked.flatMap({ $0 == item.answer ? nil : item.options[$0] }), let lesson {
                ExplainMistakeCard(
                    mistake: MistakeContext(
                        kind: .grammar, topic: lesson.title, prompt: item.prompt,
                        chosen: chosen, correct: item.options[item.answer],
                        fact: "\(lesson.use) \(lesson.form) \(item.explanation)"),
                    settings: settings)
                    .id(index)
            }
            Button(index + 1 < items.count ? "Next" : "See result") { advance() }
                .buttonStyle(WordwellButtonStyle(.primary))
        }
    }

    @ViewBuilder
    private func typedAnswer(_ item: GrammarExercise) -> some View {
        TextField("Type the missing words", text: $typed)
            .font(WordwellType.body)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .onSubmit { check(item) }
            .padding(.horizontal, 14)
            .frame(minHeight: WordwellLayout.minimumTouchTarget)
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(WordwellColor.ink, lineWidth: 1) }
            .disabled(answered)
        if answered {
            Label(typedWrong == nil ? "Correct" : "Answer: \(item.options[item.answer])",
                  systemImage: typedWrong == nil ? "checkmark" : "xmark")
                .font(WordwellType.body.weight(.semibold))
                .foregroundStyle(WordwellColor.ink)
        } else {
            Button("Check") { check(item) }
                .buttonStyle(WordwellButtonStyle(.primary))
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func check(_ item: GrammarExercise) {
        guard !answered, !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if GrammarAnswer.matches(typed, item.options[item.answer]) {
            choose(item.answer, in: item)
        } else {
            typedWrong = typed
            record(correct: false)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(score) of \(items.count) correct")
                .font(WordwellType.cardHeadline)
                .foregroundStyle(WordwellColor.ink)
            if !isReview {
                Button("Try again") { index = 0; picked = nil; typed = ""; typedWrong = nil; score = 0; finished = false }
                    .buttonStyle(WordwellButtonStyle(.secondary))
            }
        }
    }

    private func choose(_ option: Int, in item: GrammarExercise) {
        picked = option
        record(correct: option == item.answer)
    }

    private func record(correct: Bool) {
        let current = items[index]
        if correct {
            score += 1
            if isReview { review.recordCorrect(current) }
        } else {
            review.recordWrong(lessonID: current.lessonID, index: current.index)
        }
    }

    private func advance() {
        picked = nil
        typed = ""
        typedWrong = nil
        if index + 1 < items.count {
            index += 1
        } else {
            if !isReview, let lessonID = items.first?.lessonID { progress.record(lessonID, score: score) }
            finished = true
        }
    }
}

private struct GrammarPicture: View {
    let diagram: GrammarDiagram
    let caption: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            switch diagram {
            case .timeline(let moment):
                timeline(moment)
            case .place:
                placePicture
            case .compare(let labels):
                comparison(labels)
            case .flow(let labels):
                flow(labels)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Diagram: \(diagram.labels.joined(separator: ", ")). \(caption)")
    }

    private func timeline(_ moment: GrammarTimeline) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                Text("PAST")
                Spacer()
                Text("NOW")
                Spacer()
                Text("FUTURE")
            }
            .font(WordwellType.badge)
            .foregroundStyle(WordwellColor.secondaryText)

            HStack(spacing: 0) {
                marker(moment == .past || moment == .pastPeriod || moment == .pastToNow || moment == .repeated)
                Rectangle()
                    .fill(moment == .pastToNow ? WordwellColor.accent : WordwellColor.border)
                    .frame(height: moment == .pastToNow ? 5 : 2)
                    .overlay(alignment: .leading) {
                        if moment == .pastPeriod {
                            Capsule().fill(WordwellColor.accent).frame(width: 36, height: 5)
                        }
                    }
                marker(moment == .now || moment == .pastToNow || moment == .repeated)
                Rectangle()
                    .fill(WordwellColor.border)
                    .frame(height: 2)
                marker(moment == .future || moment == .repeated)
            }
        }
        .padding(.vertical, 14)
    }

    private func marker(_ active: Bool) -> some View {
        Circle()
            .fill(active ? WordwellColor.accent : WordwellColor.surface)
            .frame(width: 16, height: 16)
            .overlay { Circle().strokeBorder(WordwellColor.accent, lineWidth: 1.5) }
    }

    private var placePicture: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 14) { placeItems }
            } else {
                HStack(spacing: 10) { placeItems }
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var placeItems: some View {
        placeItem("in", ballOffset: 0)
        placeItem("on", ballOffset: -20)
        placeItem("under", ballOffset: 20)
    }

    private func placeItem(_ label: String, ballOffset: CGFloat) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(WordwellColor.ink, lineWidth: 2)
                    .frame(width: 46, height: 28)
                Circle()
                    .fill(WordwellColor.ink)
                    .frame(width: 12, height: 12)
                    .offset(y: ballOffset)
            }
            .frame(width: 62, height: 80)
            Text(label)
                .font(WordwellType.button)
                .foregroundStyle(WordwellColor.ink)
        }
        .frame(maxWidth: .infinity)
    }

    private func comparison(_ labels: [String]) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { comparisonItems(labels) }
            } else {
                HStack(alignment: .top, spacing: 8) { comparisonItems(labels) }
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func comparisonItems(_ labels: [String]) -> some View {
        ForEach(labels.indices, id: \.self) { index in
            Text(labels[index])
                .font(WordwellType.meta)
                .foregroundStyle(WordwellColor.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 64)
                .padding(.horizontal, 6)
                .background(WordwellColor.paper, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(WordwellColor.border) }
        }
    }

    private func flow(_ labels: [String]) -> some View {
        VStack(spacing: 6) {
            ForEach(labels.indices, id: \.self) { index in
                Text(labels[index])
                    .font(WordwellType.body)
                    .foregroundStyle(WordwellColor.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(WordwellColor.paper, in: RoundedRectangle(cornerRadius: 8))
                if index < labels.count - 1 {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(WordwellColor.secondaryText)
                }
            }
        }
        .padding(.vertical, 8)
    }
}

private func levelBadge(for cefr: GrammarCEFR) -> some View {
    let level = cefr.band
    let band: WordwellCEFRBand = switch level {
    case .foundation: .beginner
    case .intermediate: .intermediate
    case .advanced: .advanced
    }
    return WordwellCEFRBadge(level: cefr.label, band: band)
}

#Preview {
    NavigationStack { GrammarScreen(settings: LocalLearningSettingsRepository()) }
}
