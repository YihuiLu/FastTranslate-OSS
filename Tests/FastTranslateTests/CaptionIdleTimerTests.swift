import XCTest
@testable import FastTranslate

final class CaptionIdleTimerTests: XCTestCase {
    func testQuietFromStartWarnsThenStops() {
        var timer = CaptionIdleTimer(now: 20)
        XCTAssertEqual(timer.check(now: 589, limit: .defaultLimit, pendingSpeech: false), .active)
        XCTAssertEqual(timer.check(now: 590, limit: .defaultLimit, pendingSpeech: false), .warning(30))
        XCTAssertEqual(timer.check(now: 619.5, limit: .defaultLimit, pendingSpeech: false), .warning(1))
        XCTAssertEqual(timer.check(now: 620, limit: .defaultLimit, pendingSpeech: false), .stop)
    }

    func testRecognitionResetsTimerButEmptyResultsDoNot() {
        var timer = CaptionIdleTimer(now: 0)
        for text in ["你好", "Testing", "123"] {
            timer.recognize(text, now: 59)
            XCTAssertEqual(timer.check(now: 60, limit: .one, pendingSpeech: false), .active)
            timer.recognize("   …。", now: 100)
            XCTAssertEqual(timer.check(now: 119, limit: .one, pendingSpeech: false), .stop)
            timer = CaptionIdleTimer(now: 0)
        }
    }

    func testPendingSpeechGetsOneGracePeriod() {
        var timer = CaptionIdleTimer(now: 0)
        XCTAssertEqual(timer.check(now: 60, limit: .one, pendingSpeech: true), .warning(5))
        XCTAssertEqual(timer.check(now: 65, limit: .one, pendingSpeech: true), .stop)
        timer = CaptionIdleTimer(now: 0)
        XCTAssertEqual(timer.check(now: 60, limit: .one, pendingSpeech: true), .warning(5))
        timer.recognize("刚开始说话", now: 62)
        XCTAssertEqual(timer.check(now: 65, limit: .one, pendingSpeech: true), .active)
    }

    func testDisabledAndManualRestart() {
        var timer = CaptionIdleTimer(now: 0)
        XCTAssertEqual(timer.check(now: 86_400, limit: .off, pendingSpeech: false), .active)
        timer = CaptionIdleTimer(now: 86_400)
        XCTAssertEqual(timer.check(now: 86_420, limit: .one, pendingSpeech: false), .active)
    }

    func testAppearanceOverridesOnlyForExplicitChoice() {
        XCTAssertNil(AppTheme.system.appearance)
        XCTAssertEqual(AppTheme.light.appearance?.name, .aqua)
        XCTAssertEqual(AppTheme.dark.appearance?.name, .darkAqua)
    }
}
