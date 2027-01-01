import XCTest
@testable import FastTranslate

final class CaptionLongMeetingTests: XCTestCase {
    private func entry(_ index: Int) -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + index * 3)),
                     original: "Meeting sample number \(index).", translation: "", direction: .incoming,
                     translationFailed: false)
    }

    @MainActor func testLongTranscriptRoundTrip() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .onlineMeeting, autoSave: true)
        let segments = Int(ProcessInfo.processInfo.environment["FT_CAPTION_SEGMENTS"] ?? "") ?? 2_400
        let start = ProcessInfo.processInfo.systemUptime
        for index in 0..<segments {
            var item = entry(index)
            store.updateEntry(item, recordID: id)
            item.translation = "会议样例 \(index)。"
            store.updateEntry(item, recordID: id)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print("Caption updates / 字幕更新", segments * 2, "seconds / 秒", elapsed)
        XCTAssertNil(store.storageErrors[id])
        let active = try XCTUnwrap(CaptionRecordStore(directory: folder).records.first)
        XCTAssertNil(active.endedAt)
        XCTAssertEqual(active.entries.count, segments)
        XCTAssertEqual(active.entries, store.records.first?.entries)

        store.finishCurrent(quality: CaptionQuality(online: true))
        let loaded = CaptionRecordStore(directory: folder)
        let record = try XCTUnwrap(loaded.records.first)
        XCTAssertEqual(loaded.records.count, 1)
        XCTAssertNotNil(record.endedAt)
        XCTAssertEqual(record.quality?.online, true)
        XCTAssertEqual(record.entries, active.entries)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [id.uuidString + ".json"])
        for text in [CaptionRecord.copyText(record.entries), loaded.markdown(for: record)] {
            XCTAssertTrue(text.contains("Meeting sample number 0."))
            XCTAssertTrue(text.contains("会议样例 \(segments - 1)。"))
        }
    }
}

extension CaptionLongMeetingTests {
    @MainActor func testInterruptedJournalReplaysOutOfOrderTranslationsOnceAndSurvivesTornTail() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .faceToFace)
        let journal = folder.appendingPathComponent(id.uuidString + ".jsonl")
        var first = entry(0), second = entry(1)
        store.updateEntry(first, recordID: id)
        store.updateEntry(second, recordID: id)
        second.translation = "第二条\n换行"
        store.updateEntry(second, recordID: id)
        first.translation = "第一条"
        store.updateEntry(first, recordID: id)
        let valid = try Data(contentsOf: journal)
        try (valid + Data("{\"id\":".utf8)).write(to: journal)
        let recovered = CaptionRecordStore(directory: folder)
        XCTAssertNil(recovered.currentRecordID)
        XCTAssertNotNil(recovered.storageErrors[id])
        let record = try XCTUnwrap(recovered.records.first)
        XCTAssertEqual(record.entries, [first, second])
        XCTAssertTrue(recovered.markdown(for: record).contains("中断"))
        second.translation = "补译"
        recovered.updateEntry(second, recordID: id)
        XCTAssertNil(recovered.storageErrors[id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: journal.path))
        try valid.write(to: journal)
        let reloaded = CaptionRecordStore(directory: folder)
        XCTAssertEqual(reloaded.records.count, 1)
        XCTAssertEqual(reloaded.records.first?.entries, [first, second])
        reloaded.delete(record)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @MainActor func testJournalRepairIncludesRowsThatCouldNotBeSaved() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .onlineMeeting)
        let journal = folder.appendingPathComponent(id.uuidString + ".jsonl")
        let entries = [entry(0), entry(1), entry(2)]
        store.updateEntry(entries[0], recordID: id)
        try FileManager.default.removeItem(at: journal)
        try FileManager.default.createDirectory(at: journal, withIntermediateDirectories: false)
        store.updateEntry(entries[1], recordID: id)
        XCTAssertNotNil(store.storageErrors[id])
        try FileManager.default.removeItem(at: journal)
        store.updateEntry(entries[2], recordID: id)
        XCTAssertNil(store.storageErrors[id])
        let reloaded = CaptionRecordStore(directory: folder)
        XCTAssertEqual(reloaded.records.first?.entries, entries)
        reloaded.delete(try XCTUnwrap(reloaded.records.first))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    func testLiveListKeepsEarlierRowsWhileReadingAndShowsEverythingWhenStopped() {
        let count = 20_000
        let window = CaptionVisibleEntries.window(count: count, running: true, firstLoaded: nil)
        XCTAssertEqual(window.count, CaptionVisibleEntries.livePageSize)
        XCTAssertEqual(window.last, count - 1)
        let earlier = window.lowerBound - CaptionVisibleEntries.livePageSize
        let pinned = CaptionVisibleEntries.window(count: count + 30, running: true, firstLoaded: earlier)
        XCTAssertEqual(pinned.first, earlier)
        XCTAssertEqual(pinned.last, count + 29)
        XCTAssertEqual(CaptionVisibleEntries.window(count: 3, running: true, firstLoaded: earlier), 0..<3)
        XCTAssertEqual(CaptionVisibleEntries.window(count: count, running: false, firstLoaded: earlier), 0..<count)
    }
}
