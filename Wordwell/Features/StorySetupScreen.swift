import SwiftUI
import WordwellDesign
import WordwellDomain

/// Topic, level and length for a new story; generation runs on device through `ReadingStudioModel`.
struct StorySetupScreen: View {
    let useDueWords: Bool
    @State var model: ReadingStudioModel
    let settings: any LearningSettingsRepository
    let onOpenStory: (UUID) -> Void

    private static let custom = "Custom"

    @Environment(\.aiDeviceStatus) private var aiStatus
    @State private var topic: String?
    @State private var customTopic = ""
    @State private var level: WordwellDomain.CEFRLevel = .b1
    @State private var length: StoryLength = .short
    @State private var aiEnabled = true

    private var chosenTopic: String? {
        guard let topic else { return nil }
        guard topic == Self.custom else { return topic }
        let trimmed = customTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var canGenerate: Bool {
        chosenTopic != nil && (!useDueWords || model.dueWordsLoaded)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                ScreenHeader(title: useDueWords ? "Read your words" : "New story",
                             subtitle: "A short story written on this device")
                WordwellPrivacyCue()

                section("Topic")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach([StoryTopic.any] + StoryTopic.catalog + [Self.custom], id: \.self) { name in
                        Button(name) { topic = name }
                            .buttonStyle(WordwellButtonStyle(topic == name ? .primary : .secondary))
                            .accessibilityAddTraits(topic == name ? .isSelected : [])
                    }
                }
                if topic == Self.custom {
                    TextField("Your topic", text: $customTopic, axis: .vertical)
                        .font(WordwellType.body)
                        .padding(WordwellLayout.rowPadding)
                        .overlay {
                            RoundedRectangle(cornerRadius: WordwellLayout.cardRadius)
                                .strokeBorder(WordwellColor.border, lineWidth: 1)
                        }
                        .onChange(of: customTopic) {
                            if customTopic.count > StoryTopic.maxCustomLength {
                                customTopic = String(customTopic.prefix(StoryTopic.maxCustomLength))
                            }
                        }
                    Text("\(customTopic.count)/\(StoryTopic.maxCustomLength)")
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                }

                section("Level")
                Picker("Level", selection: $level) {
                    ForEach(WordwellDomain.CEFRLevel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                section("Length")
                Picker("Length", selection: $length) {
                    ForEach(StoryLength.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                .pickerStyle(.segmented)
                let range = length.wordRange(for: level)
                WordwellBodyText("\(range.lowerBound)–\(range.upperBound) words", secondary: true)

                if useDueWords {
                    section("Your words")
                    if model.dueWords.isEmpty {
                        WordwellBodyText("No words are due right now.", secondary: true)
                    } else {
                        WordwellBodyText(model.dueWords.map(\.lemma).joined(separator: ", "))
                    }
                }

                generateSection
            }
            .padding(WordwellLayout.screenPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationTitle(useDueWords ? "Read your words" : "New story")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let profile = try? await settings.profile() {
                level = profile.cefrLevel
                aiEnabled = profile.aiEnabled
            }
            if useDueWords { await model.loadDueWords() }
        }
        .onChange(of: model.phase) {
            if case .success(let id) = model.phase { onOpenStory(id) }
        }
        .onDisappear { if model.phase == .generating { model.cancel() } }
    }

    @ViewBuilder
    private var generateSection: some View {
        if model.phase == .unavailable || !aiEnabled || aiStatus != .ready {
            // AIGate hides everything on unsupported devices; here the learner needs to know why nothing happens.
            WordwellBodyText(aiStatus.message, secondary: true)
        } else if model.phase == .generating {
            HStack(spacing: 12) {
                ProgressView()
                WordwellBodyText("Writing your story…", secondary: true)
                Spacer()
                Button("Cancel") { model.cancel() }
                    .buttonStyle(WordwellButtonStyle(.secondary))
            }
        } else {
            if model.phase == .error {
                WordwellBodyText("Something went wrong. Try again.")
            }
            Button(model.phase == .error ? "Retry" : "Generate story", action: generate)
                .buttonStyle(WordwellButtonStyle(.primary))
                .disabled(!canGenerate)
                .opacity(canGenerate ? 1 : 0.5)
        }
    }

    private func generate() {
        guard let chosenTopic else { return }
        model.generate(topic: chosenTopic, level: level, length: length,
                       targets: useDueWords ? model.dueWords : [])
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(WordwellType.sectionLabel)
            .foregroundStyle(WordwellColor.secondaryText)
            .accessibilityAddTraits(.isHeader)
    }
}
