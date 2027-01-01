import XCTest
import CoreAudio
@testable import FastTranslate

final class CaptionWorkflowTests: XCTestCase {
    private func entry(_ text: String, translation: String = "", partial: Bool = false) -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(), original: text, translation: translation,
                     direction: .incoming, translationFailed: false, unconfirmed: partial ? true : nil)
    }

    func testClosedLidWarningRequiresSelectedBuiltInAndSilentMicrophone() {
        let builtIn = MicrophoneDevice(id: "built-in", name: "Mac", transport: kAudioDeviceTransportTypeBuiltIn)
        let external = MicrophoneDevice(id: "usb", name: "External", transport: kAudioDeviceTransportTypeUSB)
        let expected = "合盖时内置麦克风可能无声。打开屏幕、选外接麦克风或改用视频与媒体"
        for mode in [CaptionAudioMode.faceToFace, .onlineMeeting] {
            XCTAssertEqual(MicrophoneDevice.lidWarning(mode: mode, selected: builtIn) { true }, expected)
            XCTAssertEqual(MicrophoneDevice.lidWarning(mode: mode, selected: builtIn, rawDBFS: -100) { true }, expected)
            XCTAssertNil(MicrophoneDevice.lidWarning(mode: mode, selected: builtIn, rawDBFS: -52) { true })
            XCTAssertNil(MicrophoneDevice.lidWarning(mode: mode, selected: builtIn) { nil })
            XCTAssertNil(MicrophoneDevice.lidWarning(mode: mode, selected: builtIn) { false })
            XCTAssertNil(MicrophoneDevice.lidWarning(mode: mode, selected: external, rawDBFS: -100) { true })
            XCTAssertNil(MicrophoneDevice.lidWarning(mode: mode, selected: nil) { true })
        }
        XCTAssertNil(MicrophoneDevice.lidWarning(mode: .systemAudio, selected: builtIn) { true })
    }

    func testCaptureScopesAndLegacyModeNames() throws {
        XCTAssertEqual(CaptionAudioMode.allCases.filter(\.usesMicrophone), [.faceToFace, .onlineMeeting])
        XCTAssertEqual(CaptionAudioMode.allCases.filter(\.usesSystemAudio), [.onlineMeeting, .systemAudio])
        XCTAssertEqual(CaptionAudioMode(rawValue: "面对面交流"), .faceToFace)
        XCTAssertEqual(CaptionAudioMode(rawValue: "在线会议"), .onlineMeeting)
        for mode in CaptionAudioMode.allCases {
            XCTAssertEqual(try JSONDecoder().decode(CaptionAudioMode.self, from: JSONEncoder().encode(mode)), mode)
        }
    }

    func testCopyAndRecordLookupIncludeBothLanguagesAndMarkInterruptedSpeech() {
        let entries = [entry("Battery life", translation: "续航"), entry("Another", partial: true)]
        let record = CaptionRecord(id: UUID(), startedAt: Date(), endedAt: Date(), mode: .systemAudio,
                                   entries: entries, summary: "明天复测")
        XCTAssertEqual(CaptionRecord.copyText(entries), "Battery life\n续航\n\n〔未定稿〕Another")
        for sample in ["", " 视频与媒体 ", "baTTeRY", "续航", "复测"] {
            XCTAssertTrue(record.matches(sample))
        }
        XCTAssertFalse(record.matches("out of scope"))
    }

    @MainActor func testManualSaveDoesNotPersistBeforeActionOrDuplicateLateTranslations() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        var segment = entry("Hello")
        let start = Date()
        let id = store.begin(mode: .systemAudio, startedAt: start, autoSave: false)
        store.updateEntry(segment, recordID: id)
        store.finishCurrent(quality: CaptionQuality(online: true))
        XCTAssertTrue(store.records.isEmpty)
        XCTAssertNil(store.currentRecordID)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
        var record = CaptionRecord(id: id, startedAt: start, endedAt: nil, mode: .systemAudio,
                                   entries: [segment], summary: nil, quality: CaptionQuality(online: true))
        XCTAssertFalse(store.saveOnce(record))
        record.endedAt = Date()
        XCTAssertTrue(store.saveOnce(record))
        segment.translation = "你好"
        store.updateEntry(segment, recordID: id)
        XCTAssertTrue(store.saveOnce(record))
        let loaded = CaptionRecordStore(directory: folder)
        XCTAssertEqual(loaded.records.count, 1)
        XCTAssertEqual(loaded.records.first?.id, id)
        XCTAssertEqual(loaded.records.first?.mode, .systemAudio)
        XCTAssertEqual(loaded.records.first?.entries.first?.translation, "你好")
        XCTAssertEqual(loaded.records.first?.quality?.online, true)
        let another = store.begin(mode: .onlineMeeting, autoSave: false)
        store.updateEntry(entry("Skipped"), recordID: another)
        XCTAssertEqual(CaptionRecordStore(directory: folder).records.count, 1)
    }

    @MainActor func testManualSaveFailureCanBeRetriedWithoutFalseSuccess() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder)
        let store = CaptionRecordStore(directory: folder)
        let record = CaptionRecord(id: UUID(), startedAt: Date(), endedAt: Date(), mode: .onlineMeeting,
                                   entries: [entry("Saved once")], summary: nil)
        XCTAssertFalse(store.saveOnce(record))
        XCTAssertNotNil(store.storageErrors[record.id])
        XCTAssertTrue(store.records.isEmpty)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(store.saveOnce(record))
        XCTAssertNil(store.storageErrors[record.id])
        XCTAssertEqual(store.records.count, 1)
    }

    func testSessionActionLabelsKeepStartAndStopDistinct() {
        XCTAssertEqual(CaptionControlAction.start.title, "开始同传")
        XCTAssertEqual(CaptionControlAction.stop.title, "结束同传")
        XCTAssertNotEqual(CaptionControlAction.cancelStart.symbol, CaptionControlAction.stop.symbol)
        XCTAssertNotEqual(CaptionControlAction.finishing.title, CaptionControlAction.start.title)
    }
}
