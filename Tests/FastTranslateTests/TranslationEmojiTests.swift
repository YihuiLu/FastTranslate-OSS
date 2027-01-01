import XCTest
@testable import FastTranslate

final class TranslationEmojiTests: XCTestCase {
    private func matches(_ text: String) -> [String] {
        TranslationEmoji.ranges(in: text).map { String(text[$0]) }
    }

    func testWeChatLabelsAndDuplicatesStayInOrder() {
        XCTAssertEqual(matches("[捂脸]OK[旺柴] Thanks[微笑][呲牙][握手][握手][破涕为笑]"),
                       ["[捂脸]", "[旺柴]", "[微笑]", "[呲牙]", "[握手]", "[握手]", "[破涕为笑]"])
    }

    func testCompoundEmojiAreWholeGraphemes() {
        let items = ["😂", "👍🏽", "❤️", "✌🏾", "👨‍👩‍👧‍👦", "👩🏼‍💻", "🇨🇳", "🇺🇸", "🏳️‍🌈", "1️⃣", "#️⃣", "*️⃣", "9\u{20E3}"]
        XCTAssertEqual(matches(items.joined()), items)
        XCTAssertEqual(matches("abc[微笑]👋🏿\n[项目]🇯🇵😂"), ["[微笑]", "👋🏿", "🇯🇵", "😂"])
    }

    func testOrdinaryTextSymbolsAndUnknownLabelsAreUntouched() {
        for input in ["", "[重要通知] [Project A] [用户] [微笑一下] [ 微笑 ]", "2026-12-31 #42 1*2 ® © ™ ↔",
                      "0\u{FE0F} #\u{FE0F} *\u{FE0F}", "❤\u{FE0E}", "[捂脸 [hello] [未知] 微笑]"] {
            XCTAssertTrue(matches(input).isEmpty, input)
        }
    }

    func testAdjacentLabelsWithinMultilineMessages() {
        XCTAssertEqual(matches("收到[微笑]\n[吃瓜][裂开]  [让我看看][666][Emm]"),
                       ["[微笑]", "[吃瓜]", "[裂开]", "[让我看看]", "[666]", "[Emm]"])
        XCTAssertEqual(matches("[文字😊]【重要】[未闭合[捂脸]"), ["😊", "[捂脸]"])
    }

    func testRangesReferToOriginalTextWithMixedUnicode() {
        let original = "e\u{0301}😊A[捂脸] 🇨🇳[微笑]测"
        var remaining = original
        for range in TranslationEmoji.ranges(in: original).reversed() {
            remaining.removeSubrange(range)
        }
        XCTAssertEqual(remaining, "e\u{0301}A 测")
    }
}
