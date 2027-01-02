import XCTest
import CryptoKit
@testable import FastTranslate

final class UpdateTests: XCTestCase {
    private let digest = String(repeating: "a", count: 64)

    private func manifest(_ tag: String = "v1.3.1-beta.1", version: String = "1.3.1",
                          size: Int = 27, hash: String? = nil) -> UpdateManifest {
        .init(schema: 1, version: version, tag: tag, packages: .init(mac: .init(size: size, sha256: hash ?? digest)))
    }

    func testStrictNumericOrderingAndReleaseNames() throws {
        let installed = try XCTUnwrap(UpdateVersion("1.3.0"))
        XCTAssertLessThan(try XCTUnwrap(UpdateVersion("1.2.99")), installed)
        XCTAssertGreaterThan(try XCTUnwrap(UpdateVersion("1.10.0")), installed)
        for bad in ["1.03.1", "1.3", "1.3.1.", "1.3.1\n", "1.3.0-rc", "1.3.-1", "1.3.+1"] {
            XCTAssertNil(UpdateVersion(bad))
        }
        for tag in ["v1.4.0", "v1.3.1-beta.0", "v1.3.1-beta.02", "v1.3.1/x", "https://example.org", "v1.3.1-beta.1\n"] {
            XCTAssertFalse(manifest(tag).isValid)
        }
        XCTAssertTrue(manifest("v1.3.1").isValid)
        XCTAssertTrue(manifest().isValid)
        XCTAssertFalse(manifest(size: 0).isValid)
        XCTAssertFalse(manifest(size: UpdateManifest.maxPackage + 1).isValid)
        XCTAssertFalse(manifest(hash: String(repeating: "g", count: 64)).isValid)
        XCTAssertEqual(manifest().downloads.map(\.host), ["github.com", "gitee.com"])
        XCTAssertEqual(manifest().fileName, "FastTranslate-macOS-1.3.1-arm64.dmg")
    }

    func testUnverifiedEnvelopesAreRejected() throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "payload": Data("{}".utf8).base64EncodedString(),
            "signature": Data(repeating: 0, count: 384).base64EncodedString()
        ])
        XCTAssertThrowsError(try UpdateManifest.newer(body, than: "1.3.0"))
        XCTAssertThrowsError(try UpdateManifest.newer(Data(count: UpdateManifest.maxEnvelope + 1), than: "1.3.0"))
    }

    func testSignedFeedAndPackageWhenReleaseFixturesAreProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["FASTTRANSLATE_UPDATE_FIXTURES"] else {
            throw XCTSkip("Local release fixtures not configured / 未指定本地发行验证样本")
        }
        let folder = URL(fileURLWithPath: path)
        let current = try Data(contentsOf: folder.appendingPathComponent("feed.json"))
        let next = try Data(contentsOf: folder.appendingPathComponent("future.json"))
        let file = try Data(contentsOf: folder.appendingPathComponent("fixture.txt"))
        XCTAssertNil(try UpdateManifest.newer(current, than: "1.3.0"))
        XCTAssertNil(try UpdateManifest.newer(current, than: "1.3.2"))
        let release = try XCTUnwrap(UpdateManifest.newer(next, than: "1.3.0"))
        XCTAssertEqual(release.version, "1.3.1")
        XCTAssertTrue(release.packages.mac.matches(bytes: file.count, hash: SHA256.hash(data: file)))
        XCTAssertFalse(release.packages.mac.matches(bytes: file.count + 1, hash: SHA256.hash(data: file)))
        XCTAssertFalse(release.packages.mac.matches(bytes: file.count, hash: SHA256.hash(data: Data(count: file.count))))
        let original = try JSONDecoder().decode([String: String].self, from: next)
        for field in ["payload", "signature"] {
            var envelope = original
            var bytes = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(envelope[field])))
            bytes[0] ^= 1
            envelope[field] = bytes.base64EncodedString()
            XCTAssertThrowsError(try UpdateManifest.newer(JSONEncoder().encode(envelope), than: "1.3.0"))
        }
    }

    func testSchedulePersistsFailedChecksAndHonorsOptOut() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let schedule = UpdateSchedule(defaults: defaults)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(schedule.automatic)
        XCTAssertTrue(schedule.begin(manual: false, now: now))
        let relaunch = UpdateSchedule(defaults: defaults)
        XCTAssertFalse(relaunch.begin(manual: false, now: now.addingTimeInterval(86399)))
        XCTAssertTrue(relaunch.begin(manual: true, now: now.addingTimeInterval(86399)))
        XCTAssertTrue(relaunch.begin(manual: false, now: now.addingTimeInterval(86400)))
        XCTAssertNil(relaunch.reserveEvent(manual: true, now: now, version: "1.3.0"))
        XCTAssertEqual(relaunch.reserveEvent(manual: false, now: now, version: "1.3.0"), .first)
        XCTAssertNil(schedule.reserveEvent(manual: false, now: now, version: "1.3.0"))
        schedule.reported(version: "1.3.0")
        XCTAssertEqual(schedule.reserveEvent(manual: false, now: now.addingTimeInterval(86400), version: "1.3.0"), .active)
        XCTAssertEqual(schedule.reserveEvent(manual: false, now: now.addingTimeInterval(172800), version: "1.3.1"), .upgrade)
        schedule.automatic = false
        let later = now.addingTimeInterval(259200)
        XCTAssertFalse(relaunch.begin(manual: false, now: later))
        XCTAssertTrue(relaunch.begin(manual: true, now: later))
        XCTAssertNil(relaunch.reserveEvent(manual: false, now: later, version: "1.3.1"))
    }

    func testIsolatedTransportAndMinimalStatistics() throws {
        let config = UpdateTransport.configuration(package: false)
        XCTAssertNil(config.urlCache)
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertNil(config.urlCredentialStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
        XCTAssertEqual(config.timeoutIntervalForResource, 10)
        for value in ["http://github.com/file", "https://github.com.example.org", "https://user@gitee.com", "https://github.com:8000"] {
            XCTAssertFalse(UpdateTransport.allowedAsset(try XCTUnwrap(URL(string: value))))
        }
        XCTAssertTrue(UpdateTransport.allowedAsset(try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com/file"))))
        let request = try UpdateTransport.countRequest(.first, version: "1.3.0")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://translate.maker3dtech.com/api/v1/count")
        let body = try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ["platform": "mac", "event": "first", "version": "1.3.0"])
    }

    @MainActor func testWorkerTestsAndCommandLineNeverScheduleChecks() {
        let id = "com.local.fasttranslate"
        XCTAssertTrue(AppUpdates.interactive(bundleID: id, arguments: ["app"], environment: [:]))
        for arg in ["--version", "--whisper-metal-worker", "--start-captions", "--store-bailian-key", "--settings"] {
            XCTAssertFalse(AppUpdates.interactive(bundleID: id, arguments: ["app", arg], environment: [:]))
        }
        XCTAssertFalse(AppUpdates.interactive(bundleID: id, arguments: ["app"], environment: ["XCTestBundlePath": "test"]))
        XCTAssertFalse(AppUpdates.interactive(bundleID: id, arguments: ["app"], environment: ["FASTTRANSLATE_SMOKE_TEST": "1"]))
        XCTAssertFalse(AppUpdates.interactive(bundleID: nil, arguments: ["app"], environment: [:]))
    }
}
