import XCTest
@testable import FastTranslate

final class QualityCorpusTests: XCTestCase {
    private struct Corpus: Decodable {
        let version: Int
        let text: [BenchmarkCorpus.Example]
        let local, failures: [String]
    }

    private func corpus() throws -> Corpus {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Quality/v1/cases.json"))
        return try JSONDecoder().decode(Corpus.self, from: data)
    }

    func testSharedDirectionsTermsAndProtectedPayloads() async throws {
        let data = try corpus()
        XCTAssertEqual(data.version, 1)
        XCTAssertGreaterThanOrEqual(data.text.count, 200)
        XCTAssertEqual(Set(data.text.map(\.id)).count, data.text.count)
        for row in data.text {
            let route = TranslationDirection(text: row.source, target: .auto)
            XCTAssertEqual(route.target.rawValue, row.target, row.id)
            let direction: CaptionEntry.Direction = row.target == "zh" ? .incoming : .outgoing
            let profile = row.profile
            XCTAssertTrue(row.review(row.reference).isEmpty, row.id)
            let terms = CaptionTerms(profile).glossary(for: row.source, direction: direction)
            for item in row.glossary {
                let expected = direction == .incoming ? item.zh : item.en
                XCTAssertTrue(terms.contains(" → \(expected)"), row.id)
            }
            XCTAssertTrue(CaptionTranslation.accepts(row.reference, original: row.source,
                                                     direction: direction, profile: profile), row.id)
            var payload = row.source
            if let emoji = EmojiProtection(row.source) {
                let restored = try await emoji.translate(onUpdate: nil) { body, _, _ in
                    payload = body
                    return body
                }
                XCTAssertEqual(restored, row.source, row.id)
            }
            for literal in row.protected { XCTAssertTrue(payload.contains(literal), row.id) }
            for label in row.emoji { XCTAssertFalse(payload.contains(label), row.id) }
        }
    }

    func testPureEmojiBypassesNetworkAndSurvivesUnchanged() async throws {
        for original in try corpus().local {
            let protection = try XCTUnwrap(EmojiProtection(original))
            let result = try await protection.translate(onUpdate: nil) { _, _, _ in
                XCTFail("Unexpected outbound request")
                throw TranslatorError.badResponse
            }
            XCTAssertEqual(result, original)
        }
    }

    func testCancellationTruncationAndConnectionFailures() async throws {
        let data = try corpus()
        XCTAssertEqual(Set(data.failures), ["cancel", "truncated", "rateLimit", "offline"])
        for failure in data.failures {
            var attempts = 0
            do {
                _ = try await CaptionTranslation.validatedTranslation(
                    references: [TranslationExample(source: "Start", target: "开始")]
                ) { _ in
                    attempts += 1
                    switch failure {
                    case "cancel": throw CancellationError()
                    case "offline": throw URLError(.notConnectedToInternet)
                    case "rateLimit": throw TranslatorError.httpError(429, "")
                    case "truncated":
                        let stream = AsyncStream<String> { continuation in
                            continuation.yield(#"data: {"choices":[{"delta":{"content":"开始"}}]}"#)
                            continuation.finish()
                        }
                        return try await TranslatorService.streamReply(lines: stream, bailian: false) { _ in }
                    default: throw TranslatorError.badResponse
                    }
                }
                XCTFail("Accepted a failed response: \(failure)")
            } catch is CancellationError {
                XCTAssertEqual(failure, "cancel")
            } catch URLError.notConnectedToInternet {
                XCTAssertEqual(failure, "offline")
            } catch TranslatorError.httpError(429, _) {
                XCTAssertEqual(failure, "rateLimit")
            } catch TranslatorError.incompleteResponse {
                XCTAssertEqual(failure, "truncated")
            }
            XCTAssertEqual(attempts, failure == "truncated" ? 2 : 1, failure)
        }
    }
}

extension QualityCorpusTests {
    @MainActor
    func testCancelBeforeKeychainReturnsAndImmediatelyRestart() async throws {
        let session = BenchmarkSession(samples: Array(try corpus().text.prefix(2)))
        session.service = .qwenFlash
        let readyFirst = expectation(description: "First lookup started")
        var releaseFirst: CheckedContinuation<String, Never>?
        let pending = try XCTUnwrap(session.start(session.route, readKey: {
            await withCheckedContinuation { lookup in
                releaseFirst = lookup
                readyFirst.fulfill()
            }
        }, translate: { _, _, _ in
            XCTFail("A cancelled test must not send samples")
            return ""
        }))
        await fulfillment(of: [readyFirst], timeout: 2)
        XCTAssertTrue(session.note?.contains("钥匙串") == true)
        session.stop()
        XCTAssertFalse(session.running)
        XCTAssertTrue(session.rows.isEmpty)
        let readySecond = expectation(description: "Second lookup started")
        var releaseSecond: CheckedContinuation<String, Never>?
        var reads = 0
        let retry = try XCTUnwrap(session.start(session.route, readKey: {
            reads += 1
            return await withCheckedContinuation { lookup in
                releaseSecond = lookup
                readySecond.fulfill()
            }
        }, translate: { sample, _, key in
            XCTAssertEqual(key, "second")
            return sample.reference
        }))
        await fulfillment(of: [readySecond], timeout: 2)
        releaseFirst?.resume(returning: "first")
        await pending.value
        XCTAssertTrue(session.running)
        XCTAssertTrue(session.completed.isEmpty)
        releaseSecond?.resume(returning: "second")
        await retry.value
        XCTAssertFalse(session.running)
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(session.rows.count, 2)
        XCTAssertEqual(session.completed.count, 1)
        XCTAssertNil(session.note)
    }

    @MainActor
    func testKeychainFailureDoesNotCountAsModelFailureOrAffectCompatibleAPI() async throws {
        let session = BenchmarkSession(samples: Array(try corpus().text.prefix(1)))
        session.service = .qwenPlus
        let denied = try XCTUnwrap(session.start(session.route, readKey: {
            throw BailianCredential.Failure.missing
        }, translate: { _, _, _ in XCTFail("Missing credentials"); return "" }))
        await denied.value
        XCTAssertTrue(session.rows.isEmpty)
        XCTAssertFalse(session.running)
        XCTAssertTrue(session.note?.contains("测试未开始") == true)
        session.service = .compatible
        let compatible = try XCTUnwrap(session.start(session.route, readKey: {
            XCTFail("Compatible API must not request Bailian credentials")
            return ""
        }, translate: { sample, _, key in
            XCTAssertNil(key)
            return sample.reference
        }))
        await compatible.value
        XCTAssertTrue(session.rows.first?.successful == true)
    }
}
