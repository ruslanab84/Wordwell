import SwiftUI
import WordwellDesign
import WordwellDomain

/// Reading Studio home: start a story from due words or any topic, and browse saved stories.
struct ReadingStudioScreen: View {
    @State var model: ReadingStudioModel
    let stories: any StoryRepository
    /// A List adds its own disclosure chevron to NavigationLinks, so rows open routes through this instead.
    let onOpen: (AppRoute) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var library: [Story] = []
    @State private var query = ""
    @State private var level: WordwellDomain.CEFRLevel?
    @State private var status: StoryStatus?
    @State private var pendingDelete: Story?

    private var filtered: [Story] {
        library
            .filter { story in
                (query.isEmpty || story.title.localizedCaseInsensitiveContains(query)
                    || story.topic.localizedCaseInsensitiveContains(query))
                    && (level == nil || story.level == level)
                    && (status == nil || story.status == status)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        List {
            Group {
                ScreenHeader(title: "Reading Studio", subtitle: "Stories from your words")

                let due = model.dueWords.count
                Button { onOpen(.storySetup(useDueWords: due > 0)) } label: {
                    WordwellListRow(title: due > 0 ? "Read your words (\(due))" : "No words due — pick any topic",
                                    detail: "A short story built around words you are learning") {
                        Image(systemName: "book.pages")
                    }
                }
                Button { onOpen(.storySetup(useDueWords: false)) } label: {
                    WordwellListRow(title: "New story", detail: "Choose a topic, level, and length") {
                        Image(systemName: "square.and.pencil")
                    }
                }

                if let current = library.filter({ $0.status == .inProgress }).max(by: { $0.updatedAt < $1.updatedAt }) {
                    Button { onOpen(.story(id: current.id)) } label: {
                        WordwellListRow(title: "Continue reading", detail: current.title) {
                            Image(systemName: "book")
                        }
                    }
                }

                Text("My Library")
                    .font(WordwellType.cardHeadline)
                    .foregroundStyle(WordwellColor.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)

                statsLine

                // Side by side the two menus wrap their labels, which the row does not account for.
                let filters = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                filters {
                    Picker("Level", selection: $level) {
                        Text("All levels").tag(WordwellDomain.CEFRLevel?.none)
                        ForEach(WordwellDomain.CEFRLevel.allCases, id: \.self) {
                            Text($0.rawValue).tag(WordwellDomain.CEFRLevel?.some($0))
                        }
                    }
                    Picker("Status", selection: $status) {
                        Text("All statuses").tag(StoryStatus?.none)
                        ForEach([StoryStatus.new, .inProgress, .completed], id: \.self) {
                            Text($0.label).tag(StoryStatus?.some($0))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .pickerStyle(.menu)
                .labelsHidden()
                .font(WordwellType.meta)

                if library.isEmpty {
                    WordwellBodyText("Stories you create are saved here to read again, even offline.", secondary: true)
                } else if filtered.isEmpty {
                    WordwellBodyText("No stories match.", secondary: true)
                }

                ForEach(filtered) { story in
                    row(story)
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = story }
                        }
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = story }
                        }
                }
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: WordwellLayout.screenPadding,
                                      bottom: 0, trailing: WordwellLayout.screenPadding))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(WordwellColor.paper.ignoresSafeArea())
        .tint(WordwellColor.ink)
        .navigationTitle("Reading Studio")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search stories")
        .onAppear {
            Task {
                await model.loadDueWords()
                library = (try? await stories.all()) ?? []
            }
        }
        .confirmationDialog("Delete this story? Saved words stay in your vocabulary.",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { story in
            Button("Delete", role: .destructive) { Task { await delete(story) } }
        }
    }

    /// Comprehension result of the first attempt; nil when there was none or it had no understanding questions.
    private func result(_ story: Story) -> (shown: String, spoken: String)? {
        guard let first = story.attempts?.first, first.comprehensionTotal > 0 else { return nil }
        return ("\(first.comprehensionCorrect)/\(first.comprehensionTotal)",
                "\(first.comprehensionCorrect) of \(first.comprehensionTotal) correct")
    }

    @ViewBuilder
    private var statsLine: some View {
        let stats = StoryStats(stories: library)
        if stats.storiesCompleted > 0 {
            let parts = [stats.storiesCompleted == 1 ? "1 story" : "\(stats.storiesCompleted) stories",
                         stats.wordsRead == 1 ? "1 word read" : "\(stats.wordsRead) words read"]
                + (stats.comprehensionPercent.map { ["\($0)% understood"] } ?? [])
            Text(parts.joined(separator: " · "))
                .font(WordwellType.meta)
                .foregroundStyle(WordwellColor.secondaryText)
                .accessibilityLabel(parts.joined(separator: ", "))
        }
    }

    private func row(_ story: Story) -> some View {
        let result = result(story)
        return HStack(spacing: 12) {
            // A tap gesture rather than a Button: a Button here swallows the row's swipe-to-delete.
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(story.title)
                        .font(WordwellType.body)
                        .foregroundStyle(WordwellColor.ink)
                    Text("\(story.level.rawValue) · \(story.topic) · \(story.status.label)" + (result.map { " · \($0.shown)" } ?? ""))
                        .font(WordwellType.meta)
                        .foregroundStyle(WordwellColor.secondaryText)
                        .accessibilityLabel("\(story.level.rawValue), \(story.topic), \(story.status.label)" + (result.map { ", \($0.spoken)" } ?? ""))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WordwellColor.mutedIcon)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
            .onTapGesture { onOpen(.story(id: story.id)) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen(.story(id: story.id)) }
            Button {
                Task { await toggleFavorite(story) }
            } label: {
                Image(systemName: story.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(WordwellColor.ink)
                    .frame(width: WordwellLayout.minimumTouchTarget, height: WordwellLayout.minimumTouchTarget)
                    .contentShape(.rect)
            }
            .accessibilityLabel(story.isFavorite ? "Remove from favorites" : "Add to favorites")
        }
        .padding(.vertical, 4)
        .frame(minHeight: WordwellLayout.minimumTouchTarget)
        .overlay(alignment: .bottom) { WordwellColor.border.frame(height: 1) }
    }

    private func toggleFavorite(_ story: Story) async {
        let now = Date.now
        let favorite = !story.isFavorite
        guard let updated = try? await stories.update(id: story.id, { (stored: inout Story) -> Story in
            stored.isFavorite = favorite
            stored.updatedAt = now
            return stored
        }) else { return }
        if let index = library.firstIndex(where: { $0.id == story.id }) { library[index] = updated }
    }

    private func delete(_ story: Story) async {
        guard (try? await stories.delete(id: story.id)) != nil else { return }
        library.removeAll { $0.id == story.id }
    }
}

extension StoryStatus {
    var label: String {
        switch self {
        case .new: "New"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        }
    }
}
