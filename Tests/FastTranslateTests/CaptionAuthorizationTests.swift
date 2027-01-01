import XCTest
@testable import FastTranslate

final class CaptionAuthorizationTests: XCTestCase {
    private func translation(_ service: TranslationService, workspace: String = "") -> TranslationDestination {
        TranslationDestination(service: service, workspace: workspace, baseURL: "https://api.example/v1", model: "test")
    }

    private func route(_ speech: OnlineRecognitionProvider?, _ text: TranslationService) -> CaptionServiceRoute {
        CaptionServiceRoute(translation: translation(text), recognition: speech,
                            recognitionAddress: speech == .custom ? "wss://speech.example/realtime" : nil,
                            recognitionModel: speech == .custom ? "asr" : nil)
    }

    func testBothBailianTasksShareOneReadWithoutLoadingCustomSecrets() async throws {
        let request = route(.bailian, .qwenFlash)
        var reads = 0
        let result = try await request.authorize(readBailian: { reads += 1; return "temporary" }, readRecognition: {
            XCTFail("Unexpected custom speech credential read")
            throw CancellationError()
        }, validateCompatible: { _ in XCTFail("Unexpected custom translation credential read") })
        XCTAssertEqual(result.connection?.apiKey, "temporary")
        XCTAssertEqual(reads, 1)
        for _ in 0..<10 { XCTAssertEqual(try result.translation.key(for: request.translation), "temporary") }
        XCTAssertThrowsError(try result.translation.key(for: translation(.compatible)))
        XCTAssertThrowsError(try result.translation.key(for: translation(.qwenFlash, workspace: "another")))
        XCTAssertThrowsError(try result.translation.key(for: translation(.qwenPlus)))
        XCTAssertFalse(request.matches(route(.custom, .qwenFlash)))
    }

    func testMixedBackendsDoNotShareKeysOrReadUnusedKeys() async throws {
        let directSpeech = try await route(.bailian, .compatible).authorize(
            readBailian: { "voice-only" }, validateCompatible: { _ in }
        )
        XCTAssertEqual(directSpeech.connection?.apiKey, "voice-only")
        XCTAssertNil(try directSpeech.translation.key(for: translation(.compatible)))
        let directText = try await route(.custom, .qwenPlus).authorize(readBailian: { "translation-only" }, readRecognition: {
            .init(endpoint: "wss://speech.example/realtime", model: "asr", key: "speech-only", issue: nil)
        })
        XCTAssertEqual(directText.connection?.apiKey, "speech-only")
        XCTAssertEqual(try directText.translation.key(for: translation(.qwenPlus)), "translation-only")
        let local = try await route(nil, .compatible).authorize(readBailian: {
            XCTFail("Unexpected Bailian credential read")
            throw CancellationError()
        }, readRecognition: {
            XCTFail("Unexpected online speech credential read")
            throw CancellationError()
        }, validateCompatible: { _ in })
        XCTAssertNil(local.connection)
    }

    func testCustomRouteChangedDuringAuthorizationRejectsCredentials() async throws {
        do {
            _ = try await route(.custom, .compatible).authorize(readRecognition: {
                .init(endpoint: "wss://different.example/realtime", model: "asr", key: "private", issue: nil)
            }, validateCompatible: { _ in })
            XCTFail("Expected the changed URL to be rejected")
        } catch TranslatorError.destinationChanged {}
    }

    func testCancellationRejectsLateCredentialBeforeConnection() async throws {
        let request = route(.bailian, .qwenFlash)
        let task = Task {
            try await request.authorize(readBailian: {
                withUnsafeCurrentTask { $0?.cancel() }
                return "late"
            })
        }
        do {
            _ = try await task.value
            XCTFail("Unexpected successful authorization after cancellation")
        } catch is CancellationError {}
    }

    @MainActor func testOpeningBuiltInSettingsDoesNotReadPreviouslySavedCustomKey() async throws {
        let suite = "test.caption.credential.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vault = TestCredentialVault()
        let first = ServiceCredentials(defaults: defaults, vault: vault)
        try first.save(.recognition, endpoint: "wss://speech.example/realtime", model: "asr", key: "saved")
        let count = vault.reads
        let second = ServiceCredentials(defaults: defaults, vault: vault)
        let preferences = OnlineCaptionPreferences(defaults: defaults, fallback: .bailian, credentials: second)
        XCTAssertTrue(preferences.apiKey.isEmpty)
        XCTAssertFalse(preferences.hasPendingChanges)
        await preferences.unlock()
        XCTAssertEqual(vault.reads, count)
        preferences.provider = .custom
        XCTAssertTrue(preferences.needsUnlock)
        XCTAssertEqual(vault.reads, count)
        await preferences.unlock()
        XCTAssertEqual(vault.reads, count + 1)
        XCTAssertEqual(preferences.apiKey, "saved")
        XCTAssertFalse(preferences.hasPendingChanges)
    }
}
