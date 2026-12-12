import AVFoundation

/// Void can whisper what it says, using a voice that runs on this Mac.
/// Off by default, and quiet whenever Sounds are off or shy mode is hiding Void.
final class Voice {
    var enabled = false
    private let synth = AVSpeechSynthesizer()

    private lazy var voice: AVSpeechSynthesisVoice? = {
        let all = AVSpeechSynthesisVoice.speechVoices()
        // macOS ships a "Whisper" novelty voice; otherwise a regular English voice pitched down.
        return all.first { $0.identifier.lowercased().contains("whisper") }
            ?? all.first { $0.language.hasPrefix("en") && $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    var isWhisper: Bool { voice?.identifier.lowercased().contains("whisper") ?? false }

    /// What's worth saying aloud: words only, without the "· ⌘V" hints.
    static func spoken(_ text: String) -> String? {
        var t = text.components(separatedBy: "·").first ?? text
        t = t.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "…", with: " ")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.rangeOfCharacter(from: .letters) == nil ? nil : t
    }

    func speak(_ text: String) {
        guard enabled, let words = Voice.spoken(text) else { return }
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }
        let u = AVSpeechUtterance(string: words)
        u.voice = voice
        u.rate = 0.42
        u.pitchMultiplier = isWhisper ? 1.0 : 0.7
        u.volume = 0.5
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}
