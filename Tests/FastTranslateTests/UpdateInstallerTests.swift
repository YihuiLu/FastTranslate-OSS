import XCTest
import CryptoKit
@testable import FastTranslate

final class UpdateInstallerTests: XCTestCase {
    func testBetaPromotionAndNumericOrdering() throws {
        let stable = try XCTUnwrap(UpdateVersion("1.3.1"))
        let beta1 = try XCTUnwrap(UpdateVersion("1.3.1", tag: "v1.3.1-beta.1"))
        let beta2 = try XCTUnwrap(UpdateVersion("1.3.1", tag: "v1.3.1-beta.2"))
        let beta10 = try XCTUnwrap(UpdateVersion("1.3.1", tag: "v1.3.1-beta.10"))
        XCTAssertLessThan(beta1, beta2)
        XCTAssertLessThan(beta2, beta10)
        XCTAssertLessThan(beta10, stable)
        XCTAssertEqual(stable, UpdateVersion("1.3.1", tag: "v1.3.1"))
        XCTAssertLessThan(try XCTUnwrap(UpdateVersion("1.3.0")), beta1)
        XCTAssertLessThan(stable, try XCTUnwrap(UpdateVersion("1.3.2", tag: "v1.3.2-beta.1")))
        for tag in ["v1.3.2", "v1.3.1-beta.01", "v1.3.1-beta.0", "v1.3.1-beta.1000000000",
                    "v1.3.1-beta.+2", "v1.3.1-beta.2\n", "v1.3.1-beta.2/../x", "1.3.1"] {
            XCTAssertNil(UpdateVersion("1.3.1", tag: tag))
        }
    }

    func testNotesLimitAndReminderScope() throws {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let now = Date()
        let first = "v1.3.1-beta.1", second = "v1.3.1-beta.2", stable = "v1.3.1"
        let schedule = UpdateSchedule(defaults: prefs)
        schedule.deferUpdate(first, now: now)
        XCTAssertFalse(schedule.shouldNotify(first, now: now.addingTimeInterval(86399)))
        XCTAssertTrue(schedule.shouldNotify(first, now: now.addingTimeInterval(86400)))
        XCTAssertTrue(schedule.shouldNotify(second, now: now))
        schedule.skip(second)
        XCTAssertFalse(UpdateSchedule(defaults: prefs).shouldNotify(second, now: now.addingTimeInterval(999_999)))
        XCTAssertTrue(schedule.shouldNotify(stable, now: now))
        schedule.automatic = false
        XCTAssertFalse(schedule.shouldNotify(stable, now: now))
        XCTAssertTrue(schedule.begin(manual: true, now: now))
        var release = UpdateManifest(schema: 1, version: "1.3.1", tag: first,
                                     packages: .init(mac: .init(size: 123, sha256: String(repeating: "c", count: 64))))
        release.notes = String(repeating: "译", count: 800)
        XCTAssertTrue(release.isValid)
        release.notes?.append("文")
        XCTAssertFalse(release.isValid)
    }

    @MainActor func testUnprotectedDraftBlocksRestart() throws {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let key = SymmetricKey(size: .bits256)
        let model = ManualDraft(store: .init(directory: directory) { _, _ in key }, defaults: prefs)
        XCTAssertTrue(model.canRestartForUpdate)
        model.edit("keep me")
        XCTAssertFalse(model.canRestartForUpdate)
        model.setEnabled(false)
        model.flush()
        XCTAssertFalse(model.canRestartForUpdate)
    }

    func testInstallerRejectsAlternateTargetsAndSystemVolumes() throws {
        for path in ["/Volumes/Example/FastTranslate.app", "/Applications/Other.app",
                     "/private/var/folders/AppTranslocation/XYZ/FastTranslate.app"] {
            XCTAssertFalse(UpdateInstaller.canReplace(URL(fileURLWithPath: path)))
        }
    }

