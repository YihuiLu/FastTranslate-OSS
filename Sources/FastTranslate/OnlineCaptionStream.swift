import Foundation

enum CaptionRecognitionSource: String, CaseIterable, Identifiable {
    case local, online

    var id: String { rawValue }
    var title: String { self == .local ? "本地识别" : "线上识别" }
}

enum OnlineRecognitionProvider: String {
    case bailian, custom
}

struct OnlineCaptionConfiguration {
    static let realtimeModel = "qwen3-asr-flash-realtime"
    let provider: OnlineRecognitionProvider

    static func realtimeEndpoint(workspace: String) throws -> URL {
        let host = try QwenTranslation.host(workspace: workspace)
        return URL(string: "wss://\(host)/api-ws/v1/realtime?model=\(realtimeModel)")!
    }

    init(workspace: String, bailianKey: String) throws {
        provider = .bailian
        endpoint = try Self.realtimeEndpoint(workspace: workspace)
        model = Self.realtimeModel
        apiKey = bailianKey
    }

    let endpoint: URL
    let model: String
    let apiKey: String

    init(endpoint: String, model: String, apiKey: String) throws {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw OnlineCaptionError.configuration("请填写线上实时识别模型名称")
        }
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "wss", url.host != nil, url.user == nil, url.password == nil else {
            throw OnlineCaptionError.configuration("请填写有效的 WSS 识别服务地址")
        }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw OnlineCaptionError.configuration("请填写线上语音识别 API Key")
        }
        provider = .custom
        self.endpoint = url
        self.model = trimmedModel
        self.apiKey = trimmedKey
    }
}

enum OnlineCaptionError: LocalizedError, Equatable {
    case configuration(String)
    case rejected
    case authorization
    case billing
    case quota
    case throttled
    case unavailable
    case insecure
    case connectionFailed
    case invalidResponse
    case disconnected
    case timeout

    var isRetryable: Bool {
        switch self {
        case .throttled, .unavailable, .connectionFailed, .disconnected, .timeout: return true
        default: return false
        }
    }

    // Map server input to fixed errors. Do not display or log payloads, URLs or API keys.
    // 将服务端输入映射为固定错误，避免在界面或日志中泄露载荷、地址和密钥。
    static func server(status: Int? = nil, code: String? = nil, message: String? = nil) -> Self {
        let key = (code ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        let detail = (message ?? "").lowercased()
        if status == 402 || key.contains("arrearage") || key.contains("overdue") ||
            key.contains("insufficientbalance") || key == "isvoutofservice" || detail.contains("欠费") ||
            detail.contains("arrearage") || detail.contains("insufficient balance") ||
            detail.contains("account is in good standing") { return .billing }
        if status == 401 || status == 403 || key.contains("apikey") || key.contains("unauthor") ||
            key.contains("accessdenied") || key.contains("authentication") { return .authorization }
        if key.contains("ratequota") { return .throttled }
        if key.contains("quota") || key.contains("freeallocation") { return .quota }
        if status == 429 || key.contains("throttl") || key.contains("ratelimit") { return .throttled }
        if status == 408 || key.contains("timeout") { return .timeout }
        if let status, (500...599).contains(status) { return .unavailable }
        switch key {
        case "internalerror", "internalservererror", "servererror", "serviceunavailable", "servicebusy": return .unavailable
        default: return .rejected
        }
    }

    static func transport(_ error: Error, status: Int?, closeCode: URLSessionWebSocketTask.CloseCode, connecting: Bool) -> Self {
        if let error = error as? Self { return error }
        if let status, status >= 300 { return server(status: status) }
        switch closeCode {
        case .policyViolation: return .rejected
        case .protocolError, .unsupportedData, .invalidFramePayloadData, .messageTooBig, .mandatoryExtensionMissing:
            return .invalidResponse
        default: break
        }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return .timeout
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
                 .clientCertificateRequired, .appTransportSecurityRequiresSecureConnection: return .insecure
            case .userAuthenticationRequired, .userCancelledAuthentication: return .authorization
            case .badURL, .unsupportedURL, .httpTooManyRedirects, .redirectToNonExistentLocation: return .rejected
            default: break
            }
        }
        return connecting ? .connectionFailed : .disconnected
    }

    var errorDescription: String? {
        switch self {
        case .configuration(let message): return message
        case .rejected: return "线上识别任务被拒绝，请检查服务地址、模型与权限"
        case .authorization: return "线上识别鉴权失败，请检查密钥、业务空间及模型权限"
        case .billing: return "线上识别账户余额不足，请充值后重试"
        case .quota: return "线上识别额度不足，请检查服务配额"
        case .throttled: return "线上识别请求过于频繁，请稍后重试"
        case .unavailable: return "线上识别服务暂不可用，请稍后重试"
        case .insecure: return "无法安全连接线上识别服务，请检查服务器证书或网络"
        case .connectionFailed: return "无法连接线上识别，请检查服务地址和网络"
        case .invalidResponse: return "线上识别返回了无法识别的响应"
        case .disconnected: return "线上识别连接已断开"
        case .timeout: return "线上识别响应超时"
        }
    }
}

