import XCTest
@testable import FastTranslate

@MainActor
private final class TestSocket: CaptionSocket {
    var unfinishedSentences: [OnlineCaptionStream.Sentence] = []
    var connectError: Error?
    var sendError: Error?
    var stallSend = false
    var received: [[Float]] = []
    var failure: ((Error) -> Void)?
    var sentence: ((OnlineCaptionStream.Sentence) -> Void)?
    var closed = false
    var finished = false

    func connect() async throws {
        if let connectError { throw connectError }
    }
    func listen(onSentence: @escaping (OnlineCaptionStream.Sentence) -> Void, onFailure: @escaping (Error) -> Void) {
        sentence = onSentence
        failure = onFailure
    }
    func send(samples: [Float]) async throws {
        if let sendError { throw sendError }
        if stallSend {
            for _ in 0..<200 where !closed { try await Task.sleep(for: .milliseconds(5)) }
            throw OnlineCaptionError.disconnected
        }
        received.append(samples)
    }
    func finish() async throws { finished = true }
    func close() { closed = true }
}

final class CaptionConnectionTests: XCTestCase {
    @MainActor func testInitialAudioAndReconnectPreserveOrderAndIgnoreOldSocket() async throws {
        let first = TestSocket(), second = TestSocket()
        var sockets = [first, second]
        var delays: [Int] = []
        let connection = CaptionConnection(makeSocket: { sockets.removeFirst() }, sleep: { delays.append($0) })
        let buffer = AudioRingBuffer()
        let samples = (0..<96_000).map { Float($0) }
        samples.withUnsafeBufferPointer { buffer.append($0.baseAddress!, count: $0.count) }
        connection.onConnected = { buffer.trim(lastSeconds: 5) }
        try await connection.connect()
        var sentences: [String] = []
        connection.listen { sentences.append($0.text) }
        try await connection.pump { buffer.drain(maxSeconds: 0.16) }
        XCTAssertEqual(first.received.first?.first, 16_000)
        first.failure?(OnlineCaptionError.disconnected)
        try await connection.pump { buffer.drain(maxSeconds: 0.16) }
        XCTAssertEqual(delays, [1])
        XCTAssertTrue(first.closed)
        first.sentence?(.init(id: 1, text: "old", isFinal: true))
        second.sentence?(.init(id: 1, text: "new", isFinal: true))
        XCTAssertEqual(sentences, ["new"])
        connection.prepareToStop()
        try await connection.finish { buffer.drain(maxSeconds: 0.16) }
        XCTAssertTrue(second.finished)
        XCTAssertEqual((first.received + second.received).flatMap { $0 }, Array(samples.suffix(80_000)))
        connection.close()
    }

    @MainActor func testRetryFailedFrameAndStopRepeatedDisconnections() async throws {
        var attempts: [Int] = []
        var sockets: [TestSocket] = []
        let connection = CaptionConnection(makeSocket: {
            let socket = TestSocket()
            if sockets.count < 2 { socket.sendError = OnlineCaptionError.timeout }
            sockets.append(socket)
            return socket
        }, sleep: { attempts.append($0) })
        try await connection.connect()
        connection.listen { _ in }
        var reads = 0
        try await connection.pump { reads += 1; return [1, 2] }
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(sockets.last?.received, [[1, 2]])
        sockets.last?.failure?(OnlineCaptionError.disconnected)
        try await connection.pump { [] }
        sockets.last?.failure?(OnlineCaptionError.disconnected)
        do {
            try await connection.pump { XCTFail("Unexpected audio read"); return [] }
            XCTFail("Exceeded retry budget")
        } catch OnlineCaptionError.disconnected {}
        XCTAssertEqual(attempts, [1, 2, 4])
        XCTAssertTrue(sockets.allSatisfy(\.closed))
    }

