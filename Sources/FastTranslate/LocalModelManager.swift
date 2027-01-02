import Foundation

enum LocalSpeechModel: String, CaseIterable, Identifiable, Sendable {
    case qwen3ASR
    case base
    case small
    case largeTurbo

    struct WhisperArtifact {
        let filename: String
        let minimumBytes: Int64

        var url: URL { URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(filename)")! }
    }

    static var defaultModel: LocalSpeechModel { QwenCheckpoint.isSupported ? .qwen3ASR : .base }

    static var availableModels: [LocalSpeechModel] {
        QwenCheckpoint.isSupported ? allCases : allCases.filter { $0 != .qwen3ASR }
    }

    var id: String { rawValue }

    var whisper: WhisperArtifact? {
        switch self {
        case .qwen3ASR: return nil
        case .base: return WhisperArtifact(filename: "ggml-base.bin", minimumBytes: 100_000_000)
        case .small: return WhisperArtifact(filename: "ggml-small.bin", minimumBytes: 400_000_000)
        case .largeTurbo: return WhisperArtifact(filename: "ggml-large-v3-turbo.bin", minimumBytes: 1_000_000_000)
        }
    }

    var displayName: String {
        switch self {
        case .qwen3ASR: return "Qwen3-ASR 0.6B · 推荐"
        case .base: return "Whisper Base · 最快"
        case .small: return "Whisper Small · 均衡"
        case .largeTurbo: return "Whisper Large Turbo · 高准确率"
        }
    }

    var sizeLabel: String {
        switch self {
        case .qwen3ASR: return "约 713 MB"
        case .base: return "约 142 MB"
        case .small: return "约 466 MB"
        case .largeTurbo: return "约 1.6 GB"
        }
    }
}

@MainActor
final class LocalModelManager: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case ready
        case failed(String)
    }

    static let shared = LocalModelManager()

    @Published private(set) var selectedModel: LocalSpeechModel
    @Published private(set) var state: State = .notDownloaded
    private var downloadID: UUID?
    private var downloadSession: URLSession?

    var modelURL: URL { fileURL(for: selectedModel) }
    var isReady: Bool { isDownloaded(selectedModel) }

    var whisperFallbackURL: URL? {
        [.base, .small, .largeTurbo].first(where: isDownloaded).map(fileURL(for:))
    }

    var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    init() {
        let saved = LocalSpeechModel(rawValue: Config.captionModelID)
        selectedModel = saved.flatMap { LocalSpeechModel.availableModels.contains($0) ? $0 : nil }
            ?? .defaultModel
        state = isReady ? .ready : .notDownloaded
    }

    func selectModel(_ model: LocalSpeechModel) {
        guard model != selectedModel, LocalSpeechModel.availableModels.contains(model) else { return }
        cancelDownload()
        selectedModel = model
        Config.captionModelID = model.rawValue
        state = isReady ? .ready : .notDownloaded
    }

    func isDownloaded(_ model: LocalSpeechModel) -> Bool {
        let url = fileURL(for: model)
        if let artifact = model.whisper {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Int64(size) >= artifact.minimumBytes
        }
        return QwenCheckpoint.isInstalled(at: url)
    }

    func download() async throws {
        if isReady {
            state = .ready
            return
        }
        guard !isDownloading else { return }
        let id = UUID()
        downloadID = id
        let model = selectedModel
        let destination = fileURL(for: model)
        state = .downloading(0)

        do {
            if let artifact = model.whisper {
                let file = try await downloadFile(from: artifact.url, id: id, progress: 0...1)
                defer { try? FileManager.default.removeItem(at: file) }
                try ensureCurrent(id)
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard Int64(size) >= artifact.minimumBytes else { throw LocalModelError.incompleteDownload }
                try install(file, at: destination)
            } else {
                guard QwenCheckpoint.isSupported else { throw LocalModelError.runtimeUnavailable }
                try await downloadQwen(to: destination, id: id)
            }
            try ensureCurrent(id)
            downloadID = nil
            state = .ready
        } catch {
            guard downloadID == id else { return }
            downloadID = nil
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    private func downloadQwen(to destination: URL, id: UUID) async throws {
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".qwen-\(id.uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: staging) }

        let total = Double(QwenCheckpoint.files.reduce(0) { $0 + $1.size })
        var received: Int64 = 0
        for asset in QwenCheckpoint.files {
            let progress = Double(received) / total...Double(received + asset.size) / total
            let file = try await downloadFile(from: asset.url, id: id, progress: progress)
            defer { try? FileManager.default.removeItem(at: file) }
            try ensureCurrent(id)
            try await Task.detached(priority: .utility) { try asset.verify(file) }.value
            try ensureCurrent(id)
            try FileManager.default.moveItem(at: file, to: staging.appendingPathComponent(asset.name))
            received += asset.size
        }
        try install(staging, at: destination)
    }

    private func downloadFile(from url: URL, id: UUID, progress: ClosedRange<Double>) async throws -> URL {
        let delegate = ModelDownloadDelegate { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.downloadID == id, case .downloading(let previous) = self.state else { return }
                let updated = progress.lowerBound + min(1, fraction) * (progress.upperBound - progress.lowerBound)
                self.state = .downloading(max(previous, updated))
            }
        }
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        downloadSession = session
        defer {
            session.finishTasksAndInvalidate()
            if downloadSession === session { downloadSession = nil }
        }
        return try await withCheckedThrowingContinuation { continuation in
            delegate.completion = continuation
            session.downloadTask(with: url).resume()
        }
    }

    private func ensureCurrent(_ id: UUID) throws {
        guard downloadID == id else { throw CancellationError() }
    }

    private func install(_ staged: URL, at destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: destination)
        }
    }

    func cancelDownload() {
        downloadID = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        state = isReady ? .ready : .notDownloaded
    }

    func diskBytes(_ model: LocalSpeechModel) -> Int64 {
        let url = fileURL(for: model)
        let files = model.whisper != nil ? [url] : QwenCheckpoint.files.map { url.appendingPathComponent($0.name) }
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    func removeModel(_ model: LocalSpeechModel) throws {
        guard !isDownloading else { return }
        try FileManager.default.removeItem(at: fileURL(for: model))
        if model == selectedModel { state = .notDownloaded }
        else { objectWillChange.send() }
    }

    private func fileURL(for model: LocalSpeechModel) -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FastTranslate/Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent(model.whisper?.filename ?? QwenCheckpoint.name)
    }
}

enum LocalModelError: LocalizedError {
    case incompleteDownload
    case invalidResponse
    case runtimeUnavailable

    var errorDescription: String? {
        switch self {
        case .incompleteDownload: return "模型文件不完整，请重试下载"
        case .invalidResponse: return "模型下载失败，请检查网络或稍后重试"
        case .runtimeUnavailable: return "此安装包无法运行 Qwen3-ASR，请选择一个 Whisper 模型"
        }
    }
}

private final class ModelDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    var completion: CheckedContinuation<URL, Error>?
    let onProgress: (Double) -> Void

    init(onProgress: @escaping (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200 else {
            completion?.resume(throwing: LocalModelError.invalidResponse)
            completion = nil
            return
        }
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.moveItem(at: location, to: temporary)
            completion?.resume(returning: temporary)
        } catch {
            completion?.resume(throwing: error)
        }
        completion = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let completion else { return }
        completion.resume(throwing: error)
        self.completion = nil
    }
}
