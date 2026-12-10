import AVFoundation

/// Voz en español que sale por el audio activo (intercomunicador Bluetooth del casco),
/// también con la pantalla bloqueada (requiere UIBackgroundModes: audio).
/// Baja el volumen de la música (ducking) mientras habla y lo restaura después.
@MainActor
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Voice()
    private let synth = AVSpeechSynthesizer()
    var rate: Float = 0.52
    var enabled = true

    override init() {
        super.init()
        synth.delegate = self
        configureSession()
    }

    func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
    }

    func say(_ text: String, interrupt: Bool = false) {
        guard enabled, !text.isEmpty else { return }
        if interrupt && synth.isSpeaking { synth.stopSpeaking(at: .word) }
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "es-ES")
        u.rate = rate
        u.postUtteranceDelay = 0.15
        synth.speak(u)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !self.synth.isSpeaking {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }
}
