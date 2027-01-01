import XCTest
@testable import FastTranslate

final class CostEstimateTests: XCTestCase {
    func testPublishedExampleAndLocalAudio() {
        var estimate = CostEstimate()
        XCTAssertEqual(estimate.seconds, 3_600)
        XCTAssertEqual(estimate.recognition, 1.188, accuracy: 1e-8)
        XCTAssertEqual(estimate.translation, 0.0318, accuracy: 1e-8)
        XCTAssertEqual(estimate.total, 1.2198, accuracy: 1e-8)
        estimate.model = .plus
        XCTAssertEqual(estimate.total, 1.2744, accuracy: 1e-8)
        estimate.localRecognition = true
        XCTAssertEqual(estimate.total, 0.0864, accuracy: 1e-8)
    }

    func testCustomUsageAndPresetLimits() {
        var estimate = CostEstimate()
        estimate.input = 50_000
        estimate.output = 18_000
        XCTAssertEqual(estimate.total, 1.2581, accuracy: 1e-8)
        estimate.setDuration(0)
        XCTAssertEqual([estimate.minutes, estimate.input, estimate.output], [1, 200, 200])
        estimate.setDuration(250)
        XCTAssertEqual([estimate.minutes, estimate.input, estimate.output], [240, 48000, 48000])
        XCTAssertEqual(estimate.total, 4.8792, accuracy: 1e-8)
    }

    func testHalfCentRoundsUpAfterSummingBothRates() {
        var estimate = CostEstimate()
        estimate.setDuration(25)
        estimate.input = 0
        estimate.output = 0
        XCTAssertEqual(estimate.displayTotal, "0.50")
        estimate.setDuration(60)
        XCTAssertEqual(estimate.displayTotal, "1.22")
        estimate.model = .plus
        XCTAssertEqual(estimate.displayTotal, "1.27")
    }

    func testCompleteCompatibleEndpointAndLegacyBaseRoute() throws {
        for suffix in ["", "/", "/chat/completions", "/chat/completions/"] {
            let root = "https://example.org/gateway/v1"
            let service = CompatibleAPI(baseURL: root + suffix, model: "fixture", apiKey: "test")
            XCTAssertEqual(try service.request(path: "chat/completions").url?.absoluteString, root + "/chat/completions")
            XCTAssertEqual(try service.request(path: "models").url?.absoluteString, root + "/models")
        }
    }
}
