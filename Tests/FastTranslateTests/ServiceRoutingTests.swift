import XCTest
@testable import FastTranslate

final class ServiceRoutingTests: XCTestCase {
    private let route = TranslationDestination(service: .qwenFlash, workspace: "", baseURL: "https://example.org/v1", model: "sample")

    func testDialogueSelectionIsIndependentAndBoundToService() throws {
        let compatible = TranslationDestination.dialogue(for: route, provider: .compatible)
        let bailian = TranslationDestination.dialogue(for: route, provider: .bailian)
        XCTAssertEqual(compatible.model, "sample")
        XCTAssertEqual(compatible.baseURL, route.baseURL)
        XCTAssertEqual(bailian.model, "qwen-plus")
        XCTAssertEqual(bailian.baseURL, "https://dashscope.aliyuncs.com/compatible-mode/v1")
        XCTAssertEqual(route.service, .qwenFlash)
        XCTAssertNoThrow(try compatible.checkDialogue(against: compatible))
        XCTAssertThrowsError(try compatible.checkDialogue(against: bailian))
        let next = TranslationDestination(service: .compatible, workspace: "updated", baseURL: "https://other.example/v1", model: "sample")
        XCTAssertThrowsError(try compatible.checkDialogue(against: .dialogue(for: next, provider: .compatible)))
        XCTAssertThrowsError(try bailian.checkDialogue(against: .dialogue(for: next, provider: .bailian)))
    }

    func testDiagnosticsDoNotEchoServerData() {
        for status in [301, 400, 401, 402, 403, 404, 409, 429, 500] {
            XCTAssertFalse(TranslatorError.httpError(status, "sensitive").localizedDescription.contains("sensitive"))
        }
    }

    func testSignDecimalAndRepetitionChangesNeedReview() {
        XCTAssertTrue(TranslationChecks.changedNumbers("−12 V", "12 V"))
        XCTAssertTrue(TranslationChecks.changedNumbers("3.5 mm", "35 mm"))
        XCTAssertTrue(TranslationChecks.changedNumbers("35+35", "35"))
        XCTAssertFalse(TranslationChecks.changedNumbers("调整 35 mm，焦比 2.8", "Set f/2.8 at 35 mm."))
        XCTAssertFalse(TranslationChecks.changedNumbers("３５ mm", "35 mm"))
    }

    func testEvaluationCasesAndMedian() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let samples = try BenchmarkCorpus.load(root.appendingPathComponent("Quality/v1/cases.json"))
        XCTAssertEqual(samples.count, 12)
        for sample in samples {
            XCTAssertEqual(sample.review(sample.reference), [], sample.id)
        }
        XCTAssertTrue(try XCTUnwrap(samples.first { $0.id == "t025" }).review("Please set it to 50 mm.").contains("术语"))
        XCTAssertTrue(try XCTUnwrap(samples.first { $0.id == "t121" }).review("OK.").contains("表情"))
        let times = [30, 10, 50, 40].map { BenchmarkResult(id: "x", model: "fixture", output: "ok", latency_ms: $0, error: nil, review: []) }
        XCTAssertEqual(BenchmarkResult.median(times), 35)
        XCTAssertNil(BenchmarkResult.median([]))
    }
}
