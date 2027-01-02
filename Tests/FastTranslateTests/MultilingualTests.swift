import XCTest
@testable import FastTranslate

final class MultilingualTests: XCTestCase {
    private let profile = TranslationProfile(id: "test", name: "Test", tone: .natural)

    func testEmbeddedCatalogMatchesEverySharedEntry() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Quality/languages.json")
        let rows = try JSONDecoder().decode([[String: String]].self, from: Data(contentsOf: file))
        let languages = TargetLanguage.textLanguages
        XCTAssertEqual(rows.count, 92)
        XCTAssertEqual(Set(languages.map(\.code)).count, 92)
        XCTAssertEqual(TargetLanguage.spoken.count, 27)
        XCTAssertEqual(rows, languages.map {
            ["code": $0.code, "name": $0.qwenName, "zh": $0.displayName, "asr": $0.asr ?? "", "tier": $0.tier.rawValue]
        })
        XCTAssertEqual(TargetLanguage.detected("fil-PH"), .tl)
        XCTAssertEqual(TargetLanguage.detected("no"), .nb)
        XCTAssertEqual(TargetLanguage.detected("zh-CN"), .zh)
        XCTAssertNil(TargetLanguage.detected("invalid"))
        XCTAssertEqual(TargetLanguage.yue.whisperCode, "zh")
        XCTAssertEqual(TargetLanguage.tl.whisperCode, "tl")
        XCTAssertEqual(TargetLanguage.nb.whisperCode, "no")
    }

    func testQwenSpeechSupportIsCheckedOnlyForInputLanguages() {
        XCTAssertEqual(TargetLanguage.detected("Filipino"), .tl)
        XCTAssertEqual(TargetLanguage.tl.qwenSpeechName, "Filipino")
        XCTAssertEqual(TargetLanguage.spoken.filter { $0.qwenSpeechName == nil }, [.uk, .is, .nb])
        XCTAssertNotNil(CaptionLanguages(source: .zh, target: .uk).qwenSpeechIssue)
        XCTAssertNotNil(CaptionLanguages(mode: .oneWay, source: .nb, target: .fr).qwenSpeechIssue)
        XCTAssertNil(CaptionLanguages(mode: .oneWay, source: .fr, target: .uk).qwenSpeechIssue)
        XCTAssertNil(CaptionLanguages(mode: .meeting, source: .nb, target: .uk).qwenSpeechIssue)
    }

    func testAnyTextPairAndSelectionReversePreserveExplicitLanguages() {
        for target in TargetLanguage.textLanguages {
            let automatic = TranslationDirection(text: "Bonjour", source: .auto, target: target)
            XCTAssertEqual(automatic.source, .auto)
            XCTAssertEqual(automatic.target, target)
            for source in TargetLanguage.textLanguages where source != target {
                var selection = SelectionTranslation(text: "Sample", source: source, target: target, profile: profile)
                XCTAssertEqual(selection.source, source)
                XCTAssertEqual(selection.target, target)
                selection.reverse()
                XCTAssertEqual(selection.source, target)
                XCTAssertEqual(selection.target, source)
            }
        }
    }

    func testAllProviderNamesAreSentUnchanged() throws {
        let languages = TargetLanguage.textLanguages
        for (index, source) in languages.enumerated() {
            let target = languages[(index + 1) % languages.count]
            let request = try QwenTranslation.request(
                text: "Sample", source: source, target: target, profile: profile, preserved: [],
                service: .qwenFlash, workspace: "", apiKey: "fixture", stream: false, examples: []
            )
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            let options = try XCTUnwrap(json["translation_options"] as? [String: Any])
            XCTAssertEqual(options["source_lang"] as? String, source.qwenName)
            XCTAssertEqual(options["target_lang"] as? String, target.qwenName)
        }
    }

    func testCantoneseAndMandarinPreserveExactMatchesAndHandleSharedLabels() {
        for plan in [CaptionLanguages(source: .zh, target: .yue), CaptionLanguages(source: .yue, target: .zh)] {
            XCTAssertEqual(plan.direction(text: "早晨", language: "zh", profile: profile)?.sourceLanguage, .zh)
            XCTAssertEqual(plan.direction(text: "早晨", language: "yue-HK", profile: profile)?.sourceLanguage, .yue)
            XCTAssertNotNil(plan.whisperSpeechNotice)
        }
        for paired in [TargetLanguage.en, .fr] {
            for plan in [CaptionLanguages(source: .yue, target: paired), CaptionLanguages(source: paired, target: .yue)] {
                let heard = plan.direction(text: "早晨", language: "zh", profile: profile)
                XCTAssertEqual(heard, CaptionEntry.Direction(source: .yue, target: paired))
                XCTAssertNil(plan.whisperSpeechNotice)
            }
            let plan = CaptionLanguages(source: paired, target: .zh)
            XCTAssertEqual(plan.direction(text: "早晨", language: "yue", profile: profile), plan.forward.reversed)
        }
        XCTAssertNil(CaptionLanguages(mode: .oneWay, source: .zh, target: .yue).whisperSpeechNotice)
    }

    func testBothDirectionsForEverySpeechPair() {
        for source in TargetLanguage.spoken {
            for target in TargetLanguage.spoken where target != source {
                let plan = CaptionLanguages(source: source, target: target)
                XCTAssertTrue(plan.isValid)
                XCTAssertNil(plan.fixedSource)
                XCTAssertEqual(plan.direction(text: "42", language: source.asr, profile: profile), plan.forward)
                XCTAssertEqual(plan.direction(text: "42", language: target.asr, profile: profile), plan.forward.reversed)
            }
        }
        XCTAssertNil(CaptionLanguages().direction(text: "Goedemorgen", language: "nl", profile: profile))
        XCTAssertNil(CaptionLanguages().direction(text: "A", language: "unknown", profile: profile))
        XCTAssertEqual(CaptionLanguages().direction(text: "Hello", language: "auto", profile: profile), .incoming)
        XCTAssertNil(CaptionLanguages(source: .fr, target: .de).direction(text: "Hello", language: "en", profile: profile))
        XCTAssertFalse(CaptionLanguages(source: .en, target: .en).isValid)
        XCTAssertFalse(CaptionLanguages(source: .fr, target: .fa).isValid)
    }

    func testFixedAndMeetingModesAllowTextOnlyTargets() async throws {
        let fixed = CaptionLanguages(mode: .oneWay, source: .de, target: .fa)
        XCTAssertTrue(fixed.isValid)
        XCTAssertEqual(fixed.fixedSource, .de)
        XCTAssertEqual(fixed.direction(text: "Gut", language: "en", profile: profile), fixed.forward)
        var plan = CaptionLanguages(mode: .meeting, source: .zh, target: .fa)
        XCTAssertTrue(plan.isValid)
        XCTAssertNil(plan.fixedSource)
        XCTAssertEqual(plan.direction(text: "Gut", language: "de", profile: profile), fixed.forward)
        XCTAssertEqual(plan.direction(text: "OK", language: nil, profile: profile)?.sourceLanguage, .auto)
        plan.target = .zh
        XCTAssertTrue(plan.isValid)
        let same = try XCTUnwrap(plan.direction(text: "测试", language: "zh", profile: profile))
        let original = try await CaptionTranslation.run(
            text: "测试", direction: same, profile: profile, context: [], destinationID: "no-remote-call"
        )
        XCTAssertEqual(original, "测试")
    }

    func testPreferencesAndLegacyRecordCompatibility() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let plan = CaptionLanguages(mode: .oneWay, source: .ja, target: .fa)
        plan.save(defaults: defaults)
        XCTAssertEqual(CaptionLanguages.load(defaults: defaults), plan)
        defaults.set(try JSONEncoder().encode(CaptionLanguages(source: .en, target: .en)), forKey: "captionLanguages")
        XCTAssertEqual(CaptionLanguages.load(defaults: defaults), CaptionLanguages())
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(CaptionEntry.Direction.self, from: Data("\"incoming\"".utf8)), .incoming)
        XCTAssertEqual(try decoder.decode(CaptionEntry.Direction.self, from: Data("\"outgoing\"".utf8)), .outgoing)
        let data = try JSONEncoder().encode(plan.forward)
        XCTAssertEqual(try decoder.decode(CaptionEntry.Direction.self, from: data), plan.forward)
        XCTAssertEqual(plan.forward.label, "日语 → 西波斯语")
    }

    func testMeetingContextExcludesUnrelatedLanguages() {
        let pair = CaptionEntry.Direction(source: .fr, target: .de)
        let rows = [pair, pair.reversed, .incoming].map {
            CaptionEntry(id: UUID(), createdAt: Date(), original: "Bonjour", translation: "Hallo", direction: $0, translationFailed: false)
        }
        let examples = CaptionTranslation.examples(context: rows, direction: pair, expectedID: nil, currentID: "")
        XCTAssertEqual(examples.map(\.source), ["Bonjour", "Hallo"])
        XCTAssertEqual(examples.map(\.target), ["Hallo", "Bonjour"])
    }

    func testNonLatinCaptionValidation() {
        let samples: [(TargetLanguage, String)] = [
            (.ja, "こんにちは"), (.ko, "안녕"), (.ar, "مرحبا"), (.ru, "Привет"), (.hi, "नमस्ते"), (.th, "สวัสดี")
        ]
        for (language, translated) in samples {
            let direction = CaptionEntry.Direction(source: .en, target: language)
            XCTAssertTrue(CaptionTranslation.accepts(translated, original: "Hello", direction: direction, profile: profile))
            XCTAssertFalse(CaptionTranslation.accepts("Good morning", original: "Hello", direction: direction, profile: profile))
        }
    }
}
