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
    /// Called with `true` when the story finished, to start again from the beginning.
    let play: (_ fromStart: Bool) -> Void

    private static let rates = [0.75, 1.0, 1.25]
    /// Loaded once on appear; the bar is rebuilt on every spoken word.
    @State private var voices: [(id: String, name: String, language: String)] = []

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
                    Picker("Voice", selection: knownVoiceID) {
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
        .onAppear { if voices.isEmpty { voices = PronunciationPlayer.englishVoices() } }
    }

    /// A stored voice that is no longer installed shows as "Default" (speak falls back to the best voice too).
    private var knownVoiceID: Binding<String> {
        Binding(get: { voices.contains { $0.id == voiceID } ? voiceID : "" },
                set: { voiceID = $0 })
    }

    private func toggle() {
        switch state {
        case .playing: player.pause()
        case .paused: player.resume()
        case .idle, .finished: play(state == .finished)
        }
    }

    private static func label(_ rate: Double) -> String { rate == 1 ? "1.0×" : "\(rate)×" }
}
