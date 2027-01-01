import XCTest
@testable import FastTranslate

final class TranslationStreamTests: XCTestCase {
    private let first = #"data: {"choices":[{"delta":{"content":"请检查"},"finish_reason":null}]}"#
    private let last = #"data: {"choices":[{"delta":{"content":"相机。"},"finish_reason":"stop"}]}"#
    private let done = "data: [DONE]"

    private func stream(_ lines: [String]) -> AsyncStream<String> {
        AsyncStream { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
    }

    func testBothProvidersAcceptStopIncludingContentInLastChunk() async throws {
        let usage = #"data: {"choices":[],"usage":{"completion_tokens":5}}"#
        for bailian in [false, true] {
            var previews: [String] = []
            let lines = stream([": ping", "data:", first, last, usage])
            let result = try await TranslatorService.streamReply(lines: lines, bailian: bailian) { previews.append($0) }
            XCTAssertEqual(previews, ["请检查", "请检查相机。"])
            XCTAssertEqual(result, "请检查相机。")
        }
    }

    func testOnlyCompatibleProviderAcceptsDoneWithoutFinishReason() async throws {
        let result = try await TranslatorService.streamReply(lines: stream([first, done]), bailian: false) { _ in }
        XCTAssertEqual(result, "请检查")
        await assertIncomplete([first, done], bailian: true)
    }

    func testPartialRepliesAreNeverFinalized() async {
        for bailian in [false, true] {
            await assertIncomplete([first], bailian: bailian)
            await assertIncomplete([first, last, first, done], bailian: bailian)
            for failure in ["length", "content_filter", "tool_calls", "error"] {
                let line = last.replacingOccurrences(of: "stop", with: failure)
                await assertIncomplete([first, line, done], bailian: bailian)
            }
        }
    }

    func testMalformedChunksCannotBeSilentlyDroppedBeforeDone() async {
        for malformed in [#"data: {"choices":["#, #"data: {"error":{"message":"failed"}}"#] {
            do {
                let lines = stream([first, malformed, last, done])
                _ = try await TranslatorService.streamReply(lines: lines, bailian: false) { _ in }
                XCTFail("Accepted malformed stream")
            } catch TranslatorError.badResponse {
            } catch {
                XCTFail("Unexpected error \(error)")
            }
        }
    }

    private func assertIncomplete(_ lines: [String], bailian: Bool) async {
        do {
            _ = try await TranslatorService.streamReply(lines: stream(lines), bailian: bailian) { _ in }
            XCTFail("Accepted truncated stream")
        } catch TranslatorError.incompleteResponse {
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }
}
