import XCTest
import CryptoKit
@testable import FastTranslate

final class ManualDraftTests: XCTestCase {
    private let suite = "ft-draft-test." + UUID().uuidString
    private var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent(suite) }
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private let secret = SymmetricKey(size: .bits256)
    private var store: DraftStore {
        DraftStore(directory: folder) { [secret] _, _ in secret }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testAuthenticatedCiphertextAndNoPlaintext() throws {
        let draft = DraftStore.Entry(source: "Draft only / 暂不发送 🤝\nA42", edited: Date())
        try store.save(draft)
        let file = folder.appendingPathComponent("manual.v1")
        var bytes = try Data(contentsOf: file)
        XCTAssertNil(bytes.range(of: Data(draft.source.utf8)))
        XCTAssertEqual(try store.restore(), draft)
        let other = DraftStore(directory: folder) { _, _ in SymmetricKey(size: .bits256) }
        XCTAssertThrowsError(try other.restore())
        bytes[bytes.count - 1] ^= 1
        try bytes.write(to: file)
        XCTAssertThrowsError(try store.restore())
    }

    @MainActor func testEditsSurviveRestartOnlyUntilSuccessfulMatchingSubmission() throws {
        let model = ManualDraft(store: store, defaults: defaults)
        for count in 1...25 { model.edit("Revision \(count)") }
        model.submitted("Revision 24")
        model.flush()
        let relaunched = ManualDraft(store: store, defaults: defaults)
        XCTAssertEqual(relaunched.text, "Revision 25")
        relaunched.submitted("Revision 25")
        relaunched.flush()
        XCTAssertNil(try store.restore())
        XCTAssertEqual(relaunched.text, "Revision 25")
    }

    @MainActor func testClearAndOptOutDrainPendingWrites() throws {
        let model = ManualDraft(store: store, defaults: defaults)
        model.edit("erase")
        model.edit("")
        model.flush()
        XCTAssertNil(try store.restore())
        model.edit("unsent")
        model.setEnabled(false)
        model.edit("local only")
        model.flush()
        XCTAssertNil(try store.restore())
        XCTAssertEqual(model.text, "local only")
        let next = ManualDraft(store: store, defaults: defaults)
        next.flush()
        XCTAssertFalse(next.enabled)
        XCTAssertTrue(next.text.isEmpty)
    }

    @MainActor func testExpiryDoesNotEraseForegroundTextOrRefreshOnLaunch() throws {
        let now = Date()
        try store.save(.init(source: "pending", edited: now))
        let model = ManualDraft(store: store, defaults: defaults)
        XCTAssertEqual(try store.restore(at: now.addingTimeInterval(86_399))?.source, "pending")
        model.expire(at: now.addingTimeInterval(86_400))
        model.flush()
        XCTAssertEqual(model.text, "pending")
        XCTAssertNil(try store.restore())
        try store.save(.init(source: "past", edited: now.addingTimeInterval(-86_401)))
        XCTAssertNil(try store.restore())
        XCTAssertNil(try store.restore(at: now.addingTimeInterval(-2)))
    }

    @MainActor func testLockedPriorDraftIsNotOverwrittenByNewInput() throws {
        try store.save(.init(source: "protected", edited: Date()))
        let locked = DraftStore(directory: folder) { _, _ in throw CocoaError(.fileReadNoPermission) }
        let model = ManualDraft(store: locked, defaults: defaults)
        XCTAssertTrue(model.unreadable)
        model.edit("do not overwrite")
        model.flush()
        XCTAssertEqual(try store.restore()?.source, "protected")
        model.edit("")
        model.flush()
        XCTAssertNil(try store.restore())
    }

    func testLateUnlockCannotRevivePreviousCredential() throws {
        let secret = UnlockedSecret()
        XCTAssertThrowsError(try secret.authorize {
            secret.clear()
            return "old"
        })
        XCTAssertNil(secret.current())
        try secret.authorize { "new" }
        XCTAssertEqual(secret.current(), "new")
        secret.clear()
        XCTAssertNil(secret.current())
    }

    func testAuthorizationInProgressDoesNotBlockOtherWork() throws {
        let started = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let released = expectation(description: "authorization released")
        DispatchQueue.global().async {
            try? KeychainAccess.perform(interactive: true) {
                started.signal()
                _ = finished.wait(timeout: .now() + 4)
            }
            released.fulfill()
        }
        XCTAssertEqual(started.wait(timeout: .now() + 1), .success)
        XCTAssertThrowsError(try KeychainAccess.perform { XCTFail("overlap") })
        finished.signal()
        wait(for: [released], timeout: 1)
        XCTAssertEqual(try KeychainAccess.perform { 42 }, 42)
    }
}
