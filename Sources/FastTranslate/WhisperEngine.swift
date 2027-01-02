import Foundation
import OSLog
import whisper

enum WhisperError: LocalizedError {
    case modelUnavailable
    case initializationFailed
    case transcriptionFailed(Int)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable: return "本地识别模型尚未下载"
        case .initializationFailed: return "无法加载本地 Whisper 模型，请重新下载模型"
        case .transcriptionFailed(let code): return "本地语音识别失败（\(code)）"
        }
    }
}

enum CaptionBackend: String {
    case cpu = "Whisper · CPU"
    case metal = "Whisper · Metal GPU"
    case qwenMLX = "Qwen3-ASR · MLX GPU"
}

struct LocalTranscript: Sendable {
    let text: String
    let language: String?
}

actor WhisperEngine {
    private var recognitionLanguage = "auto"
    private var cpu: WhisperContext?
    private var gpu: LocalRecognitionWorkerClient?
    private var modelPath: String?
    private var preferredGPU = false
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "Whisper")
    private(set) var backend = CaptionBackend.cpu

    func loadModel(at path: String, preferGPU: Bool, language: String) throws -> CaptionBackend {
        if modelPath == path, preferredGPU == preferGPU, language == recognitionLanguage, cpu != nil || gpu != nil { return backend }
        recognitionLanguage = language
        cpu = nil
        gpu = nil
        modelPath = path
        preferredGPU = preferGPU
        if preferGPU {
            #if arch(arm64)
            do {
                gpu = try LocalRecognitionWorkerClient(whisperModelPath: path, language: language)
                backend = .metal
                return backend
            } catch {
                logger.warning("Metal startup failed, falling back to CPU: \(error.localizedDescription)")
            }
            #endif
        }
        try loadCPU(at: path)
        return backend
    }

    func transcribe(samples: [Float], recognitionHints: String = "") throws -> LocalTranscript {
        if let gpu, let modelPath {
            do {
                return try gpu.transcribe(samples: samples, recognitionHints: recognitionHints)
            } catch {
                logger.warning("Metal inference failed, retrying this segment on CPU: \(error.localizedDescription)")
                self.gpu = nil
                try loadCPU(at: modelPath)
            }
        }
        guard let cpu else { throw WhisperError.modelUnavailable }
        return try cpu.transcribe(samples: samples, recognitionHints: recognitionHints, language: recognitionLanguage)
    }

    private func loadCPU(at path: String) throws {
        backend = .cpu
        cpu = try WhisperContext(modelPath: path, useGPU: false)
    }
}

final class WhisperContext {
    private let context: OpaquePointer

    init(modelPath: String, useGPU: Bool) throws {
        guard FileManager.default.fileExists(atPath: modelPath) else { throw WhisperError.modelUnavailable }
        var parameters = whisper_context_default_params()
        parameters.use_gpu = useGPU
        guard let loaded = whisper_init_from_file_with_params(modelPath, parameters) else {
            throw WhisperError.initializationFailed
        }
        context = loaded
    }

    deinit { whisper_free(context) }

    func transcribe(samples: [Float], recognitionHints: String = "", language: String) throws -> LocalTranscript {
        guard samples.count >= 1600 else { return .init(text: "", language: nil) }
        var parameters = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        parameters.n_threads = 6
        parameters.no_context = true
        parameters.no_timestamps = true
        parameters.single_segment = true
        parameters.print_progress = false
        parameters.print_realtime = false
        parameters.print_timestamps = false
        parameters.print_special = false
        parameters.detect_language = false
        parameters.suppress_blank = true
        parameters.suppress_nst = true
        parameters.temperature = 0
        parameters.temperature_inc = 0
        parameters.max_tokens = 0

        let result = language.withCString { language in
            parameters.language = language
            return recognitionHints.withCString { hint in
                parameters.initial_prompt = recognitionHints.isEmpty ? nil : hint
                return samples.withUnsafeBufferPointer { buffer in
                    whisper_full(context, parameters, buffer.baseAddress, Int32(samples.count))
                }
            }
        }
        guard result == 0 else { throw WhisperError.transcriptionFailed(Int(result)) }
        let count = Int(whisper_full_n_segments(context))
        let text = (0..<count).compactMap { index -> String? in
            guard let value = whisper_full_get_segment_text(context, Int32(index)) else { return nil }
            return String(cString: value)
        }.joined(separator: " ")
        let code = whisper_lang_str(whisper_full_lang_id(context)).map { String(cString: $0) }
        return LocalTranscript(text: clean(text), language: code)
    }

    private func clean(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hallucinations = ["[BLANK_AUDIO]", "( silence )", "字幕由Amara.org社区提供", "谢谢观看", "Thank you for watching."]
        return hallucinations.contains(value) ? "" : value
    }

}