@MainActor
final class OnlineCaptionStream {
    struct Row {
        let id = UUID()
        let createdAt = Date()
        var reserved = false

        // Late finals may replace only their own pending row, never resurrect a cleared transcript.
        // 迟到定稿只能更新自己的未定稿行，不能重建已清空的记录。
        func write(_ entry: CaptionEntry, to entries: inout [CaptionEntry]) -> Bool {
            guard reserved else {
                entries.append(entry)
                return true
            }
            guard let index = entries.lastIndex(where: { $0.id == id }),
                  entries[index].unconfirmed == true, entries[index] != entry else { return false }
            entries[index] = entry
            return true
        }
    }

    struct TranscriptUpdate {
        let row: Row
        let text: String
        let language: String?
        let unconfirmed: Bool
    }

    struct Sentence {
        let id: Int
        let text: String
        let isFinal: Bool
        let language: String?
        let stablePrefix: String
        let failed: Bool
        let unfinishedDraft: String?
        var row: Row
        fileprivate var earlierDrafts: [TranscriptUpdate] = []

        var draft: TranscriptUpdate {
            TranscriptUpdate(row: row, text: text, language: language, unconfirmed: true)
        }

        var transcriptUpdates: [TranscriptUpdate] {
            guard isFinal else { return earlierDrafts }
            let original = text.isEmpty ? unfinishedDraft ?? "" : text
            guard !original.isEmpty else { return earlierDrafts }
            let update = TranscriptUpdate(row: row, text: original, language: language, unconfirmed: failed || text.isEmpty)
            return earlierDrafts + [update]
        }

        init(id: Int, text: String, isFinal: Bool, language: String? = nil, stablePrefix: String = "", failed: Bool = false,
             unfinishedDraft: String? = nil, row: Row = .init()) {
            self.id = id
            self.text = text
            self.isFinal = isFinal
            self.language = language
            self.stablePrefix = stablePrefix
            self.failed = failed
            self.unfinishedDraft = unfinishedDraft
            self.row = row
        }
    }

    private struct Event: Decodable {
        struct Header: Decodable {
            let event: String
            let task_id: String
            let error_code: String?
            let error_message: String?
        }

        struct Payload: Decodable {
            struct Output: Decodable {
                struct Sentence: Decodable {
                    let sentence_id: Int?
                    let text: String?
                    let sentence_end: Bool?
                    let heartbeat: Bool?
                    let language: String?
                }
                let sentence: Sentence?
            }
            let output: Output?
        }

        let header: Header
        let payload: Payload?
    }

    private let socket: URLSessionWebSocketTask
    private let model: String
    private let language: String?
    private let provider: OnlineRecognitionProvider
    private var realtime = RealtimeTranscription()
    private let taskID = UUID().uuidString
    private var receiver: Task<Void, Error>?
    private var heartbeat: Task<Void, Never>?
    private var awaitingPong = false
    private var closed = false
    private var finishing = false
    private var timedOut = false

    var unfinishedSentences: [Sentence] {
        realtime.unfinishedSentences
    }

