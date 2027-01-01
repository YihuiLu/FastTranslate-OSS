import XCTest
@testable import FastTranslate

final class MeetingSummaryTests: XCTestCase {
    private func entry(_ text: String, draft: Bool = false, failed: Bool = false) -> CaptionEntry {
        CaptionEntry(id: UUID(), createdAt: Date(), original: text, translation: failed ? "invalid" : "译文", direction: .incoming, translationFailed: failed, unconfirmed: draft)
    }

    func testLongMeetingUsesEveryFinalInOrderAndExcludesDrafts() async throws {
        var entries = (0..<1651).map { entry("turn[\($0)] " + String(repeating: "内容", count: 21)) }
        entries.insert(entry("should-be-private", draft: true), at: 7)
        let parts = MeetingSummary.sections(entries)
        XCTAssertGreaterThan(parts.joined().count, 60000)
        XCTAssertTrue(parts.allSatisfy { $0.count <= MeetingSummary.limit })
        XCTAssertFalse(parts.joined().contains("should-be-private"))
        let sent = parts.flatMap { $0.matches(of: #/turn\[([0-9]+)\]/#).map { Int($0.1)! } }
        XCTAssertEqual(sent, Array(0..<1651))
        var requests = [String]()
        let result = try await MeetingSummary.generate(sections: parts, progress: { _ in }) { _, data in
            requests.append(data)
            return requests.count <= parts.count ? "note-\(requests.count)" : "summary"
        }
        XCTAssertEqual(result, "summary")
        XCTAssertEqual(requests.dropLast(), parts[...])
        XCTAssertEqual(requests.last, (1...parts.count).map { "note-\($0)" }.joined(separator: "\n\n"))
    }

    func testOversizedTurnAndFailedTranslation() {
        let text = String(repeating: "汉👩‍🔧字", count: 98)
        let parts = MeetingSummary.sections([entry(text, failed: true)], limit: 30)
        XCTAssertTrue(parts.allSatisfy { $0.count <= 30 })
        XCTAssertTrue(parts.joined().hasSuffix(text))
        XCTAssertFalse(parts.joined().contains("invalid"))
    }

    func testMultipleLevelsAndEmptyOrNonShrinkingResponseFailExplicitly() async throws {
        let input = [String](repeating: "a", count: 9)
        var count = 0
        let result = try await MeetingSummary.generate(sections: input, limit: 10, progress: { _ in }) { _, _ in
            count += 1
            return "ok"
        }
        XCTAssertEqual(result, "ok")
        XCTAssertEqual(count, 13)
        for response in [" ", "abcdefghij"] {
            do {
                _ = try await MeetingSummary.generate(sections: input, limit: 10, progress: { _ in }) { _, _ in response }
                XCTFail("Expected a summary failure")
            } catch {}
        }
    }

    func testCancelAfterFirstBlockDoesNotAskForNext() async {
        let operation = Task {
            var count = 0
            do {
                _ = try await MeetingSummary.generate(sections: ["a", "b"], progress: { _ in }) { _, _ in
                    count += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    return "partial"
                }
                XCTFail("Unexpected success")
            } catch { XCTAssertTrue(error is CancellationError) }
            return count
        }
        let count = await operation.value
        XCTAssertEqual(count, 1)
    }

    func testRecordFiltersSeparatePendingAndInterruptedSpeech() {
        var item = entry("text")
        item.translation = ""
        XCTAssertFalse(RecordFilter.missing.matches(item, active: true))
        XCTAssertTrue(RecordFilter.missing.matches(item, active: false))
        item.unconfirmed = true
        XCTAssertTrue(RecordFilter.review.matches(item, active: false))
        XCTAssertFalse(RecordFilter.missing.matches(item, active: false))
        XCTAssertTrue(RecordFilter.missing.matches(entry("failed", failed: true), active: true))
    }

    @MainActor func testFailurePreservesOldSummaryAndProtectsActiveRecord() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .faceToFace)
        store.updateEntry(entry("example"), recordID: id)
        store.delete(try XCTUnwrap(store.records.first))
        XCTAssertEqual(store.currentRecordID, id)
        store.finishCurrent(quality: CaptionQuality(online: false))
        store.saveSummary("old", recordID: id)
        do {
            let result = try await MeetingSummary.generate(sections: ["a", "b"], progress: { _ in }) { _, text in
                if text == "b" { throw TranslatorError.incompleteResponse }
                return "partial"
            }
            store.saveSummary(result, recordID: id)
            XCTFail("Unexpected success")
        } catch TranslatorError.incompleteResponse {}
        XCTAssertEqual(CaptionRecordStore(directory: folder).records.first?.summary, "old")
        let badStore = CaptionRecordStore(directory: folder.appendingPathComponent(id.uuidString + ".json"))
        let badID = badStore.begin(mode: .faceToFace)
        XCTAssertNotNil(badStore.storageErrors[badID])
    }
}
