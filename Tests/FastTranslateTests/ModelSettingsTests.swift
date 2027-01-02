import XCTest
@testable import FastTranslate

final class ModelSettingsTests: XCTestCase {
    private let suite = "test.models." + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private let vault = TestCredentialVault()
    private var store: ServiceCredentials { ServiceCredentials(defaults: defaults, vault: vault) }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testNewInstallUsesBailianAndUpgradeNeverChangesRoutes() {
        XCTAssertTrue(Config.applyFirstRunDefaults(to: defaults, previouslyImported: false))
        XCTAssertEqual(defaults.string(forKey: "captionRecognitionSource"), "online")
        XCTAssertEqual(defaults.string(forKey: "translationService"), "qwen-mt-flash")
        XCTAssertEqual(defaults.string(forKey: "dialogueProvider"), "bailian")
        XCTAssertEqual(defaults.string(forKey: "triggerMode"), TriggerMode.icon.rawValue)
        XCTAssertFalse(defaults.bool(forKey: "captionAutoSave"))
        XCTAssertFalse(Config.applyFirstRunDefaults(to: defaults, previouslyImported: false))

        defaults.removePersistentDomain(forName: suite)
        XCTAssertFalse(Config.applyFirstRunDefaults(to: defaults, previouslyImported: true))
        for existing in ["baseURL", "legacyCredentialImportPending", "triggerMode", "captionModelID",
                         "credential.compatible.reference", "onlineCaptionEndpoint", "captionRecognitionSource"] {
            defaults.set("existing", forKey: existing)
            XCTAssertFalse(Config.applyFirstRunDefaults(to: defaults, previouslyImported: false))
            XCTAssertNil(defaults.object(forKey: "translationService"))
            XCTAssertEqual(defaults.string(forKey: existing), "existing")
            defaults.removeObject(forKey: existing)
        }
    }

    func testIndependentProfilesRequireExplicitActivationAndStaySealed() throws {
        let service = store
        try service.save(.compatible, endpoint: "https://old.example/v1", model: "old", key: "first-key")
        for profile in [TextProvider.deepSeek, .siliconFlow] {
            let url = try XCTUnwrap(profile.endpoint)
            try service.save(profile.purpose, endpoint: url, model: profile.suggestedModel, key: profile.rawValue + "-key")
            XCTAssertThrowsError(try service.save(profile.purpose, endpoint: "https://elsewhere.example", model: "x", key: "wrong"))
        }
        let before = vault.reads
        XCTAssertEqual(service.compatibleRoute.baseURL, "https://old.example/v1")
        XCTAssertTrue(service.textSettings(.siliconFlow).hasKey)
        XCTAssertEqual(before, vault.reads)
        XCTAssertEqual(vault.items.count, 3)
        for provider in [TextProvider.siliconFlow, .deepSeek, .custom] {
            let saved = service.textSettings(provider)
            let expected = provider == .custom ? "first-key" : provider.rawValue + "-key"
            XCTAssertThrowsError(try service.activate(provider, matching: CompatibleAPI(baseURL: saved.endpoint, model: saved.model, apiKey: "foreign")))
            try service.activate(provider, matching: CompatibleAPI(baseURL: saved.endpoint, model: saved.model, apiKey: expected))
            let restarted = store
            XCTAssertEqual(restarted.textProvider, provider)
            XCTAssertEqual(restarted.compatibleRoute.baseURL, saved.endpoint)
            XCTAssertEqual(restarted.snapshot(provider.purpose).key, expected)
            XCTAssertNil(defaults.object(forKey: provider.purpose.legacyKey))
            XCTAssertFalse(String(describing: defaults.persistentDomain(forName: suite)).contains(expected))
        }
    }

