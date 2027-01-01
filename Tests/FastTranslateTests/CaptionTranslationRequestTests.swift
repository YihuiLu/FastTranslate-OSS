import XCTest
@testable import FastTranslate

final class CaptionTranslationRequestTests: XCTestCase {
    private func line() -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(), original: "Example", translation: "",
                     direction: .incoming, translationFailed: false)
    }

    @MainActor func testHistoryCannotRaceLiveOrBeOverwrittenByLateFailure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .systemAudio)
        let row = line()
        store.updateEntry(row, recordID: id)
        XCTAssertNil(store.beginTranslation(row, in: id, fromHistory: true))
        let live = try XCTUnwrap(store.beginTranslation(row, in: id, fromHistory: false))
        store.finishCurrent(quality: CaptionQuality(online: true))
        XCTAssertTrue(store.hasUnfinishedTranslations)
        XCTAssertNil(store.beginTranslation(row, in: id, fromHistory: true))
        store.cancelTranslation(live)
        let retry = try XCTUnwrap(store.beginTranslation(row, in: id, fromHistory: true))
        store.cancelTranslation(live)
        XCTAssertTrue(store.isTranslating(row.id, in: id))
        var failure = row
        failure.translationFailed = true
        XCTAssertFalse(store.finishTranslation(live, with: failure))
        var result = row
        result.translation = "例子"
        XCTAssertTrue(store.finishTranslation(retry, with: result))
        XCTAssertFalse(store.finishTranslation(live, with: failure))
        XCTAssertFalse(store.finishTranslation(retry, with: failure))
        XCTAssertNil(store.beginTranslation(row, in: id, fromHistory: true))
        XCTAssertFalse(store.hasUnfinishedTranslations)
        XCTAssertEqual(CaptionRecordStore(directory: folder).records.first?.entries.first?.translation, "例子")
    }

    @MainActor func testRestartAndDeletionDoNotRetainStaleRequests() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .onlineMeeting)
        let row = line()
        store.updateEntry(row, recordID: id)
        let live = try XCTUnwrap(store.beginTranslation(row, in: id, fromHistory: false))
        let wrong = line()
        XCTAssertFalse(store.finishTranslation(live, with: wrong))
        store.finishCurrent(quality: CaptionQuality(online: true))
        let afterRestart = CaptionRecordStore(directory: folder)
        let saved = try XCTUnwrap(afterRestart.records.first?.entries.first)
        XCTAssertNotNil(afterRestart.beginTranslation(saved, in: id, fromHistory: true))
        store.delete(try XCTUnwrap(store.records.first))
        XCTAssertFalse(store.finishTranslation(live, with: row))
        XCTAssertFalse(store.hasUnfinishedTranslations)
        XCTAssertTrue(CaptionRecordStore(directory: folder).records.isEmpty)
    }

    @MainActor func testPendingRequestDoesNotPersistAnUnsavedSession() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .systemAudio, autoSave: false)
        let row = line()
        let request = try XCTUnwrap(store.beginTranslation(row, in: id, fromHistory: false))
        XCTAssertFalse(store.isTranslating(row.id, in: UUID()))
        XCTAssertTrue(store.finishTranslation(request, with: row))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
