import XCTest
@testable import FastTranslate

final class TestCredentialVault: CredentialVault {
    var items: [String: EndpointSecret] = [:]
    var reads = 0
    var denied = false
    var denyRemoval = false
    var mismatch = false
    var failRead = false
    let failure = CredentialFailure(message: "钥匙串不可用")

    func read(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret? {
        reads += 1
        if denied || failRead { throw failure }
        if mismatch { return EndpointSecret(endpoint: "https://invalid.example", key: "mismatch") }
        return items[purpose.rawValue + id]
    }

    func add(_ value: EndpointSecret, for purpose: CredentialPurpose, id: String) throws {
        if denied { throw failure }
        items[purpose.rawValue + id] = value
    }

    func remove(_ purpose: CredentialPurpose, id: String) throws {
        if denied || denyRemoval { throw failure }
        items[purpose.rawValue + id] = nil
    }
}

final class ServiceCredentialTests: XCTestCase {
    private let suite = "test.credentials." + UUID().uuidString
    private let oldHost = "https://first.example/v1"
    private let newHost = "https://second.example/v1"
    private let vault = TestCredentialVault()
    private lazy var prefs = UserDefaults(suiteName: suite)!
    private lazy var legacy = UserDefaults(suiteName: suite + ".legacy")!
    private var store: ServiceCredentials { ServiceCredentials(defaults: prefs, vault: vault, legacy: legacy) }

    override func tearDown() {
        prefs.removePersistentDomain(forName: suite)
        legacy.removePersistentDomain(forName: suite + ".legacy")
        super.tearDown()
    }

    func testMigratesBothSecretsCachesReadsAndRemovesPlaintext() throws {
        prefs.set(oldHost, forKey: "baseURL")
        prefs.set("fixture-a", forKey: "apiKey")
        prefs.set("wss://speech.example", forKey: "onlineCaptionEndpoint")
        prefs.set("fixture-b", forKey: "onlineCaptionAPIKey")
        let session = store
        session.migrate()
        XCTAssertNil(prefs.object(forKey: "apiKey"))
        XCTAssertNil(prefs.object(forKey: "onlineCaptionAPIKey"))
        XCTAssertEqual(vault.items.count, 2)
        XCTAssertEqual(vault.reads, 2)
        for _ in 0..<100 {
            XCTAssertEqual(session.snapshot(.compatible).key, "fixture-a")
            XCTAssertEqual(session.snapshot(.recognition).key, "fixture-b")
        }
        XCTAssertEqual(vault.reads, 2)
        let relaunched = store
        relaunched.migrate()
        XCTAssertEqual(relaunched.compatibleRoute.baseURL, oldHost)
        XCTAssertEqual(vault.reads, 2)
        XCTAssertEqual(relaunched.snapshot(.compatible).key, "fixture-a")
        XCTAssertEqual(relaunched.snapshot(.recognition).key, "fixture-b")
        XCTAssertEqual(vault.reads, 4)
    }

    func testDeniedAndUnverifiableMigrationCanRetryWithoutLosingPreferences() {
        prefs.set(oldHost, forKey: "baseURL")
        prefs.set("fixture", forKey: "apiKey")
        let session = store
        for failure in ["denied", "mismatch", "read"] {
            vault.denied = failure == "denied"
            vault.mismatch = failure == "mismatch"
            vault.failRead = failure == "read"
            session.migrate()
            XCTAssertNotNil(session.snapshot(.compatible).issue)
            XCTAssertTrue(session.snapshot(.compatible).key.isEmpty)
            XCTAssertEqual(prefs.string(forKey: "apiKey"), "fixture")
            XCTAssertEqual(prefs.string(forKey: "baseURL"), oldHost)
            XCTAssertTrue(vault.items.isEmpty)
        }
        vault.failRead = false
        session.migrate()
        XCTAssertNil(session.snapshot(.compatible).issue)
        XCTAssertEqual(session.snapshot(.compatible).key, "fixture")
        XCTAssertNil(prefs.object(forKey: "apiKey"))
    }

    func testChangingEndpointNeverReusesSavedSecretAndFailureKeepsOriginal() throws {
        let session = store
        try session.save(.compatible, endpoint: oldHost, model: "one", key: "first")
        vault.mismatch = true
        XCTAssertThrowsError(try session.save(.compatible, endpoint: newHost, model: "two", key: "second"))
        vault.mismatch = false
        XCTAssertEqual(store.snapshot(.compatible).key, "first")
        XCTAssertEqual(session.compatibleRoute.baseURL, oldHost)
        XCTAssertEqual(session.compatibleRoute.model, "one")
        XCTAssertEqual(vault.items.count, 1)
        prefs.set(newHost, forKey: "baseURL")
        XCTAssertTrue(session.snapshot(.compatible).key.isEmpty)
        XCTAssertTrue(store.snapshot(.compatible).key.isEmpty)
        try session.save(.compatible, endpoint: newHost, model: "two", key: "second")
        XCTAssertEqual(store.snapshot(.compatible).key, "second")
        XCTAssertEqual(vault.items.count, 1)
        try session.save(.compatible, endpoint: newHost, model: "two", key: "   ")
        XCTAssertTrue(vault.items.isEmpty)
        XCTAssertTrue(store.snapshot(.compatible).key.isEmpty)
    }

