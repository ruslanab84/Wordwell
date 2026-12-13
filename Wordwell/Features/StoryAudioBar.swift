import SwiftUI
import WordwellDesign

/// Bottom bar of the story reader: play/pause/resume, progress, speed and voice.
struct StoryAudioBar: View {
    let player: PronunciationPlayer
    /// True while the player's utterance is this story (the word card shares the player).
    let isActive: Bool
    let voiceMissing: Bool
    @Binding var rate: Double
    @Binding var voiceID: String
    let play: () -> Void

    private static let rates = [0.75, 1.0, 1.25]
    @State private var voices = PronunciationPlayer.englishVoices()

    private var state: PronunciationPlayer.State { isActive ? player.state : .idle }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Button(action: toggle) {
                    Image(systemName: state == .playing ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: WordwellLayout.minimumTouchTarget, height: WordwellLayout.minimumTouchTarget)
                }
                .accessibilityLabel(state == .playing ? "Pause" : state == .paused ? "Resume" : "Play story")

                ProgressView(value: isActive ? player.progress : 0)
                    .tint(WordwellColor.ink)
                    .accessibilityLabel("Story audio progress")

                Menu {
                    Picker("Speed", selection: $rate) {
                        ForEach(Self.rates, id: \.self) { Text(Self.label($0)).tag($0) }
                    }
                } label: {
                    Text(Self.label(rate))
                        .font(WordwellType.button)
                        .frame(minWidth: WordwellLayout.minimumTouchTarget, minHeight: WordwellLayout.minimumTouchTarget)
                }
                .accessibilityLabel("Speed \(Self.label(rate))")

                Menu {
                    Picker("Voice", selection: $voiceID) {
                        Text("Default").tag("")
                        ForEach(voices, id: \.id) { Text("\($0.name) (\($0.language))").tag($0.id) }
                    }
                } label: {
                    Image(systemName: "person.wave.2")
                        .frame(width: WordwellLayout.minimumTouchTarget, height: WordwellLayout.minimumTouchTarget)
                }
                .accessibilityLabel("Voice")
            }
            .foregroundStyle(WordwellColor.ink)
            if voiceMissing {
                WordwellBodyText("No English voice installed. Add one in Settings › Accessibility › Spoken Content.",
                                 secondary: true)
            }
        }
        .padding(.horizontal, WordwellLayout.screenPadding)
        .padding(.vertical, 6)
        .background(WordwellColor.paper)
        .overlay(alignment: .top) { WordwellColor.border.frame(height: 1) }
    }

    private func toggle() {
        switch state {
        case .playing: player.pause()
        case .paused: player.resume()
        case .idle, .finished: play()
        }
    }

    private static func label(_ rate: Double) -> String { rate == 1 ? "1.0×" : "\(rate)×" }
}