    init(configuration: OnlineCaptionConfiguration, session: URLSession = .shared, language: String? = nil) {
        self.language = language
        var request = URLRequest(url: configuration.endpoint)
        request.setValue("Bearer " + configuration.apiKey, forHTTPHeaderField: "Authorization")
        socket = session.webSocketTask(with: request)
        provider = configuration.provider
        socket.delegate = QwenTranslation.redirectGuard
        socket.maximumMessageSize = 1_048_576
        model = configuration.model
    }

    func connect() async throws {
        guard !closed else { throw CancellationError() }
        socket.resume()
        let deadline = cancelOnTimeout(seconds: 8)
        defer { deadline.cancel() }
        do {
            if provider == .bailian {
                guard try await receiveRealtime().type == "session.created" else { throw OnlineCaptionError.invalidResponse }
                try await sendJSON([
                    "type": "session.update",
                    "session": [
                        "modalities": ["text"],
                        "input_audio_format": "pcm",
                        "sample_rate": 16_000,
                        "input_audio_transcription": language.map { ["language": $0] } ?? [:],
                        "turn_detection": ["type": "server_vad", "threshold": 0.0, "silence_duration_ms": 550]
                    ] as [String: Any]
                ])
                guard try await receiveRealtime().type == "session.updated" else { throw OnlineCaptionError.invalidResponse }
                return
            }
            try await sendCommand("run-task", payload: [
                "task_group": "audio",
                "task": "asr",
                "function": "recognition",
                "model": model,
                "parameters": ["format": "pcm", "sample_rate": 16_000],
                "input": [:]
            ])
            let event = try await receive()
            guard event.header.event == "task-started" else { throw OnlineCaptionError.invalidResponse }
        } catch {
            let failure = publicError(error, connecting: true)
            close()
            throw failure
        }
    }

    func listen(onSentence: @escaping (Sentence) -> Void, onFailure: @escaping (Error) -> Void) {
        guard !closed, !finishing, receiver == nil else { return }
        startHeartbeat()
        receiver = Task { [weak self] in
            guard let self else { return }
            do {
                while !Task.isCancelled {
                    if self.provider == .bailian {
                        let event = try await self.receiveRealtime()
                        if event.type == "session.finished" {
                            guard self.finishing else { throw OnlineCaptionError.disconnected }
                            return
                        }
                        if let sentence = self.realtime.sentence(for: event) { onSentence(sentence) }
                        continue
                    }
                    let event = try await self.receive()
                    if event.header.event == "task-finished" {
                        if !self.finishing { throw OnlineCaptionError.disconnected }
                        return
                    }
                    guard event.header.event == "result-generated",
                          let sentence = event.payload?.output?.sentence,
                          sentence.heartbeat != true,
                          let id = sentence.sentence_id,
                          let result = self.realtime.customSentence(id: id, text: sentence.text ?? "",
                              isFinal: sentence.sentence_end == true, language: sentence.language) else { continue }
                    onSentence(result)
                }
            } catch {
                let failure = self.publicError(error)
                if !self.closed && !self.finishing {
                    self.close()
                    onFailure(failure)
                }
                throw failure
            }
        }
    }

    func send(samples: [Float]) async throws {
        guard !closed, !finishing else { throw OnlineCaptionError.disconnected }
        guard !samples.isEmpty else { return }
        let pcm = samples.map { sample -> Int16 in
            let clipped = sample.isFinite ? min(1, max(-1, sample)) : 0
            return Int16((clipped * Float(Int16.max)).rounded()).littleEndian
        }
        let deadline = cancelOnTimeout(seconds: 4)
        defer { deadline.cancel() }
        do {
            let data = pcm.withUnsafeBytes { Data($0) }
            if provider == .bailian {
                try await sendJSON(["type": "input_audio_buffer.append", "audio": data.base64EncodedString()])
            } else {
                try await socket.send(.data(data))
            }
        } catch {
            throw publicError(error)
        }
    }

