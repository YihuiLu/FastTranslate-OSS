import XCTest
@testable import FastTranslate

final class SelectionPanelTests: XCTestCase {
    private let profile = TranslationProfile(id: "test", name: "Design", tone: .natural, glossary: "focus → 对焦")

    func testOnlyCompletedTextCanBeCopiedReadOrReplaced() {
        let model = PanelModel()
        model.canReplaceSelection = true
        model.state = .loading(action: .translate, source: "Thanks[微笑]")
        XCTAssertNil(model.completedOutput)
        model.isStreaming = true
        model.state = .result(action: .translate, source: "Thanks[微笑]", output: "谢谢", followups: [])
        XCTAssertNil(model.completedOutput)
        XCTAssertFalse(model.canReplace)
        model.state = .result(action: .translate, source: "Thanks[微笑]", output: "谢谢[微笑]", followups: [])
        model.isStreaming = false
        XCTAssertEqual(model.completedOutput, "谢谢[微笑]")
        XCTAssertTrue(model.canReplace)
        model.canReplaceSelection = false
        XCTAssertFalse(model.canReplace)
        model.canReplaceSelection = true
        model.state = .result(action: .summarize, source: "Thanks", output: "表达感谢", followups: [])
        XCTAssertEqual(model.completedOutput, "表达感谢")
        XCTAssertFalse(model.canReplace)
        model.state = .error(action: .translate, source: "Thanks", message: "Timeout")
        XCTAssertNil(model.completedOutput)
        XCTAssertFalse(model.canReplace)
    }

    func testReverseAndStyleStayWithCurrentSelection() {
        var options = SelectionTranslation(text: "[捂脸]OK", target: .auto, profile: profile)
        XCTAssertEqual(options.target, .zh)
        options.reverse()
        XCTAssertEqual(options.source, .zh)
        XCTAssertEqual(options.target, .en)
        options.profile.tone = .business
        XCTAssertEqual(options.profile.glossary, profile.glossary)
        let next = SelectionTranslation(text: "[捂脸]OK", target: .auto, profile: profile)
        XCTAssertEqual(next.target, .zh)
        XCTAssertEqual(next.profile.tone, .natural)
        options.reverse()
        XCTAssertEqual(options.target, .zh)
        XCTAssertEqual(options.source, next.source)
        var chinese = SelectionTranslation(text: "请确认焦距", target: .auto, profile: profile)
        XCTAssertEqual(chinese.target, .en)
        chinese.reverse()
        XCTAssertEqual(chinese.target, .zh)
        XCTAssertEqual(SelectionTranslation(text: "Hello", target: .fr, profile: profile).target, .fr)
    }

    func testToolbarCustomizationKeepsTranslationAndAdaptsWidth() {
        let all = SelectionTool.visible(hidden: 0)
        XCTAssertEqual(all.map(\.action), [.request(.translate), .request(.summarize), .request(.explain), .copy, .read])
        XCTAssertEqual(SelectionTool.visible(hidden: .max), [.translate])
        let tools = SelectionTool.visible(hidden: SelectionTool.summarize.rawValue | SelectionTool.read.rawValue)
        XCTAssertEqual(tools, [.translate, .explain, .copy])
        XCTAssertLessThan(SelectionTool.width(of: tools), SelectionTool.width(of: all))
        XCTAssertLessThan(SelectionTool.width(of: [.translate]), SelectionTool.width(of: tools))
    }

    func testReversingRetainsSourceInsteadOfTranslatingTheOutput() {
        let source = "Yes，可以"
        XCTAssertEqual(PanelState.result(action: .translate, source: source, output: "可以", followups: []).translationSource, source)
        XCTAssertEqual(PanelState.loading(action: .translate, source: source).translationSource, source)
        XCTAssertEqual(PanelState.error(action: .translate, source: source, message: "Error").translationSource, source)
        XCTAssertNil(PanelState.result(action: .explain, source: source, output: "Meaning", followups: []).translationSource)
    }
}
