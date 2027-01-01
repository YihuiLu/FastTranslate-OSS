import AVFoundation
import NaturalLanguage

final class Speech {
    static let shared = Speech()
    static let voices = AVSpeechSynthesisVoice.speechVoices().sorted {
        ($0.language, $0.name) < ($1.language, $1.name)
    }

    private let synthesizer = AVSpeechSynthesizer()
    var isSpeaking: Bool { synthesizer.isSpeaking }

    func toggle(_ text: String) {
        guard !synthesizer.isSpeaking else { stop(); return }
        let message = AVSpeechUtterance(string: text)
        let preferred = UserDefaults.standard.string(forKey: "speechVoice") ?? ""
        if !preferred.isEmpty, let selected = AVSpeechSynthesisVoice(identifier: preferred) {
            message.voice = selected
        } else if let language = NLLanguageRecognizer.dominantLanguage(for: text) {
            message.voice = AVSpeechSynthesisVoice(language: language.rawValue)
        }
        synthesizer.speak(message)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
