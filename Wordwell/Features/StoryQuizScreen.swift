import SwiftUI
import WordwellDesign
import WordwellDomain

/// Quiz after a story: understanding questions, then the story's words, then the results with review dates.
struct StoryQuizScreen: View {
    @State private var model: StoryQuizModel
    @Environment(\.dismiss) private var dismiss

    init(model: StoryQuizModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView("Preparing story quiz")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                ContentUnavailableView {
                    Label("Quiz unavailable", systemImage: "book.closed")
                } description: {
                    Text("The story could not be loaded.")
                } actions: {
                    Button("Try again") { Task { await model.load() } }
                }
            case .empty:
                ContentUnavailableView("No questions for this story", systemImage: "book.closed")
            case .question:
                question(model.questions[model.index])
                    // Each question starts at the top.
                    .id(model.index)
            case .results:
                if let attempt = model.attempt { results(attempt) }
            }
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle("Story quiz")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .alert("Could not save your answer", isPresented: $model.saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again. This answer was not counted.")
        }
    }

    private func question(_ item: StoryQuizModel.Question) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                switch item {
                case .comprehension(let question):
                    header(part: "Understanding", text: question.question)
                case .word(let question):
                    header(part: "Your words", text: question.prompt)
                    WordwellBodyText("One meaning: \(question.hint)", secondary: true)
                        .accessibilityLabel(spoken("One meaning: \(question.hint)"))
                    if model.alreadyCounted.contains(question.wordID) {
                        WordwellBodyText("Practice only — already counted", secondary: true)
                    }
                }

                ForEach(item.options.indices, id: \.self) { option in
                    optionButton(option, of: item)
                }

                if let selected = model.selected {
                    Text(feedback(selected, of: item))
                        .font(WordwellType.body)
                        .foregroundStyle(WordwellColor.ink)
                        .accessibilityAddTraits(.updatesFrequently)
                    switch item {
                    case .comprehension(let question): section("AI explanation", question.explanation)
                    case .word(let question): section("From the story", question.sentence)
                    }
                    Button(model.index + 1 == model.questions.count ? "See results" : "Next question") {
                        Task { await model.next() }
                    }
                    .buttonStyle(WordwellButtonStyle(.primary))
                }
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Announced rather than focused, so VoiceOver users hear the result without losing their place.
        .onChange(of: model.selected) { _, selected in
            if let selected { AccessibilityNotification.Announcement(feedback(selected, of: item)).post() }
        }
    }

    private func feedback(_ selected: Int, of item: StoryQuizModel.Question) -> String {
        if selected == item.correctIndex { return "Correct" }
        let answer = item.options[item.correctIndex]
        return "The correct answer is \(answer)" + (".!?".contains(answer.last ?? " ") ? "" : ".")
    }

    @ViewBuilder
    private func header(part: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(part)
            Text("Question \(model.index + 1) of \(model.questions.count)")
        }
        .font(WordwellType.sectionLabel)
        .foregroundStyle(WordwellColor.secondaryText)
        Text(text)
            .font(WordwellType.cardHeadline)
            .foregroundStyle(WordwellColor.ink)
            .accessibilityLabel(spoken(text))
            .accessibilityAddTraits(.isHeader)
    }

    private func optionButton(_ option: Int, of item: StoryQuizModel.Question) -> some View {
        let isCorrect = model.selected != nil && option == item.correctIndex
        let isWrongChoice = model.selected == option && !isCorrect
        return Button {
            Task { await model.answer(option) }
        } label: {
            HStack(alignment: .top) {
                Text(item.options[option])
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isCorrect {
                    Image(systemName: "checkmark.circle.fill")
                } else if isWrongChoice {
                    Image(systemName: "xmark.circle.fill")
                }
            }
            .font(WordwellType.body)
            .foregroundStyle(WordwellColor.ink)
            .padding(WordwellLayout.cardPadding)
            .frame(maxWidth: .infinity, minHeight: WordwellLayout.minimumTouchTarget)
            .background(WordwellColor.surface, in: RoundedRectangle(cornerRadius: WordwellLayout.cardRadius))
            .overlay {
                RoundedRectangle(cornerRadius: WordwellLayout.cardRadius)
                    .strokeBorder(WordwellColor.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.selected != nil || model.isSaving)
        .accessibilityLabel(item.options[option]
                            + (isCorrect ? ", correct" : isWrongChoice ? ", your answer, incorrect" : ""))
    }

    private func results(_ attempt: StoryQuizAttempt) -> some View {
        let moved = attempt.words.filter { $0.isCounted && $0.isCorrect }
        let missed = attempt.words.filter { $0.isCounted && !$0.isCorrect }
        let practiced = attempt.words.filter { !$0.isCounted }
        return ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                Text("Story quiz complete")
                    .font(WordwellType.screenTitle)
                    .foregroundStyle(WordwellColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if attempt.comprehensionTotal > 0 {
                    let share = Double(attempt.comprehensionCorrect) / Double(attempt.comprehensionTotal)
                    WordwellBodyText("Understanding: \(attempt.comprehensionCorrect) of \(attempt.comprehensionTotal) (\(Int((share * 100).rounded()))%)")
                }
                if !moved.isEmpty { wordList("Moved forward", moved) }
                if !missed.isEmpty { wordList("Back for review", missed) }
                if !practiced.isEmpty {
                    WordwellBodyText("Practiced: " + practiced.map(\.lemma).joined(separator: ", "))
                }
                if !model.attemptSaved {
                    WordwellBodyText("These results could not be saved to the story.")
                }
                WordwellBodyText("This is practice, not a CEFR certificate.", secondary: true)
                Button("Done") { dismiss() }
                    .buttonStyle(WordwellButtonStyle(.primary))
                Button("Try again") { Task { await model.restart() } }
                    .buttonStyle(WordwellButtonStyle(.secondary))
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func wordList(_ title: String, _ words: [StoryWordResult]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(WordwellType.cardHeadline)
                .foregroundStyle(WordwellColor.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(words, id: \.wordID) { word in
                VStack(alignment: .leading, spacing: 3) {
                    WordwellBodyText(word.lemma)
                    Text(model.nextReviews[word.wordID].map(dueText) ?? "Review date unavailable")
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func dueText(_ date: Date) -> String {
        date <= .now || Calendar.current.isDateInToday(date)
            ? "Due again today"
            : "Next review: \(date.formatted(date: .abbreviated, time: .omitted))"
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

    /// VoiceOver would skip the underscores or read them one by one.
    private func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: StoryQuiz.gap, with: "blank")
    }
}
