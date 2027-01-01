import Foundation

@MainActor
protocol CaptionSocket: AnyObject {
    var unfinishedSentences: [OnlineCaptionStream.Sentence] { get }
    func connect() async throws
    func listen(onSentence: @escaping (OnlineCaptionStream.Sentence) -> Void, onFailure: @escaping (Error) -> Void)
    func send(samples: [Float]) async throws
    func finish() async throws
    func close()
}

extension OnlineCaptionStream: CaptionSocket {}

// Only the audio sender may replace a socket. / 只有音频发送端可以更换连接，避免收发两侧同时重连。
@MainActor
final class CaptionConnection {
    typealias Sentence = OnlineCaptionStream.Sentence
    private let makeSocket: () -> any CaptionSocket
    private let sleep: (Int) async throws -> Void
    private var socket: (any CaptionSocket)?
    private var receiveFailure: Error?
    private var onSentence: ((Sentence) -> Void)?
    private var retryTask: Task<Void, Error>?
    private var attempt = 0
    private var connectedAt: TimeInterval?
    private var stopping = false
    private var generation = 0
    private(set) var isReady = false
    var onRetry: ((Int) -> Void)?
    var onConnected: (() -> Void)?
    var onInterrupted: (([Sentence]) -> Void)?

    init(makeSocket: @escaping () -> any CaptionSocket,
         sleep: @escaping (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.makeSocket = makeSocket
        self.sleep = sleep
    }

    func connect() async throws {
        do { try await open() }
        catch { try await recover(from: error) }
    }

    private func open() async throws {
        guard !stopping else { throw CancellationError() }
        let next = makeSocket()
        socket = next
        try await next.connect()
        guard !stopping, !Task.isCancelled else { throw CancellationError() }
        connectedAt = ProcessInfo.processInfo.systemUptime
        isReady = true
        onConnected?()
        attachReceiver()
    }

    func listen(_ onSentence: @escaping (Sentence) -> Void) {
        self.onSentence = onSentence
        attachReceiver()
    }

    private func attachReceiver() {
        guard let socket, let onSentence else { return }
        let current = generation
        socket.listen { [weak self] sentence in
            guard let self, self.generation == current, self.receiveFailure == nil else { return }
            if sentence.isFinal && !sentence.failed && !sentence.text.isEmpty { self.attempt = 0 }
            onSentence(sentence)
        } onFailure: { [weak self] error in
            guard let self, self.generation == current else { return }
            self.receiveFailure = error
        }
    }

    private func discard() {
        generation += 1
        isReady = false
        receiveFailure = nil
        guard let previous = socket else { return }
        socket = nil
        let pending = previous.unfinishedSentences
        previous.close()
        onInterrupted?(pending)
    }

    private func recover(from error: Error) async throws {
        if let connectedAt, ProcessInfo.processInfo.systemUptime - connectedAt >= 15 { attempt = 0 }
        connectedAt = nil
        var cause = error
        while true {
            discard()
            guard !stopping, !Task.isCancelled, attempt < 3,
                  (cause as? OnlineCaptionError)?.isRetryable == true else { throw cause }
            attempt += 1
            onRetry?(attempt)
            let delay = 1 << (attempt - 1)
            let wait = Task { [sleep] in try await sleep(delay) }
            retryTask = wait
            try await wait.value
            retryTask = nil
            do { try await open(); return }
            catch { cause = error }
        }
    }

    // Check receiver errors before draining audio, even during silence. / 静音时也先检查接收错误，再取出待发音频。
    func pump(read: () -> [Float]) async throws {
        if let receiveFailure { try await recover(from: receiveFailure) }
        guard !stopping else { return }
        let frame = read()
        guard !frame.isEmpty else { return }
        // Keep only the unsent frame, then drain the ring in order. / 只补发失败的这一帧，再按顺序发送缓存。
        while !stopping, let socket {
            do {
                try await socket.send(samples: frame)
                return
            } catch {
                try await recover(from: receiveFailure ?? error)
            }
        }
    }

    func prepareToStop() {
        stopping = true
        retryTask?.cancel()
        if !isReady { discard() }
    }

    // Cap the entire drain because a slow provider can leave hundreds of frames queued.
    // 为整个收尾设置总时限，避免网络缓慢时数百帧逐一等待超时。
    func finish(timeout: Duration = .seconds(8), read: () -> [Float]) async throws {
        if let receiveFailure { throw receiveFailure }
        guard isReady, let socket else { throw OnlineCaptionError.disconnected }
        let deadline = ContinuousClock.now.advanced(by: timeout)
        let watchdog = Task { @MainActor in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            if !Task.isCancelled { socket.close() }
        }
        defer { watchdog.cancel() }
        do {
            while true {
                guard ContinuousClock.now < deadline else { throw OnlineCaptionError.timeout }
                if let receiveFailure { throw receiveFailure }
                let samples = read()
                if samples.isEmpty { break }
                try await socket.send(samples: samples)
            }
            try await socket.finish()
        } catch {
            if ContinuousClock.now >= deadline { throw OnlineCaptionError.timeout }
            throw error
        }
    }

    func close() {
        stopping = true
        retryTask?.cancel()
        discard()
        onSentence = nil
        onInterrupted = nil
    }
}