    func finish() async throws {
        guard !closed, !finishing, let receiver else { throw OnlineCaptionError.disconnected }
        finishing = true
        heartbeat?.cancel()
        let deadline = cancelOnTimeout(seconds: 5)
        defer { deadline.cancel() }
        do {
            if provider == .bailian {
                try await sendJSON(["type": "session.finish"])
            } else {
                try await sendCommand("finish-task", payload: ["input": [:]])
            }
            try await receiver.value
            shutdown(.normalClosure)
        } catch {
            let failure = publicError(error)
            close()
            throw failure
        }
    }

    func close() {
        shutdown(.goingAway)
    }

    private func shutdown(_ code: URLSessionWebSocketTask.CloseCode) {
        guard !closed else { return }
        closed = true
        heartbeat?.cancel()
        heartbeat = nil
        socket.cancel(with: code, reason: nil)
        receiver?.cancel()
        receiver = nil
    }

    // One ping at a time. A missed pong cancels the socket so the receiver drives recovery.
    // 同时只保留一次心跳，未收到应答时关闭连接，由接收方统一报告故障。
    private func startHeartbeat() {
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                guard let self, !self.closed, !self.finishing, !Task.isCancelled else { return }
                if self.awaitingPong {
                    self.timedOut = true
                    self.socket.cancel(with: .goingAway, reason: nil)
                    return
                }
                self.awaitingPong = true
                self.socket.sendPing { [weak self] error in
                    Task { @MainActor in
                        guard let self, !self.closed, !self.finishing else { return }
                        self.awaitingPong = false
                        if error != nil { self.socket.cancel(with: .goingAway, reason: nil) }
                    }
                }
            }
        }
    }

    private func cancelOnTimeout(seconds: Int) -> Task<Void, Never> {
        Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard let self, !self.closed, !Task.isCancelled else { return }
            self.timedOut = true
            self.socket.cancel(with: .goingAway, reason: nil)
        }
    }

    private func publicError(_ error: Error, connecting: Bool = false) -> Error {
        if timedOut { return OnlineCaptionError.timeout }
        if closed || Task.isCancelled { return CancellationError() }
        return OnlineCaptionError.transport(error, status: (socket.response as? HTTPURLResponse)?.statusCode,
                                             closeCode: socket.closeCode, connecting: connecting)
    }

    private func sendCommand(_ action: String, payload: [String: Any]) async throws {
        let object: [String: Any] = [
            "header": ["action": action, "task_id": taskID, "streaming": "duplex"],
            "payload": payload
        ]
        try await sendJSON(object)
    }

    private func sendJSON(_ object: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func receiveData() async throws -> Data {
        let message = try await socket.receive()
        guard !closed, !Task.isCancelled else { throw CancellationError() }
        switch message {
        case .string(let string): return Data(string.utf8)
        case .data(let bytes): return bytes
        @unknown default: throw OnlineCaptionError.invalidResponse
        }
    }

    private func receiveRealtime() async throws -> RealtimeTranscription.Event {
        let data = try await receiveData()
        guard let event = try? JSONDecoder().decode(RealtimeTranscription.Event.self, from: data) else {
            throw OnlineCaptionError.invalidResponse
        }
        if let failure = event.sessionError { throw failure }
        return event
    }

    private func receive() async throws -> Event {
        let data = try await receiveData()
        guard let event = try? JSONDecoder().decode(Event.self, from: data),
              event.header.task_id.lowercased() == taskID.lowercased() else {
            throw OnlineCaptionError.invalidResponse
        }
        if event.header.event == "task-failed" {
            throw OnlineCaptionError.server(code: event.header.error_code, message: event.header.error_message)
        }
        return event
    }
}

struct RealtimeTranscription {
    struct Event: Decodable {
        struct Failure: Decodable {
            let code: String?
            let type: String?
            let message: String?
        }
        let type: String
        let item_id: String?
        let language: String?
        let text: String?
        let stash: String?
        let transcript: String?
        let error: Failure?

        var sessionError: OnlineCaptionError? {
            guard type == "error" || type == "conversation.item.input_audio_transcription.failed" else { return nil }
            let issue = OnlineCaptionError.server(code: error?.code ?? error?.type, message: error?.message)
            if type == "error" { return issue }
            switch issue {
            case .authorization, .billing, .quota: return issue
            default: return nil
            }
        }
    }

