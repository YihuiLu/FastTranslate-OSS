import Foundation
import OSLog

actor LocalCaptionEngine {
    private var whisper = WhisperEngine()
    private var qwen: LocalRecognitionWorkerClient?
    private var qwenModelURL: URL?
    private var fallbackModelURL: URL?
    private var preferGPU = true
    private var language = "auto"
    private var qwenLanguage: String?
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "LocalCaptionEngine")

    private(set) var backend: CaptionBackend?

    func load(model: LocalSpeechModel, at url: URL, preferGPU: Bool, fallback: URL?, source: TargetLanguage?) async throws -> CaptionBackend {
        language = source?.whisperCode ?? "auto"
        self.preferGPU = preferGPU
        fallbackModelURL = fallback
        if model == .qwen3ASR {
            if qwenModelURL == url, qwen != nil, qwenLanguage == source?.qwenSpeechName { return .qwenMLX }
            qwenLanguage = source?.qwenSpeechName
            qwen = nil
            qwenModelURL = nil
            whisper = WhisperEngine()
            do {
                qwen = try QwenCheckpoint.launch(at: url, language: qwenLanguage)
                qwenModelURL = url
                backend = .qwenMLX
                return .qwenMLX
            } catch {
                guard let fallback else { throw error }
                logger.warning("Qwen startup failed. Falling back to Whisper.")
                return try await activateWhisper(at: fallback)
            }
        }
        return try await activateWhisper(at: url)
    }

    func transcribe(samples: [Float], recognitionHints: String) async throws -> LocalTranscript {
        if let qwen {
            do {
                return try qwen.transcribe(samples: samples, recognitionHints: recognitionHints)
            } catch {
                self.qwen = nil
                qwenModelURL = nil
                backend = nil
                guard let fallbackModelURL else { throw error }
                logger.warning("Qwen inference failed. Retrying the segment with Whisper.")
                _ = try await activateWhisper(at: fallbackModelURL)
            }
        }
        let text = try await whisper.transcribe(samples: samples, recognitionHints: recognitionHints)
        backend = await whisper.backend
        return text
    }

    func unload() {
        whisper = WhisperEngine()
        qwen = nil
        qwenModelURL = nil
        fallbackModelURL = nil
        backend = nil
    }

    private func activateWhisper(at url: URL) async throws -> CaptionBackend {
        qwen = nil
        qwenModelURL = nil
        backend = nil
        let selected = try await whisper.loadModel(at: url.path, preferGPU: preferGPU, language: language)
        backend = selected
        return selected
    }
}