    @MainActor
    func testDraftUnlockAddressChangeAndRemovalAreScoped() async throws {
        let service = store
        let draft = TextServiceDraft(service)
        draft.endpoint = "https://test.example/v1"
        draft.key = "custom-key"
        draft.model = "fixture"
        await draft.save()
        XCTAssertFalse(draft.changed)
        draft.endpoint = "https://another.example/v1"
        XCTAssertTrue(draft.key.isEmpty)
        draft.endpoint = "https://test.example/v1"
        XCTAssertEqual(draft.key, "custom-key")
        draft.select(.siliconFlow)
        XCTAssertTrue(draft.key.isEmpty)
        XCTAssertEqual(draft.model, "deepseek-ai/DeepSeek-V4-Flash")
        draft.key = "silicon-key"
        await draft.save()
        XCTAssertEqual(service.textProvider, .custom)
        draft.activate()
        XCTAssertEqual(service.textProvider, .siliconFlow)
        draft.select(.custom)
        XCTAssertTrue(draft.locked)
        XCTAssertTrue(draft.key.isEmpty)
        vault.denied = true
        await draft.unlock()
        XCTAssertTrue(draft.failed)
        XCTAssertTrue(draft.locked)
        vault.denied = false
        await draft.unlock()
        XCTAssertFalse(draft.locked)
        XCTAssertEqual(draft.key, "custom-key")
        await draft.save(removingKey: true)
        XCTAssertFalse(service.textSettings(.custom).hasKey)
        XCTAssertEqual(service.snapshot(.siliconFlow).key, "silicon-key")
    }

    func testSwitchingAccountsAtSameEndpointInvalidatesPendingRequests() throws {
        let endpoint = try XCTUnwrap(TextProvider.deepSeek.endpoint)
        let model = TextProvider.deepSeek.suggestedModel
        var first = TranslationDestination(service: .compatible, workspace: "", baseURL: endpoint, model: model)
        first.textProvider = .custom
        var second = first
        second.textProvider = .deepSeek
        XCTAssertNotEqual(first.id, second.id)
        let original = TranslationDestination.dialogue(for: first, provider: .compatible)
        XCTAssertThrowsError(try original.checkDialogue(against: .dialogue(for: second, provider: .compatible)))
        let session = store
        try session.save(.compatible, endpoint: endpoint, model: model, key: "original")
        try session.save(.deepSeek, endpoint: endpoint, model: model, key: "second")
        try session.activate(.deepSeek, matching: CompatibleAPI(baseURL: endpoint, model: model, apiKey: "second"))
        XCTAssertThrowsError(try session.activeTextSnapshot(for: .custom))
        XCTAssertEqual(try session.activeTextSnapshot(for: .deepSeek).key, "second")
    }

    func testDisabledThinkingIsScopedToKnownEndpointsAndModels() throws {
        for provider in TextProvider.allCases {
            let model = provider == .custom ? "deepseek-flash" : provider.suggestedModel
            let endpoint = provider.endpoint ?? "https://api.deepseek.com.example/v1"
            let api = CompatibleAPI(baseURL: endpoint, model: model, apiKey: "fixture")
            let urlRequest = try api.request(path: "chat/completions")
            if provider != .custom { XCTAssertEqual(urlRequest.url?.absoluteString, endpoint) }
            let request = try TranslatorService.chatPayload(urlRequest, messages: [], model: model,
                                                             stream: true, preferNonThinking: true, bailian: false)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(json["stream"] as? Bool, true)
            XCTAssertEqual(json["model"] as? String, model)
            XCTAssertEqual(json["enable_thinking"] as? Bool, provider == .siliconFlow ? false : nil)
            XCTAssertEqual((json["thinking"] as? [String: String])?["type"], provider == .deepSeek ? "disabled" : nil)
        }
    }

    func testCostFollowsEffectivePlanAndIgnoresInactiveCustomASR() {
        XCTAssertEqual(TranslationPlan.current(source: .local, asr: .custom, text: .compatible), .hybrid)
        XCTAssertEqual(TranslationPlan.current(source: .online, asr: .bailian, text: .qwenFlash), .cloud)
        XCTAssertEqual(TranslationPlan.current(source: .online, asr: .custom, text: .qwenFlash), .custom)
        let hybrid = EstimateScope(source: .local, asr: .custom, text: .qwenPlus)
        XCTAssertTrue(hybrid.local)
        XCTAssertFalse(hybrid.referenceOnly)
        XCTAssertEqual(hybrid.model, .plus)
        XCTAssertTrue(EstimateScope(source: .online, asr: .custom, text: .qwenFlash).referenceOnly)
        XCTAssertTrue(EstimateScope(source: .local, asr: .bailian, text: .compatible).referenceOnly)
        XCTAssertFalse(EstimateScope(source: .online, asr: .bailian, text: .qwenFlash).referenceOnly)
    }
}