    private typealias Sentence = OnlineCaptionStream.Sentence
    private var sequence = 0
    private var active: [String: Sentence] = [:]
    // Keep only identifiers for completed or evicted items, scoped to this connection.
    // 每条连接只保留已定稿或已移出的发言标识，防止极晚的重复通知重新建行。
    private var completed = Set<String>()

    var unfinishedSentences: [OnlineCaptionStream.Sentence] {
        active.values.sorted { $0.id < $1.id }
    }

    mutating func customSentence(id: Int, text: String, isFinal: Bool, language: String?) -> OnlineCaptionStream.Sentence? {
        let item = String(id)
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = active[item]
        let prefix = previous.flatMap { value.hasPrefix($0.text) ? $0.text : nil } ?? ""
        return update(item: item, text: value, isFinal: isFinal, language: language, prefix: isFinal ? value : prefix)
    }

    mutating func sentence(for event: Event) -> OnlineCaptionStream.Sentence? {
        guard let item = event.item_id, !item.isEmpty else { return nil }
        let failed = event.type == "conversation.item.input_audio_transcription.failed"
        let final = failed || event.type == "conversation.item.input_audio_transcription.completed"
        guard final || event.type == "conversation.item.input_audio_transcription.text" else { return nil }
        let previous = active[item]
        let text: String
        let prefix: String
        if final {
            text = failed ? previous?.text ?? "" : (event.transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            prefix = failed ? "" : text
        } else {
            let confirmed = (event.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            text = ((event.text ?? "") + (event.stash ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            // The provider may keep most of a sentence in stash. Use only a repeated prefix for an early preview.
            // 服务可能把长句的大部分放在暂存区，仅取连续两次一致的前缀做提前预译。
            var repeated = text.commonPrefix(with: previous?.text ?? "")
            if let last = repeated.last, last.isASCII, last.isLetter || last.isNumber,
               let next = text.dropFirst(repeated.count).first, next.isASCII, next.isLetter || next.isNumber {
                while let end = repeated.last, end.isASCII, end.isLetter || end.isNumber { repeated.removeLast() }
            }
            repeated = repeated.trimmingCharacters(in: .whitespacesAndNewlines)
            prefix = repeated.count > confirmed.count ? repeated : confirmed
        }
        return update(item: item, text: text, isFinal: final, language: event.language, prefix: prefix, failed: failed)
    }

    private mutating func update(item: String, text: String, isFinal: Bool, language: String?,
                                 prefix: String, failed: Bool = false) -> OnlineCaptionStream.Sentence? {
        guard !completed.contains(item), isFinal || !text.isEmpty else { return nil }
        let previous = active[item]
        if previous == nil { sequence += 1 }
        let reported = language?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var result = Sentence(id: previous?.id ?? sequence, text: text, isFinal: isFinal,
                              language: reported.isEmpty || reported.lowercased() == "auto" ? previous?.language : reported, stablePrefix: prefix, failed: failed,
                              unfinishedDraft: isFinal && text.isEmpty ? previous?.text : nil, row: previous?.row ?? .init())
        if isFinal {
            active.removeValue(forKey: item)
            completed.insert(item)
            // Reserve earlier drafts only when overtaken. Never delay a later final or translate its predecessors.
            // 仅在后一句抢先定稿时保存前句占位，后句立即翻译，前句等待自己的定稿。
            let earlier = active.filter { $0.value.id < result.id && !$0.value.row.reserved }
            result.earlierDrafts = earlier.values.sorted { $0.id < $1.id }.map(\.draft)
            for key in earlier.keys { active[key]?.row.reserved = true }
        } else {
            active[item] = result
            if active.count > 64, let oldest = active.min(by: { $0.value.id < $1.value.id }) {
                active.removeValue(forKey: oldest.key)
                completed.insert(oldest.key)
                result.earlierDrafts = [oldest.value.draft]
            }
        }
        return result
    }
}