    @MainActor func testDoNotRetryAuthorizationAndCancelPendingConnection() async throws {
        let denied = TestSocket()
        denied.connectError = OnlineCaptionError.authorization
        let connection = CaptionConnection(makeSocket: { denied }, sleep: { _ in XCTFail("Unexpected retry") })
        do {
            try await connection.connect()
            XCTFail("Rejected connection was accepted")
        } catch OnlineCaptionError.authorization {}
        XCTAssertTrue(denied.closed)
        let interrupted = TestSocket()
        interrupted.connectError = OnlineCaptionError.timeout
        let retry = CaptionConnection(makeSocket: { interrupted })
        let task = Task { try await retry.connect() }
        while !interrupted.closed { await Task.yield() }
        retry.close()
        do {
            try await task.value
            XCTFail("Cancellation ignored")
        } catch is CancellationError {}
    }

    func testThrottlePreviewByTimeAndGrowth() {
        var preview = CaptionPreview()
        XCTAssertFalse(preview.shouldRequest("明天", direction: .outgoing, now: 1))
        XCTAssertTrue(preview.shouldRequest("明天上午九点", direction: .outgoing, now: 2))
        XCTAssertFalse(preview.shouldRequest("明天上午九点开始检查设备", direction: .outgoing, now: 3))
        XCTAssertTrue(preview.shouldRequest("明天上午九点开始检查设备", direction: .outgoing, now: 4))
        XCTAssertFalse(preview.shouldRequest("明天上午九点开始检查设备", direction: .outgoing, now: 10))
        XCTAssertTrue(preview.shouldRequest("Please check the instrument", direction: .incoming, now: 12))
        preview.resetSource()
        XCTAssertFalse(preview.shouldRequest("Please check the camera", direction: .incoming, now: 12.5))
        XCTAssertTrue(preview.shouldRequest("Please check the camera", direction: .incoming, now: 14))
    }

    func testCollapseOnlyLongDelimitedRepetition() {
        let runaway = "测试一下，" + String(repeating: "收到，", count: 80) + "请继续。"
        XCTAssertEqual(CaptionRepetition.compact(runaway), "测试一下，收到，收到，请继续。")
        let english = String(repeating: "let me ", count: 12) + "try."
        XCTAssertEqual(CaptionRepetition.compact(english), "let me let me try.")
        for token in ["42，", "A_22 ", "1 ", "A12B ", "M4-"] {
            let input = String(repeating: token, count: 10)
            XCTAssertEqual(CaptionRepetition.compact(input), input)
        }
        let normal = String(repeating: "好，", count: 7)
        XCTAssertEqual(CaptionRepetition.compact(normal), normal)
    }

    func testLegacyRecordAndUnconfirmedText() throws {
        let raw = #"{"id":"5b8c73c1-bdee-41b3-b085-7debf296f38f","startedAt":0,"mode":"面对面交流","entries":[{"id":"82a515f7-83dc-420b-97f8-a08b64438c62","createdAt":0,"original":"好","translation":"OK","direction":"outgoing","translationFailed":false}]}"#
        let record = try JSONDecoder().decode(CaptionRecord.self, from: Data(raw.utf8))
        XCTAssertNil(record.quality)
        var entry = try XCTUnwrap(record.entries.first)
        entry.unconfirmed = true
        let metrics = CaptionSummaryMetrics(record.entries + [entry])
        XCTAssertEqual(metrics.completed, 1)
        XCTAssertEqual(metrics.short, 1)
        XCTAssertEqual(metrics.translated, 1)
        XCTAssertEqual(metrics.failed, 0)
        XCTAssertNil(metrics.meanMilliseconds)
    }
}

