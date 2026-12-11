import AVFoundation

/// The spoken voice of the trainer.
@MainActor
final class Coach {
    private let synthesizer = AVSpeechSynthesizer()

    init() {
        let session = AVAudioSession.sharedInstance()
        // Duck music while speaking instead of stopping it.
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
    }

    /// Speaks now, cutting off anything still being said. Used for shot callouts.
    func callout(_ text: String) {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speak(text, rate: 0.58)
    }

    /// Queues an announcement after anything already being said.
    func say(_ text: String) {
        speak(text, rate: 0.5)
    }

    func silence() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speak(_ text: String, rate: Float) {
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        synthesizer.speak(utterance)
    }
}
