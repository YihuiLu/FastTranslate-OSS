import XCTest
@testable import FastTranslate

final class CaptionPresentationTests: XCTestCase {
    private func entry(_ direction: CaptionEntry.Direction, unconfirmed: Bool = false, failed: Bool = false) -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(), original: "Test", translation: "",
                     direction: direction, translationFailed: failed, unconfirmed: unconfirmed ? true : nil)
    }

    func testHidingUnconfirmedKeepsPendingAndRetryableEntriesWithoutChangingRecords() {
        let incoming = entry(.incoming)
        let fragment = entry(.incoming, unconfirmed: true)
        let failed = entry(.outgoing, failed: true)
        let entries = [incoming, fragment, failed]
        XCTAssertEqual(CaptionVisibleEntries.filter(entries, showUnconfirmed: false), [incoming, failed])
        XCTAssertEqual(CaptionVisibleEntries.filter(entries, showUnconfirmed: true), entries)
        XCTAssertEqual(CaptionVisibleEntries.filter(entries, direction: .incoming, showUnconfirmed: true), [incoming, fragment])
        XCTAssertEqual(CaptionVisibleEntries.filter(entries, direction: .incoming, showUnconfirmed: false), [incoming])
        XCTAssertEqual(CaptionVisibleEntries.filter(entries, direction: .outgoing, showUnconfirmed: false), [failed])
    }

    @MainActor func testCustomRecognitionDoesNotCarrySavedKeyToANewEndpoint() async throws {
        let suite = "test.caption.preferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = "wss://first.example/recognition"
        let next = "wss://second.example/recognition"
        defaults.set(initial, forKey: "onlineCaptionEndpoint")
        defaults.set("fixture-a", forKey: "onlineCaptionAPIKey")
        defaults.set("test-model", forKey: "onlineCaptionModel")
        let vault = TestCredentialVault()
        let credentials = ServiceCredentials(defaults: defaults, vault: vault)
        let settings = OnlineCaptionPreferences(defaults: defaults, fallback: .custom, credentials: credentials)
        XCTAssertTrue(settings.needsUnlock)
        XCTAssertTrue(settings.apiKey.isEmpty)
        await settings.unlock()
        XCTAssertFalse(settings.needsUnlock)
        XCTAssertFalse(settings.hasPendingChanges)
        settings.endpoint = next
        XCTAssertTrue(settings.apiKey.isEmpty)
        XCTAssertTrue(settings.hasPendingChanges)
        settings.save()
        XCTAssertNotNil(settings.error)
        XCTAssertEqual(defaults.string(forKey: "onlineCaptionEndpoint"), initial)
        XCTAssertNil(defaults.object(forKey: "onlineCaptionAPIKey"))
        XCTAssertEqual(credentials.snapshot(.recognition).key, "fixture-a")

        settings.provider = .bailian
        XCTAssertFalse(settings.hasPendingChanges)
        settings.provider = .custom
        settings.restore()
        XCTAssertEqual(settings.endpoint, initial)
        XCTAssertEqual(settings.apiKey, "fixture-a")
        XCTAssertFalse(settings.needsUnlock)
        XCTAssertFalse(settings.hasPendingChanges)
        settings.endpoint = next
        settings.apiKey = "fixture-b"
        settings.save()
        XCTAssertNil(settings.error)
        XCTAssertFalse(settings.hasPendingChanges)
        XCTAssertEqual(defaults.string(forKey: "onlineCaptionEndpoint"), next)
        XCTAssertNil(defaults.object(forKey: "onlineCaptionAPIKey"))
        XCTAssertEqual(credentials.snapshot(.recognition).key, "fixture-b")
        vault.denyRemoval = true
        settings.removeKey()
        XCTAssertNotNil(settings.error)
        XCTAssertEqual(settings.apiKey, "fixture-b")
        vault.denyRemoval = false
        settings.removeKey()
        XCTAssertTrue(settings.apiKey.isEmpty)
        XCTAssertTrue(vault.items.isEmpty)
        XCTAssertNil(defaults.string(forKey: "onlineCaptionAPIKey"))
        XCTAssertEqual(settings.endpoint, next)
    }
}
