import AVFoundation
import Observation
import WordwellDomain

@MainActor
@Observable
final class PronunciationPlayer: NSObject, AVSpeechSynthesizerDelegate {
    enum State { case idle, playing, paused, finished }

    private(set) var state: State = .idle
    /// Fraction of the current utterance already spoken, 0...1.
    private(set) var progress = 0.0
    /// The range of the current utterance being spoken now; nil when nothing is.
    private(set) var spokenRange: NSRange?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var current: ObjectIdentifier?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?

    override init() {
        super.init()
        synthesizer.delegate = self
        let name: Notification.Name
        if #available(iOS 27.0, *) {
            name = AVAudioSession.didBecomeInactiveNotification
        } else {
            name = AVAudioSession.interruptionNotification
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: name, object: nil, queue: .main
        ) { [weak self] note in
            let interrupted = Self.isInterruption(note)
            MainActor.assumeIsolated { if interrupted { self?.pause() } }
        }
    }

    private nonisolated static func isInterruption(_ note: Notification) -> Bool {
        if #available(iOS 27.0, *) {
            let context = note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
            return context?.interruptionContext != nil
        }
        return note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
    }

    @discardableResult
    func speak(_ text: String, variant: EnglishVariant) -> Bool {
        speak(text, variant: variant, rateMultiplier: 1, voiceIdentifier: nil)
    }

    /// Speaks at `0.45 × rateMultiplier` with the given installed voice, else the variant's best voice; false if none.
    @discardableResult
    func speak(_ text: String, variant: EnglishVariant, rateMultiplier: Double, voiceIdentifier: String?) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let language = variant == .uk ? "en-GB" : "en-US"
        guard let voice = voiceIdentifier.flatMap(AVSpeechSynthesisVoice.init(identifier:))
                ?? Self.bestVoice(language: language) else { return false }
        synthesizer.stopSpeaking(at: .immediate)
        // Recorder leaves the shared session in .record; default ambient also obeys the silent switch.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = Float(0.45 * rateMultiplier)
        current = ObjectIdentifier(utterance)
        progress = 0
        spokenRange = nil
        state = .playing
        synthesizer.speak(utterance)
        return true
    }

    /// Installed English voices (novelty voices excluded), sorted by language, then name.
    static func englishVoices() -> [(id: String, name: String, language: String)] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { ($0.language, $0.name) < ($1.language, $1.name) }
            .map { (id: $0.identifier, name: $0.name, language: $0.language) }
    }

    func pause() {
        guard state == .playing, synthesizer.pauseSpeaking(at: .word) else { return }
        state = .paused
    }

    func resume() {
        guard state == .paused, synthesizer.continueSpeaking() else { return }
        state = .playing
    }

    func stop() {
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
        state = .idle
        progress = 0
        spokenRange = nil
        releaseSession()
    }

    private func releaseSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Installed premium/enhanced voices sound far better than the default compact one.
    private static func bestVoice(language: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == language }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: language)
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       willSpeakRangeOfSpeechString range: NSRange,
                                       utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        let total = max(1, utterance.speechString.utf16.count)
        let fraction = Double(range.location + range.length) / Double(total)
        Task { @MainActor in
            guard current == id else { return }
            progress = min(1, fraction)
            spokenRange = range
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard current == id else { return }
            progress = 1
            spokenRange = nil
            state = .finished
            releaseSession()
        }
    }

    // Keep state truthful when the system pauses/cancels speech (interruptions) without our call.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if current == id, state == .playing { state = .paused } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if current == id, state == .paused { state = .playing } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard current == id else { return }
            current = nil
            state = .idle
            progress = 0
            spokenRange = nil
        }
    }
}