extension CaptionConnectionTests {
    // Set FT_CAPTION_SOAK_SECONDS to run against a real clock using generated PCM and a test socket.
    // 设置 FT_CAPTION_SOAK_SECONDS 可用合成 PCM 和测试连接按真实时间持续运行。
    @MainActor func testContinuousFramesThroughRepeatedDisconnects() async throws {
        let seconds = Int(ProcessInfo.processInfo.environment["FT_CAPTION_SOAK_SECONDS"] ?? "") ?? 0
        let frames = seconds > 0 ? seconds * 10 : 1_200
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .systemAudio)
        var socket = TestSocket()
        var reconnects = 0
        let connection = CaptionConnection(makeSocket: {
            socket = TestSocket()
            return socket
        }, sleep: { _ in })
        connection.onRetry = { _ in reconnects += 1 }
        try await connection.connect()
        connection.listen { sentence in
            guard sentence.isFinal else { return }
            var item = CaptionEntry(id: UUID(), createdAt: Date(), original: sentence.text, translation: "",
                                    direction: .incoming, translationFailed: false)
            store.updateEntry(item, recordID: id)
            guard let request = store.beginTranslation(item, in: id, fromHistory: false) else {
                XCTFail("Duplicate translation / 重复翻译")
                return
            }
            item.translation = "译文 \(sentence.id)"
            XCTAssertTrue(store.finishTranslation(request, with: item))
        }
        let ring = AudioRingBuffer()
        let start = ContinuousClock.now
        for frame in 0..<frames {
            let samples = Array(repeating: Float(frame % 64) / 64, count: 1_600)
            samples.withUnsafeBufferPointer { ring.append($0.baseAddress!, count: $0.count) }
            let previous = socket
            if frame > 0 && frame.isMultiple(of: 200) { previous.failure?(OnlineCaptionError.disconnected) }
            try await connection.pump { ring.drain(maxSeconds: 0.16) }
            if previous !== socket {
                XCTAssertTrue(previous.closed)
                previous.sentence?(.init(id: -1, text: "late", isFinal: true))
            }
            XCTAssertEqual(socket.received, [samples])
            socket.received.removeAll(keepingCapacity: true)
            if frame.isMultiple(of: 10) {
                socket.sentence?(.init(id: frame, text: "Sample \(frame)", isFinal: true))
            }
            if seconds > 0 {
                try await Task.sleep(until: start.advanced(by: .milliseconds(100 * (frame + 1))), clock: .continuous)
            }
        }
        connection.prepareToStop()
        try await connection.finish { ring.drain(maxSeconds: 0.16) }
        XCTAssertTrue(socket.finished)
        connection.close()
        store.finishCurrent(quality: CaptionQuality(online: true, reconnects: reconnects))
        let saved = try XCTUnwrap(CaptionRecordStore(directory: folder).records.first)
        XCTAssertEqual(reconnects, (frames - 1) / 200)
        XCTAssertEqual(saved.quality?.reconnects, reconnects)
        XCTAssertEqual(saved.entries.map(\.original), stride(from: 0, to: frames, by: 10).map { "Sample \($0)" })
        XCTAssertFalse(store.hasUnfinishedTranslations)
        XCTAssertEqual(saved.entries.map(\.translation), stride(from: 0, to: frames, by: 10).map { "译文 \($0)" })
        print("Frames / 帧", frames, "Reconnects / 重连", reconnects, "Elapsed / 用时", start.duration(to: .now))
    }
}

extension CaptionConnectionTests {
    @MainActor func testStopDeadlineClosesStalledTransportAndDoesNotRequestMoreFrames() async throws {
        let socket = TestSocket()
        let connection = CaptionConnection(makeSocket: { socket })
        try await connection.connect()
        socket.stallSend = true
        connection.prepareToStop()
        var reads = 0
        do {
            try await connection.finish(timeout: .milliseconds(50)) { reads += 1; return [1] }
            XCTFail("Stop did not time out")
        } catch OnlineCaptionError.timeout {}
        XCTAssertTrue(socket.closed)
        XCTAssertFalse(socket.finished)
        XCTAssertEqual(reads, 1)
        connection.close()
    }

    @MainActor func testOverlappingPartialsAreRetiredOncePerConnection() async throws {
        let first = TestSocket(), second = TestSocket()
        var sockets = [first, second]
        let connection = CaptionConnection(makeSocket: { sockets.removeFirst() }, sleep: { _ in })
        var interrupted = [String]()
        connection.onInterrupted = { interrupted.append(contentsOf: $0.map(\.text)) }
        try await connection.connect()
        connection.listen { _ in }
        first.unfinishedSentences = [.init(id: 1, text: "opening", isFinal: false),
                                     .init(id: 2, text: "middle", isFinal: false)]
        first.failure?(OnlineCaptionError.disconnected)
        try await connection.pump { [] }
        XCTAssertEqual(interrupted, ["opening", "middle"])
        second.unfinishedSentences = [.init(id: 1, text: "closing", isFinal: false)]
        connection.close()
        connection.close()
        XCTAssertEqual(interrupted, ["opening", "middle", "closing"])
    }
}
