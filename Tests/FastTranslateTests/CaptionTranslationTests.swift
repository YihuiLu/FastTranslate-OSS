import XCTest
@testable import FastTranslate

final class CaptionTranslationTests: XCTestCase {
    private let profile = TranslationProfile(
        id: "test", name: "Test", tone: .natural, glossary: "focal → 焦点\nfocal length → 焦距\nAI → 人工智能",
        preservedTerms: "Fast Translate Pro\n小星"
    )

    func testLanguageHintDisambiguatesMixedTextButCannotOverrideClearEvidence() {
        func route(_ text: String, _ language: String?) -> CaptionEntry.Direction {
            CaptionTranslation.direction(text: text, language: language, profile: profile)
        }
        XCTAssertEqual(route("ready 可以 go", "zh-CN"), .outgoing)
        XCTAssertEqual(route("ready 可以 go", "English"), .incoming)
        XCTAssertEqual(route("好", "en"), .outgoing)
        XCTAssertEqual(route("嗯", nil), .outgoing)
        XCTAssertEqual(route("Is the camera ready?", "zh"), .incoming)
        XCTAssertEqual(route("检查 Fast Translate Pro 的 focal length", "en"), .outgoing)
        XCTAssertEqual(route("Fast Translate Pro 可以用吗？", nil), .outgoing)
        XCTAssertEqual(route("Please check 小星 before the meeting", "zh"), .incoming)
        XCTAssertEqual(route("120", "yue"), .outgoing)
    }

    func testGlossaryFindsLongestTermsInBothDirectionsWithoutSubstringMatches() {
        let terms = CaptionTerms(profile)
        XCTAssertEqual(terms.glossary(for: "Check the Focal Length on this rail", direction: .incoming), "Focal Length → 焦距")
        XCTAssertEqual(terms.glossary(for: "调整焦距", direction: .outgoing), "焦距 → focal length")
        XCTAssertEqual(terms.glossary(for: "AI", direction: .incoming), "AI → 人工智能")
        XCTAssertEqual(terms.glossary(for: "rail", direction: .incoming), "")
    }

    func testValidShortResponsesIdentifiersAndUnitsAreNotFilteredOut() {
        for pair in [("嗯", "Hmm."), ("好", "OK."), ("明天", "Tomorrow."), ("小星", "小星")] {
            XCTAssertTrue(CaptionTranslation.accepts(pair.1, original: pair.0, direction: .outgoing, profile: profile))
        }
        for term in ["3.75 μm", "Qwen3-ASR", "Fast Translate Pro", "iPhone", "SDK", "20"] {
            XCTAssertTrue(CaptionTranslation.accepts(term, original: term, direction: .incoming, profile: profile), term)
        }
        XCTAssertTrue(CaptionTranslation.accepts("好。", original: "Yes", direction: .incoming, profile: profile))
        XCTAssertFalse(CaptionTranslation.accepts("Good afternoon!", original: "Good afternoon", direction: .incoming, profile: profile))
        XCTAssertFalse(CaptionTranslation.accepts("Sure.", original: "Yes", direction: .incoming, profile: profile))
        XCTAssertFalse(CaptionTranslation.accepts("我会", original: "我会。", direction: .outgoing, profile: profile))
        XCTAssertFalse(CaptionTranslation.accepts("  ", original: "嗯", direction: .outgoing, profile: profile))
    }

    private func entry(
        _ original: String, _ translation: String, _ direction: CaptionEntry.Direction = .incoming, failed: Bool = false
    ) -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(), original: original, translation: translation,
                     direction: direction, translationFailed: failed)
    }

    func testContextIsBoundedAlignedAndKeptWithinOneService() {
        let context = [
            entry("older", "更早"),
            entry("Set focus", "对焦"),
            entry("调焦距", "Set focal length", .outgoing),
            entry("pending", "")
        ]
        let references = CaptionTranslation.examples(context: context, direction: .incoming, expectedID: "a", currentID: "a")
        XCTAssertEqual(references, [
            TranslationExample(source: "Set focus", target: "对焦"),
            TranslationExample(source: "Set focal length", target: "调焦距")
        ])
        XCTAssertTrue(CaptionTranslation.examples(context: context, direction: .incoming, expectedID: "a", currentID: "b").isEmpty)
        let excluded = [entry("failed", "错", failed: true), entry(String(repeating: "A", count: 241), "长"), entry("OK", "OK")]
        XCTAssertTrue(CaptionTranslation.examples(context: excluded, direction: .incoming, expectedID: "a", currentID: "a").isEmpty)
    }

    func testReferenceFormattingForBailianAndCompatibleChat() throws {
        let example = TranslationExample(source: "Check the lens.", target: "检查镜头。")
        let messages = TranslatorService.translationMessages(system: "Translate", text: "Adjust it.", examples: [example])
        XCTAssertEqual(messages.compactMap { $0["role"] }, ["system", "user", "assistant", "user"])
        XCTAssertEqual(messages.last?["content"], "Adjust it.")
        let request = try QwenTranslation.request(
            text: "Adjust it.", source: .en, target: .zh, profile: profile, preserved: [],
            service: .qwenFlash, workspace: "", apiKey: "fixture", stream: false, examples: [example]
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(json["messages"] as? [[String: String]], [["role": "user", "content": "Adjust it."]])
        let options = try XCTUnwrap(json["translation_options"] as? [String: Any])
        XCTAssertEqual(options["tm_list"] as? [[String: String]], [["source": "Check the lens.", "target": "检查镜头。"]])
    }

    func testNeverSendPreviousSourceToChangedService() async throws {
        do {
            _ = try await CaptionTranslation.run(
                text: "A new sentence.", direction: .incoming, profile: profile, context: [], destinationID: "old-route"
            )
            XCTFail("Changed destination must require an explicit retry")
        } catch TranslatorError.destinationChanged {}
    }

    func testInvalidContextResponseRetriesJustOnceWithoutExamples() async throws {
        let examples = [TranslationExample(source: "Wait", target: "等一下")]
        var counts: [Int] = []
        let result = try await CaptionTranslation.validatedTranslation(references: examples) { refs in
            counts.append(refs.count)
            if !refs.isEmpty { throw TranslatorError.unexpectedLanguage }
            return "OK"
        }
        XCTAssertEqual(result, "OK")
        XCTAssertEqual(counts, [1, 0])
        do {
            _ = try await CaptionTranslation.validatedTranslation(references: examples) { refs in
                counts.append(refs.count)
                throw TranslatorError.httpError(429, "")
            }
            XCTFail("Expected a rate limit")
        } catch TranslatorError.httpError(429, _) { }
        XCTAssertEqual(counts, [1, 0, 1])
    }
}
