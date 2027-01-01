import XCTest
@testable import FastTranslate

final class CaptionOrderingTests: XCTestCase {
    typealias Update = OnlineCaptionStream.TranscriptUpdate

    private func event(_ id: String, _ value: String, final: Bool = false) -> RealtimeTranscription.Event {
        let kind = final ? "completed" : "text"
        return .init(type: "conversation.item.input_audio_transcription." + kind, item_id: id, language: "en",
                     text: final ? nil : value, stash: nil, transcript: final ? value : nil, error: nil)
    }

    @discardableResult
    private func apply(_ update: Update, to entries: inout [CaptionEntry]) -> CaptionEntry? {
        let entry = CaptionEntry(id: update.row.id, createdAt: update.row.createdAt, original: update.text,
                                 translation: "", direction: .incoming, translationFailed: false,
                                 unconfirmed: update.unconfirmed ? true : nil)
        return update.row.write(entry, to: &entries) ? entry : nil
    }

    @MainActor func testEarlierDraftReservesItsOwnRowWithoutDelayingTheNextTranslation() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CaptionRecordStore(directory: folder)
        let id = store.begin(mode: .onlineMeeting)
        var decoder = RealtimeTranscription()
        var entries = [CaptionEntry]()
        var translated = [String]()
        func feed(_ event: RealtimeTranscription.Event) throws {
            let sentence = try XCTUnwrap(decoder.sentence(for: event))
            for update in sentence.transcriptUpdates {
                var entry = try XCTUnwrap(apply(update, to: &entries))
                store.updateEntry(entry, recordID: id)
                if update.unconfirmed { continue }
                translated.append(entry.original)
                entry.translation = entry.original.lowercased()
                store.updateEntry(entry, recordID: id)
            }
        }

        try feed(event("a", "A draft"))
        try feed(event("b", "B draft"))
        XCTAssertTrue(entries.isEmpty)
        try feed(event("b", "B", final: true))
        XCTAssertEqual(entries.map(\.original), ["A draft", "B"])
        XCTAssertEqual(translated, ["B"])
        let reserved = entries[0]
        let interrupted = try XCTUnwrap(CaptionRecordStore(directory: folder).records.first)
        XCTAssertEqual(interrupted.entries.map(\.original), ["A draft", "B"])
        XCTAssertEqual(interrupted.entries.first?.unconfirmed, true)
        for index in 0..<200 { try feed(event("other-\(index)", "Other", final: true)) }
        XCTAssertNil(decoder.sentence(for: event("b", "duplicate", final: true)))
        try feed(event("a", "A", final: true))
        XCTAssertEqual(entries[0].id, reserved.id)
        XCTAssertEqual(entries[0].createdAt, reserved.createdAt)
        XCTAssertNil(entries[0].unconfirmed)
        XCTAssertEqual(translated.last, "A")
        store.finishCurrent(quality: CaptionQuality(online: true))
        let saved = try XCTUnwrap(CaptionRecordStore(directory: folder).records.first)
        XCTAssertEqual(saved.entries.count, 202)
        XCTAssertEqual(saved.entries.prefix(2).map(\.original), ["A", "B"])
        XCTAssertEqual(saved.entries.prefix(2).map(\.translation), ["a", "b"])
        XCTAssertEqual(Set(saved.entries.map(\.id)).count, 202)
    }

    func testDisconnectFlushesOnlyUnfinishedRowsAndReconnectReusesProviderIDsSafely() throws {
        var decoder = RealtimeTranscription()
        var entries = [CaptionEntry]()
        for input in [event("a", "A"), event("b", "B"), event("c", "C", final: true),
                      event("a", "A revised"), event("d", "D")] {
            let sentence = try XCTUnwrap(decoder.sentence(for: input))
            for update in sentence.transcriptUpdates { apply(update, to: &entries) }
        }
        for sentence in decoder.unfinishedSentences { apply(sentence.draft, to: &entries) }
        XCTAssertEqual(entries.map(\.original), ["A revised", "B", "C", "D"])
        XCTAssertEqual(entries.map { $0.unconfirmed == true }, [true, true, false, true])
        var reconnect = RealtimeTranscription()
        let next = try XCTUnwrap(reconnect.sentence(for: event("a", "E", final: true)))
        for update in next.transcriptUpdates { apply(update, to: &entries) }
        XCTAssertEqual(entries.map(\.original), ["A revised", "B", "C", "D", "E"])
        XCTAssertEqual(Set(entries.map(\.id)).count, 5)
    }

    func testCustomStreamCanFinishEarlierDraftLateButCannotResurrectAClearedRecord() throws {
        var decoder = RealtimeTranscription()
        var entries = [CaptionEntry]()
        _ = decoder.customSentence(id: 1, text: "A", isFinal: false, language: "en")
        let later = try XCTUnwrap(decoder.customSentence(id: 2, text: "B", isFinal: true, language: "en"))
        for update in later.transcriptUpdates { apply(update, to: &entries) }
        let final = try XCTUnwrap(decoder.customSentence(id: 1, text: "A final", isFinal: true, language: nil))
        let update = try XCTUnwrap(final.transcriptUpdates.first)
        XCTAssertEqual(update.language, "en")
        XCTAssertNotNil(apply(update, to: &entries))
        XCTAssertEqual(entries.map(\.original), ["A final", "B"])
        XCTAssertNil(apply(update, to: &entries))
        entries.removeAll()
        XCTAssertNil(apply(update, to: &entries))
        XCTAssertTrue(entries.isEmpty)
    }

    func testOverflowPreservesOldestDraftAndRejectsLateDuplicates() throws {
        var decoder = RealtimeTranscription()
        var entries = [CaptionEntry]()
        for index in 1...130 {
            let sentence = try XCTUnwrap(decoder.sentence(for: event(String(index), String(index))))
            for update in sentence.transcriptUpdates { apply(update, to: &entries) }
        }
        XCTAssertEqual(decoder.unfinishedSentences.count, 64)
        XCTAssertNil(decoder.sentence(for: event("1", "late", final: true)))
        for sentence in decoder.unfinishedSentences { apply(sentence.draft, to: &entries) }
        XCTAssertEqual(entries.map(\.original), (1...130).map(String.init))
        XCTAssertTrue(entries.allSatisfy { $0.unconfirmed == true })
    }
}
