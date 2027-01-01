import AppKit
import XCTest
@testable import FastTranslate

final class CaptionQuitPromptTests: XCTestCase {
    @MainActor func testSavedAndSettledDoesNotPromptOrSaveAgain() async {
        let prompt = CaptionQuitPrompt(unsaved: false, translating: false)
        XCTAssertTrue(prompt.confirm(save: { XCTFail(); return false }, present: { _ in XCTFail(); return .abort }))
    }

    @MainActor func testOnlyExplicitSaveCanWriteAndFailureCancelsQuit() async {
        for pending in [true, false] {
            let prompt = CaptionQuitPrompt(unsaved: true, translating: pending)
            var attempts = 0
            for selection in [NSApplication.ModalResponse.alertFirstButtonReturn, .abort, .cancel] {
                XCTAssertFalse(prompt.confirm(save: { attempts += 1; return true }, present: { alert in
                    XCTAssertEqual(alert.buttons.count, 3)
                    XCTAssertTrue(alert.buttons[2].hasDestructiveAction)
                    XCTAssertEqual(alert.informativeText.contains("翻译"), pending)
                    return selection
                }))
            }
            XCTAssertTrue(prompt.confirm(save: { attempts += 1; return true }, present: { _ in .alertThirdButtonReturn }))
            XCTAssertEqual(attempts, 0)
            for writable in [false, true] {
                XCTAssertEqual(prompt.confirm(save: { attempts += 1; return writable },
                                              present: { _ in .alertSecondButtonReturn }), writable)
            }
            XCTAssertEqual(attempts, 2)
        }
    }

    @MainActor func testOnlyPendingTranslationsCanWaitOrExplicitlyQuit() async {
        let prompt = CaptionQuitPrompt(unsaved: false, translating: true)
        let save = { XCTFail(); return false }
        XCTAssertFalse(prompt.confirm(save: save, present: { _ in .alertFirstButtonReturn }))
        XCTAssertFalse(prompt.confirm(save: save, present: { _ in .alertThirdButtonReturn }))
        XCTAssertTrue(prompt.confirm(save: save, present: { alert in
            XCTAssertEqual(alert.buttons.count, 2)
            return .alertSecondButtonReturn
        }))
    }
}
