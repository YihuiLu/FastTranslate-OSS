import XCTest
@testable import FastTranslate

final class GlossaryTests: XCTestCase {
    func testPairedAndOneWayRulesRespectDirection() {
        let glossary = Glossary("焦距 → focal length\n夹具 ⇒ fixture\nfixture ⇒ 治具\nAI → 人工智能\nFocal → 焦点")
        XCTAssertNil(glossary.problem)
        XCTAssertEqual(glossary.selected(for: "Check the Focal Length of the fixture on the rail", target: .zh),
                       "Focal Length → 焦距\nfixture → 治具")
        XCTAssertEqual(glossary.selected(for: "夹具与焦距", target: .en), "夹具 → fixture\n焦距 → focal length")
        XCTAssertEqual(glossary.selected(for: "治具", target: .en), "")
        XCTAssertEqual(glossary.selected(for: "夹具", target: .fr), "")
        XCTAssertEqual(glossary.selected(for: "焦距", target: .zh), "")
        XCTAssertEqual(glossary.selected(for: "AI API ai", target: .zhTW), "AI → 人工智能\nai → 人工智能")
    }

    func testLongProductNamesDoNotDetermineDirection() {
        let profile = TranslationProfile(id: "demo", name: "demo", tone: .natural, preservedTerms: "Fast Camera Control Pro\n小星")
        let source = "Fast Camera Control Pro 好用吗？"
        XCTAssertEqual(TranslationDirection(text: source, target: .auto, profile: profile).target, .en)
        XCTAssertEqual(SelectionTranslation(text: source, target: .auto, profile: profile).target, .en)
        XCTAssertEqual(TranslationDirection(text: "Please check 小星", target: .auto, profile: profile).target, .zh)
        XCTAssertEqual(TranslationDirection(text: source, target: .fr, profile: profile).target, .fr)
    }

    func testAmbiguitiesAreNotSentToProviders() {
        let conflict = Glossary("焦距 → focus\n对焦 → focus\nAPI ⇒ 接口", preserved: "API")
        XCTAssertEqual(conflict.conflicts, ["api", "focus"])
        XCTAssertEqual(conflict.selected(for: "Focus API", target: .zh), "")
        XCTAssertEqual(conflict.selected(for: "对焦", target: .en), "对焦 → focus")
        let invalid = Glossary("\n原文\n术语→\n相机:camera")
        XCTAssertEqual(invalid.invalidLines, [2, 3])
        XCTAssertNotNil(invalid.problem)
    }

    func testTransferContainsOnlyVocabularyAndRejectsInvalidFiles() throws {
        let profile = TranslationProfile(id: "personal", name: "private", domain: "not exported", tone: .business,
                                         glossary: "相机 → camera\n夹具 => fixture", preservedTerms: "AB-12", recognitionHints: "private hints")
        let parsed = Glossary(profile)
        let data = try JSONEncoder().encode(parsed.file.checked())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["version", "terms", "preserved"])
        XCTAssertEqual(try Glossary.File.decode(data, json: true), parsed.file)
        let tsv = Data("\u{FEFF}相机\tcamera\r\n焦距\tfocal length".utf8)
        XCTAssertEqual(try Glossary.File.decode(tsv, json: false).terms.count, 2)
        for input in [#"{"version":2,"terms":[],"preserved":[]}"#, #"{"version":1,"terms":[],"preserved":["term\nother"]}"#] {
            XCTAssertThrowsError(try Glossary.File.decode(Data(input.utf8), json: true))
        }
        XCTAssertThrowsError(try Glossary.File.decode(Data(repeating: 65, count: 1_048_577), json: false))
        XCTAssertThrowsError(try Glossary.File.decode(Data("bad row\n相机 → camera".utf8), json: false))
    }

    @MainActor func testPreviewMergeReplacementAndUndoPersistWithoutClobberingEdits() async throws {
        let suite = "test.glossary.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = TranslationProfiles(defaults: defaults)
        profiles.binding(\.glossary).wrappedValue = "焦距 → focal length"
        let original = profiles.current
        let parsed = Glossary(original)
        let imported = Glossary("焦距 → focal length\n夹具 ⇒ fixture", preserved: "ABC").file
        let merged = parsed.applying(imported, replace: false)
        XCTAssertEqual(merged.file.terms.count, 2)
        XCTAssertEqual(profiles.current, original)
        let competing = Glossary("焦距 → focus").file
        XCTAssertThrowsError(try profiles.applyGlossary(parsed.applying(competing, replace: false), to: original))
        try profiles.applyGlossary(merged, to: original)
        XCTAssertTrue(profiles.canUndoImport)
        XCTAssertEqual(TranslationProfiles(defaults: defaults).current.preservedTerms, "ABC")
        profiles.undoImport()
        XCTAssertEqual(TranslationProfiles(defaults: defaults).current, original)
        let replaced = parsed.applying(competing, replace: true)
        try profiles.applyGlossary(replaced, to: original)
        XCTAssertEqual(profiles.current.glossary, "焦距 → focus")
        profiles.binding(\.glossary).wrappedValue = "new"
        profiles.undoImport()
        XCTAssertEqual(profiles.current.glossary, "new")
        XCTAssertThrowsError(try profiles.applyGlossary(merged, to: original))
    }
}
