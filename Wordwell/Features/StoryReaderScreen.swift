import SwiftUI
import WordwellDesign
import WordwellDomain

/// Reads a saved story; target words are underlined where the generator placed them.
struct StoryReaderScreen: View {
    let id: UUID
    let stories: any StoryRepository

    @State private var story: Story?
    @State private var loaded = false

    var body: some View {
        Group {
            if let story {
                ScrollView {
                    VStack(alignment: .leading, spacing: WordwellLayout.sectionGap) {
                        Text(story.title)
                            .font(WordwellType.screenTitle)
                            .foregroundStyle(WordwellColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("\(story.level.rawValue) · \(story.topic) · \(story.wordCount) words")
                            .font(WordwellType.meta)
                            .foregroundStyle(WordwellColor.secondaryText)
                        ForEach(story.paragraphs.indices, id: \.self) { index in
                            Text(Self.paragraph(index, of: story))
                                // ponytail: Libre Baskerville is not bundled; Work Sans per design.md until it is.
                                .font(WordwellType.workSans(18, relativeTo: .body))
                                .lineSpacing(6)
                                .foregroundStyle(WordwellColor.ink)
                        }
                        if !story.missingTargetLemmas.isEmpty {
                            WordwellBodyText("These words didn't make it into the story and stay due: "
                                             + story.missingTargetLemmas.joined(separator: ", "), secondary: true)
                        }
                    }
                    .padding(WordwellLayout.screenPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if loaded {
                ContentUnavailableView("Story unavailable", systemImage: "book.closed")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WordwellColor.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard var found = try? await stories.story(id: id) else { loaded = true; return }
        if found.status == .new {
            found.status = .inProgress
            found.updatedAt = .now
            try? await stories.save(found)
        }
        story = found
        loaded = true
    }

    /// Underlines each target's `surfaceForm` inside its sentence; a word that can't be found renders plain.
    static func paragraph(_ index: Int, of story: Story) -> AttributedString {
        let paragraph = story.paragraphs[index]
        var text = AttributedString(paragraph)
        for word in story.words where word.isTarget && word.paragraphIndex == index {
            guard let sentence = paragraph.range(of: word.sentence),
                  let form = paragraph.range(
                      of: "\\b" + NSRegularExpression.escapedPattern(for: word.surfaceForm) + "\\b",
                      options: .regularExpression, range: sentence) ?? paragraph.range(of: word.surfaceForm, range: sentence),
                  let range = Range(form, in: text) else { continue }
            text[range].underlineStyle = .single
        }
        return text
    }
}