    private func version(_ app: URL) throws -> String {
        let task = Process()
        let output = Pipe()
        task.executableURL = app.appendingPathComponent("Contents/MacOS/FastTranslate")
        task.arguments = ["--version"]
        task.standardOutput = output
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw UpdateInstallError.launch }
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    private func fixtures() throws -> (URL, URL, URL, UpdateManifest) {
        guard let path = ProcessInfo.processInfo.environment["FASTTRANSLATE_UPGRADE_FIXTURES"] else {
            throw XCTSkip("Signed upgrade packages not provided / 未指定已签名升级包")
        }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let data = try Data(contentsOf: root.appendingPathComponent("feed.json"))
        let release = try XCTUnwrap(UpdateManifest.newer(data, than: "1.3.0", installedTag: "v1.3.0-beta.1"))
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: scratch) }
        return (root, scratch, scratch.appendingPathComponent("FastTranslate.app"), release)
    }

    func testCustomUpgradeAndRollback() throws {
        let (root, scratch, app, release) = try fixtures()
        let files = FileManager.default
        let candidate = root.appendingPathComponent("new.app").resolvingSymlinksInPath()
        try files.copyItem(at: root.appendingPathComponent("old.app").resolvingSymlinksInPath(), to: app)
        let previous = try version(app)
        XCTAssertTrue(previous.contains("FastTranslate 1.3.0 "))
        guard files.fileExists(atPath: app.appendingPathComponent("Contents/Resources/QwenRuntime").path) else {
            XCTFail("Expected a custom bundle / 需要包含运行时的定制版")
            return
        }
        XCTAssertThrowsError(try UpdateInstaller.prepare(app: app, release: release,
                                                        publicImage: scratch.appendingPathComponent("unknown.dmg")))
        XCTAssertThrowsError(try UpdateInstaller.prepare(app: app, release: release, publicImage: nil,
                                                        local: scratch.appendingPathComponent("missing.app")))
        let rollback = try UpdateInstaller.prepare(app: app, release: release, publicImage: nil, local: candidate)
        var exchanged = false
        XCTAssertThrowsError(try rollback.activate(app: app) { path in
            XCTAssertTrue(try version(path).contains("FastTranslate \(release.version) "))
            exchanged = true
            throw UpdateInstallError.launch
        })
        XCTAssertTrue(exchanged)
        XCTAssertEqual(try version(app), previous)
        rollback.discard(app: app)
        let upgrade = try UpdateInstaller.prepare(app: app, release: release, publicImage: nil, local: candidate)
        try upgrade.activate(app: app) { path in
            XCTAssertTrue(try version(path).contains("FastTranslate \(release.version) "))
            XCTAssertTrue(files.isExecutableFile(atPath: path.appendingPathComponent(
                "Contents/Resources/QwenRuntime/bin/python3.13").path))
        }
        XCTAssertThrowsError(try UpdateInstaller.prepare(app: app, release: release, publicImage: nil, local: candidate))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: scratch.path), ["FastTranslate.app"])
    }

    func testPublicUpgradeAndPackageIsolation() throws {
        let (root, _, app, release) = try fixtures()
        let files = FileManager.default
        let source = root.appendingPathComponent("public-old.app").resolvingSymlinksInPath()
        guard files.fileExists(atPath: source.path) else { throw XCTSkip("Public fixture missing / 未提供公开版样本") }
        try files.copyItem(at: source, to: app)
        let image = root.appendingPathComponent("public.dmg").resolvingSymlinksInPath()
        XCTAssertTrue(try version(app).contains("FastTranslate 1.3.0 "))
        XCTAssertThrowsError(try UpdateInstaller.prepare(app: app, release: release,
                                                        publicImage: nil, local: root.appendingPathComponent("new.app")))
        let upgrade = try UpdateInstaller.prepare(app: app, release: release, publicImage: image)
        try upgrade.activate(app: app) { path in
            XCTAssertTrue(try version(path).contains("FastTranslate \(release.version) "))
            XCTAssertFalse(files.fileExists(atPath: path.appendingPathComponent("Contents/Resources/QwenRuntime").path))
        }
    }
}
