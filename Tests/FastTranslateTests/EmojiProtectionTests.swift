import XCTest
@testable import FastTranslate

final class EmojiProtectionTests: XCTestCase {
    private let profile = TranslationProfile(id: "test", name: "Test", tone: .natural)

    func testIgnoreEmojiOnlyWhenChoosingAutomaticDirection() {
        for input in ["Thanks[微笑]", "[捂脸]OK", "See you[握手][握手]", "Hi👨‍👩‍👧‍👦[旺柴]"] {
            XCTAssertEqual(TranslationDirection(text: input, target: .auto).target, .zh)
            XCTAssertEqual(CaptionTranslation.direction(text: input, language: "zh", profile: profile), .incoming)
        }
        XCTAssertEqual(TranslationDirection(text: "[OK]明天见👍🏿", target: .auto).target, .en)
        XCTAssertEqual(TranslationDirection(text: "Thanks[微笑]", target: .ja).target, .ja)
        XCTAssertNil(EmojiProtection("[重要通知] [Project A]"))
        XCTAssertEqual(EmojiProtection("[重要通知] [Project A]😂")?.languageText, "[重要通知] [Project A]")
    }

    func testPureEmojiBypassEvenAnUnusableEndpoint() async throws {
        let input = "[微笑]🙂\n👩🏽‍💻 [握手][握手]！！！"
        let offline = TranslationDestination(service: .compatible, workspace: "", baseURL: "", model: "")
        let result = try await TranslatorService.run(
            action: .translate, text: input, targetLanguage: .auto, profile: profile, route: offline
        )
        XCTAssertEqual(result, input)
        XCTAssertTrue(CaptionTranslation.accepts(result, original: input, direction: .incoming, profile: profile))
        XCTAssertTrue(CaptionTranslation.accepts("OK[捂脸][捂脸]", original: "好[捂脸][捂脸]", direction: .outgoing, profile: profile))
        XCTAssertFalse(CaptionTranslation.accepts("world[微笑]", original: "hello[微笑]", direction: .incoming, profile: profile))
    }

    func testEdgeRunsNeverLeaveDeviceAndAppearOnce() async throws {
        let input = try XCTUnwrap(EmojiProtection("  [旺柴] Thanks 👏🏿[握手][握手]\n"))
        var partials: [String] = []
        let result = try await input.translate(onUpdate: { partials.append($0) }) { body, markers, stream in
            XCTAssertEqual(body, "Thanks")
            XCTAssertTrue(markers.isEmpty)
            await stream?("谢")
            return "谢谢😊"
        }
        XCTAssertEqual(partials, ["  [旺柴] 谢"])
        XCTAssertEqual(result, "  [旺柴] 谢谢 👏🏿[握手][握手]\n")
    }

    func testPreserveInlineBoundariesAndHideIncompleteStreamingMarkers() async throws {
        let plan = try XCTUnwrap(EmojiProtection("今天终于搞定了[捂脸][捂脸]，明天再测试一下😂"))
        var partials: [String] = []
        let output = try await plan.translate(onUpdate: { partials.append($0) }) { body, markers, stream in
            XCTAssertEqual(markers.count, 1)
            let marker = try XCTUnwrap(markers.first)
            XCTAssertEqual(body, "今天终于搞定了\n\(marker)\n，明天再测试一下")
            for partial in ["Done", "Done ⟦", "Done ⟦E1", "Done ⟦ E1 ⟧", "Done \(marker) test"] {
                await stream?(partial)
            }
            return "Done \(marker) 😊, test tomorrow"
        }
        XCTAssertEqual(partials, ["Done", "Done[捂脸][捂脸]test"])
        XCTAssertEqual(output, "Done[捂脸][捂脸], test tomorrow😂")
    }

    func testBadMarkersTriggerBoundedSegmentTranslation() async throws {
        let plan = try XCTUnwrap(EmojiProtection("Hi [微笑]\nsee you👍🏽tomorrow"))
        for bad in ["错译", "甲⟦E1⟧乙⟦E1⟧丙⟦E2⟧丁", "甲⟦E2⟧乙⟦E1⟧丙", "甲⟦E1⟧乙⟦E2⟧。"] {
            var calls = 0
            let result = try await plan.translate(onUpdate: nil) { body, markers, _ in
                calls += 1
                if !markers.isEmpty { return bad }
                return try XCTUnwrap(["Hi": "你好😊", "see you": "再见", "tomorrow": "明天"][body])
            }
            XCTAssertEqual(calls, 4)
            XCTAssertEqual(result, "你好 [微笑]\n再见👍🏽明天")
        }
    }

    func testNoCollisionWithUserText() async throws {
        let input = "Code ⟦E1⟧ [微笑] Hi"
        let plan = try XCTUnwrap(EmojiProtection(input))
        let output = try await plan.translate(onUpdate: nil) { body, markers, _ in
            XCTAssertFalse(markers.contains("⟦E1⟧"))
            return body
        }
        XCTAssertEqual(output, input)
    }

    func testNoRequestStormOnProviderErrorsOrLongMessages() async throws {
        let plan = try XCTUnwrap(EmojiProtection(String(repeating: "hello[微笑]", count: 8)))
        var calls = 0
        do {
            _ = try await plan.translate(onUpdate: nil) { _, _, _ in calls += 1; return "你好" }
            XCTFail("Unverified output must not be displayed")
        } catch TranslatorError.emojiMismatch {}
        XCTAssertEqual(calls, 1)
        let short = try XCTUnwrap(EmojiProtection("Hi😂there"))
        do {
            _ = try await short.translate(onUpdate: nil) { _, _, _ in
                calls += 1
                throw TranslatorError.httpError(429, "")
            }
            XCTFail("Provider error should propagate")
        } catch TranslatorError.httpError(429, _) {}
        XCTAssertEqual(calls, 2)
    }
}