    func testLegacyImportCannotReplayAfterUpgradeDeletionOrAddressChange() throws {
        legacy.set(oldHost, forKey: "baseURL")
        legacy.set("old-key", forKey: "apiKey")
        legacy.set("old-model", forKey: "model")
        let session = store
        session.importLegacyDefaults()
        vault.denied = true
        session.migrate()
        XCTAssertNotNil(session.snapshot(.compatible).issue)
        XCTAssertNil(prefs.object(forKey: "apiKey"))
        vault.denied = false
        session.migrate()
        XCTAssertEqual(session.snapshot(.compatible).key, "old-key")
        try session.save(.compatible, endpoint: newHost, model: "new-model", key: "")
        let relaunched = store
        relaunched.importLegacyDefaults()
        relaunched.migrate()
        XCTAssertEqual(relaunched.compatibleRoute.baseURL, newHost)
        XCTAssertTrue(relaunched.snapshot(.compatible).key.isEmpty)
        XCTAssertTrue(vault.items.isEmpty)
    }

    func testLegacyDomainCannotReplaceExistingAddressWithoutAKey() throws {
        prefs.set(newHost, forKey: "baseURL")
        legacy.set(oldHost, forKey: "baseURL")
        legacy.set("old-key", forKey: "apiKey")
        let session = store
        session.importLegacyDefaults()
        session.migrate()
        XCTAssertEqual(session.compatibleRoute.baseURL, newHost)
        XCTAssertTrue(session.snapshot(.compatible).key.isEmpty)
        XCTAssertTrue(vault.items.isEmpty)
    }

    func testConcurrentReadsSeeOnlyMatchingServiceAndCredential() throws {
        let session = store
        try session.save(.compatible, endpoint: oldHost, model: "one", key: "first")
        DispatchQueue.concurrentPerform(iterations: 60) { index in
            if index % 5 == 0 {
                let first = index % 10 == 0
                do {
                    try session.save(.compatible, endpoint: first ? oldHost : newHost, model: first ? "one" : "two", key: first ? "first" : "second")
                } catch { XCTFail("Unexpected credential error") }
            }
            let value = session.snapshot(.compatible)
            XCTAssertEqual(value.key, value.endpoint == oldHost ? "first" : "second")
            XCTAssertEqual(value.model, value.endpoint == oldHost ? "one" : "two")
        }
        XCTAssertEqual(vault.items.count, 1)
    }

    func testCleanupFailureAfterRotationDoesNotExposeRetiredCredential() throws {
        let session = store
        try session.save(.compatible, endpoint: oldHost, model: "one", key: "first")
        vault.denyRemoval = true
        XCTAssertThrowsError(try session.save(.compatible, endpoint: newHost, model: "two", key: "second"))
        XCTAssertEqual(vault.items.count, 2)
        let blocked = session.snapshot(.compatible)
        XCTAssertEqual(blocked.endpoint, newHost)
        XCTAssertTrue(blocked.key.isEmpty)
        XCTAssertNotNil(blocked.issue)
        let api = CompatibleAPI(baseURL: blocked.endpoint, model: blocked.model, apiKey: blocked.key, credentialIssue: blocked.issue)
        XCTAssertThrowsError(try api.request(path: "models")) { XCTAssertTrue($0 is CredentialFailure) }
        vault.denyRemoval = false
        let relaunched = store
        relaunched.migrate()
        XCTAssertEqual(relaunched.snapshot(.compatible).key, "second")
        XCTAssertEqual(vault.items.count, 1)
        XCTAssertNil(prefs.object(forKey: CredentialPurpose.compatible.cleanupKey))
    }

    func testDeniedRelaunchCachesFailureButCanRetryWithoutReenteringKey() throws {
        try store.save(.compatible, endpoint: oldHost, model: "one", key: "first")
        let session = store
        vault.failRead = true
        let first = session.snapshot(.compatible)
        XCTAssertNotNil(first.issue)
        XCTAssertTrue(first.key.isEmpty)
        let reads = vault.reads
        for _ in 0..<30 { XCTAssertTrue(session.snapshot(.compatible).key.isEmpty) }
        XCTAssertEqual(reads, vault.reads)
        vault.failRead = false
        session.migrate()
        XCTAssertNil(session.snapshot(.compatible).issue)
        XCTAssertEqual(session.snapshot(.compatible).key, "first")
        XCTAssertEqual(vault.items.count, 1)
    }

    @MainActor func testCustomRecognitionFailureAndRetryAreVisible() async throws {
        prefs.set("wss://speech.example", forKey: "onlineCaptionEndpoint")
        prefs.set("fixture", forKey: "onlineCaptionAPIKey")
        vault.denied = true
        let settings = OnlineCaptionPreferences(defaults: prefs, fallback: .custom, credentials: store)
        XCTAssertTrue(settings.needsUnlock)
        await settings.unlock()
        XCTAssertNotNil(settings.credentialIssue)
        XCTAssertTrue(settings.apiKey.isEmpty)
        vault.denied = false
        await settings.retryCredential()
        XCTAssertNil(settings.credentialIssue)
        XCTAssertEqual(settings.apiKey, "fixture")
        XCTAssertNil(prefs.object(forKey: "onlineCaptionAPIKey"))
    }
}
