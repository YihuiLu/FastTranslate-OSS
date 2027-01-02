import Foundation
import whisper

private enum WorkerProtocol {
    static let maxSamples = 30 * 16_000
    static let hintLengthBytes = MemoryLayout<UInt16>.size
    static let maxHintBytes = 2_048

    struct Reply: Codable {
        var text: String?
        var error: String?
        var language: String?
    }

    static func write(_ data: Data, to handle: FileHandle) throws {
        var length = UInt32(data.count).littleEndian
        try handle.write(contentsOf: Data(bytes: &length, count: MemoryLayout<UInt32>.size))
        try handle.write(contentsOf: data)
    }

    static func read(from handle: FileHandle, limit: Int, deadline: Date? = nil) throws -> Data {
        let header = try readExactly(MemoryLayout<UInt32>.size, from: handle, deadline: deadline)
        let length = Int(UInt32(littleEndian: header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
        guard length > 0 && length <= limit else { throw Failure.invalidMessage }
        return try readExactly(length, from: handle, deadline: deadline)
    }

    private static func readExactly(_ count: Int, from handle: FileHandle, deadline: Date?) throws -> Data {
        var result = Data()
        result.reserveCapacity(count)
        var buffer = [UInt8](repeating: 0, count: min(count, 32_768))
        while result.count < count {
            if let deadline {
                let remaining = deadline.timeIntervalSinceNow
                guard remaining > 0 else { throw Failure.timeout }
                var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
                let status = poll(&descriptor, 1, Int32(ceil(remaining * 1_000)))
                if status == 0 { throw Failure.timeout }
                if status < 0 {
                    if errno == EINTR { continue }
                    throw Failure.disconnected
                }
            }
            let chunkSize = min(buffer.count, count - result.count)
            let bytes = buffer.withUnsafeMutableBytes {
                Darwin.read(handle.fileDescriptor, $0.baseAddress, chunkSize)
            }
            if bytes < 0, errno == EINTR { continue }
            guard bytes > 0 else { throw Failure.disconnected }
            result.append(contentsOf: buffer.prefix(bytes))
        }
        return result
    }

    enum Failure: LocalizedError {
        case disconnected
        case timeout
        case invalidMessage
        case metalUnavailable
        case worker(String)

        var errorDescription: String? {
            switch self {
            case .disconnected: return "本地识别进程已退出"
            case .timeout: return "本地识别进程响应超时"
            case .invalidMessage: return "本地识别进程返回无效数据"
            case .metalUnavailable: return "无法启用 Metal 识别"
            case .worker(let error): return error
            }
        }
    }
}

final class LocalRecognitionWorkerClient {
    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle

    convenience init(whisperModelPath: String, language: String) throws {
        guard let executable = Bundle.main.executableURL else { throw WorkerProtocol.Failure.disconnected }
        try self.init(executable: executable, arguments: ["--whisper-metal-worker", whisperModelPath, language])
    }

    init(executable: URL, arguments: [String], environment: [String: String]? = nil) throws {
        let requests = Pipe()
        let replies = Pipe()
        input = requests.fileHandleForWriting
        output = replies.fileHandleForReading
        guard fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { throw WorkerProtocol.Failure.disconnected }
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = requests
        process.standardOutput = replies
        process.standardError = FileHandle.nullDevice
        try process.run()
        do {
            guard try readReply(timeout: 35).text == "ready" else { throw WorkerProtocol.Failure.invalidMessage }
        } catch {
            close()
            throw error
        }
    }

    func transcribe(samples: [Float], recognitionHints: String) throws -> LocalTranscript {
        guard samples.count >= 1_600 else { return .init(text: "", language: nil) }
        let hint = Data(recognitionHints.utf8)
        guard hint.count <= WorkerProtocol.maxHintBytes else { throw WorkerProtocol.Failure.invalidMessage }
        var length = UInt16(hint.count).littleEndian
        var request = Data(bytes: &length, count: WorkerProtocol.hintLengthBytes)
        request.append(hint)
        samples.withUnsafeBytes { request.append(contentsOf: $0) }
        try WorkerProtocol.write(request, to: input)
        return try readReply(timeout: 30)
    }

    private func readReply(timeout: TimeInterval) throws -> LocalTranscript {
        let data = try WorkerProtocol.read(from: output, limit: 100_000, deadline: Date().addingTimeInterval(timeout))
        let reply = try JSONDecoder().decode(WorkerProtocol.Reply.self, from: data)
        if let error = reply.error { throw WorkerProtocol.Failure.worker(error) }
        guard let text = reply.text else { throw WorkerProtocol.Failure.invalidMessage }
        return LocalTranscript(text: text, language: reply.language)
    }

    private func close() {
        try? input.close()
        if process.isRunning { process.terminate() }
    }

    deinit { close() }
}

enum MetalWhisperWorker {
    private final class BackendCheck {
        var metalEnabled = false
    }

    static func run(modelPath: String, language: String) -> Int32 {
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        let encoder = JSONEncoder()

        func reply(_ message: WorkerProtocol.Reply) throws {
            try WorkerProtocol.write(encoder.encode(message), to: output)
        }

        do {
            let context = try verifiedContext(modelPath: modelPath)
            try reply(.init(text: "ready"))
            let requestLimit = WorkerProtocol.maxSamples * MemoryLayout<Float>.size
                + WorkerProtocol.hintLengthBytes + WorkerProtocol.maxHintBytes
            while let request = try? WorkerProtocol.read(from: input, limit: requestLimit) {
                let (samples, hint) = try decode(request)
                let text = try context.transcribe(samples: samples, recognitionHints: hint, language: language)
                try reply(.init(text: text.text, language: text.language))
            }
            return 0
        } catch {
            try? reply(.init(error: error.localizedDescription))
            return 1
        }
    }

    private static func decode(_ request: Data) throws -> ([Float], String) {
        guard request.count >= WorkerProtocol.hintLengthBytes else { throw WorkerProtocol.Failure.invalidMessage }
        let hintLength = Int(UInt16(littleEndian: request.withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) }))
        let firstAudioByte = WorkerProtocol.hintLengthBytes + hintLength
        let audioByteCount = request.count - firstAudioByte
        guard hintLength <= WorkerProtocol.maxHintBytes, audioByteCount > 0,
              audioByteCount.isMultiple(of: MemoryLayout<Float>.size),
              audioByteCount / MemoryLayout<Float>.size <= WorkerProtocol.maxSamples else {
            throw WorkerProtocol.Failure.invalidMessage
        }
        let hint = String(decoding: request[WorkerProtocol.hintLengthBytes..<firstAudioByte], as: UTF8.self)
        var samples = [Float](repeating: 0, count: audioByteCount / MemoryLayout<Float>.size)
        _ = samples.withUnsafeMutableBytes { request.copyBytes(to: $0, from: firstAudioByte..<request.count) }
        return (samples, hint)
    }

    private static func verifiedContext(modelPath: String) throws -> WhisperContext {
        let check = BackendCheck()
        // The pinned framework reports the selected backend during context initialization. /
        // 固定版本的框架会在初始化上下文时报告实际选中的后端。
        whisper_log_set({ _, message, context in
            guard let message, let context,
                  String(cString: message).hasPrefix("whisper_backend_init_gpu: using MTL") else { return }
            Unmanaged<BackendCheck>.fromOpaque(context).takeUnretainedValue().metalEnabled = true
        }, Unmanaged.passUnretained(check).toOpaque())
        defer { whisper_log_set(nil, nil) }
        let context = try WhisperContext(modelPath: modelPath, useGPU: true)
        guard check.metalEnabled else { throw WorkerProtocol.Failure.metalUnavailable }
        return context
    }
}
