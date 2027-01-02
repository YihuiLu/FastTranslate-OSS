import XCTest
@testable import FastTranslate

final class OnlineCaptionStreamTests: XCTestCase {
    private func event(_ kind: String, id: String, fields: [String: Any] = [:]) throws -> RealtimeTranscription.Event {
        var object = fields
        object["type"] = "conversation.item.input_audio_transcription." + kind
        object["item_id"] = id
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(RealtimeTranscription.Event.self, from: data)
    }

    func testAutoOnCompletionPreservesEarlierSpeechLanguage() throws {
        var decoder = RealtimeTranscription()
        let part = try event("text", id: "fr", fields: ["language": "fr", "text": "Bonjour"])
        let final = try event("completed", id: "fr", fields: ["language": "auto", "transcript": "Bonjour !"])
        XCTAssertEqual(decoder.sentence(for: part)?.language, "fr")
        XCTAssertEqual(decoder.sentence(for: final)?.language, "fr")
    }

    func testConfirmedPrefixIsStableAndFinalOverridesStash() throws {
        var decoder = RealtimeTranscription()
        let first = try event("text", id: "one", fields: ["language": "en", "text": "", "stash": "We"])
        let partial = try XCTUnwrap(decoder.sentence(for: first))
        XCTAssertEqual(partial.stablePrefix, "")
        XCTAssertFalse(partial.isFinal)
        let revised = try event("text", id: "one", fields: ["text": "We are ", "stash": "on site"])
        let second = try XCTUnwrap(decoder.sentence(for: revised))
        XCTAssertEqual(second.text, "We are on site")
        XCTAssertEqual(second.stablePrefix, "We are")
        XCTAssertEqual(second.language, "en")
        let final = try event("completed", id: "one", fields: ["transcript": " We are online. "])
        let sentence = try XCTUnwrap(decoder.sentence(for: final))
        XCTAssertEqual(sentence.id, partial.id)
        XCTAssertTrue(sentence.isFinal)
        XCTAssertFalse(sentence.failed)
        XCTAssertEqual(sentence.text, "We are online.")
        XCTAssertEqual(sentence.language, "en")
        XCTAssertNil(decoder.sentence(for: final))
        XCTAssertNil(decoder.sentence(for: first))
    }

    func testPreviewUsesOnlyRepeatedPrefixWhenServiceDelaysConfirmation() throws {
        var decoder = RealtimeTranscription()
        let first = try event("text", id: "a", fields: ["stash": "We will review the cam"])
        XCTAssertEqual(decoder.sentence(for: first)?.stablePrefix, "")
        let second = try event("text", id: "a", fields: ["stash": "We will review the camera"])
        XCTAssertEqual(decoder.sentence(for: second)?.stablePrefix, "We will review the")
        let third = try event("text", id: "a", fields: ["stash": "We will review the lens"])
        XCTAssertEqual(decoder.sentence(for: third)?.stablePrefix, "We will review the")
        let final = try event("completed", id: "a", fields: ["transcript": "We will check the lens."])
        XCTAssertEqual(decoder.sentence(for: final)?.text, "We will check the lens.")
    }

    func testFailedItemPreservesItsOwnPartialAndOtherItemsCanFinish() throws {
        var decoder = RealtimeTranscription()
        let first = try event("text", id: "one", fields: ["text": "会议", "stash": "延期", "language": "zh"])
        let second = try event("text", id: "two", fields: ["text": "Next", "language": "en"])
        let partial = try XCTUnwrap(decoder.sentence(for: first))
        let next = try XCTUnwrap(decoder.sentence(for: second))
        XCTAssertEqual(decoder.unfinishedSentences.map(\.text), ["会议延期", "Next"])
        let failure = try event("failed", id: "one", fields: ["error": ["code": "transcription_failed"]])
        XCTAssertNil(failure.sessionError)
        let failed = try XCTUnwrap(decoder.sentence(for: failure))
        XCTAssertTrue(failed.failed)
        XCTAssertTrue(failed.isFinal)
        XCTAssertEqual(failed.text, "会议延期")
        XCTAssertEqual(failed.language, "zh")
        XCTAssertEqual(failed.id, partial.id)
        XCTAssertEqual(decoder.unfinishedSentences.map(\.text), ["Next"])
        XCTAssertNil(decoder.sentence(for: failure))
        let final = try event("completed", id: "two", fields: ["language": "zh", "transcript": "下一项"])
        let sentence = try XCTUnwrap(decoder.sentence(for: final))
        XCTAssertEqual(sentence.id, next.id)
        XCTAssertEqual(sentence.language, "zh")
        XCTAssertEqual(sentence.text, "下一项")
        XCTAssertFalse(sentence.failed)
        XCTAssertTrue(decoder.unfinishedSentences.isEmpty)
    }

    func testEmptyFinalDoesNotPromoteStashOrTriggerTranslation() throws {
        var decoder = RealtimeTranscription()
        let partial = try event("text", id: "one", fields: ["stash": "uncertain"])
        _ = decoder.sentence(for: partial)
        let empty = try event("completed", id: "one", fields: ["transcript": " "])
        let final = try XCTUnwrap(decoder.sentence(for: empty))
        XCTAssertEqual(final.text, "")
        XCTAssertEqual(final.unfinishedDraft, "uncertain")
        XCTAssertTrue(final.isFinal)
        XCTAssertFalse(final.failed)
        let unmatched = try event("failed", id: "two")
        let failed = try XCTUnwrap(decoder.sentence(for: unmatched))
        XCTAssertTrue(failed.failed)
        XCTAssertEqual(failed.text, "")
    }

    func testCredentialBillingAndProtocolFailuresAreNotRetried() throws {
        let overdue = try event("failed", id: "one", fields: ["error": ["code": "AccessDenied", "message": "账户欠费"]])
        XCTAssertEqual(overdue.sessionError, .billing)
        XCTAssertFalse(OnlineCaptionError.server(code: "Throttling.AllocationQuota").isRetryable)
        XCTAssertFalse(OnlineCaptionError.server(code: "insufficient_quota").isRetryable)
        XCTAssertFalse(OnlineCaptionError.server(status: 403).isRetryable)
        XCTAssertFalse(OnlineCaptionError.server(code: "InvalidApiKey").isRetryable)
        XCTAssertFalse(OnlineCaptionError.transport(URLError(.serverCertificateUntrusted), status: nil,
                                                    closeCode: .invalid, connecting: true).isRetryable)
        XCTAssertFalse(OnlineCaptionError.transport(URLError(.networkConnectionLost), status: 401,
                                                    closeCode: .invalid, connecting: true).isRetryable)
        XCTAssertFalse(OnlineCaptionError.invalidResponse.isRetryable)
        let server = OnlineCaptionError.server(code: "privateValue", message: "privateValue")
        XCTAssertFalse(server.localizedDescription.contains("privateValue"))
    }

    func testTransientErrorsCanBeRetried() throws {
        XCTAssertTrue(OnlineCaptionError.server(code: "Throttling.RateQuota").isRetryable)
        XCTAssertTrue(OnlineCaptionError.server(status: 429).isRetryable)
        XCTAssertTrue(OnlineCaptionError.server(status: 503).isRetryable)
        XCTAssertTrue(OnlineCaptionError.server(code: "ServiceUnavailable").isRetryable)
        XCTAssertTrue(OnlineCaptionError.transport(URLError(.networkConnectionLost), status: 101,
                                                   closeCode: .abnormalClosure, connecting: false).isRetryable)
        XCTAssertTrue(OnlineCaptionError.transport(URLError(.timedOut), status: nil,
                                                   closeCode: .invalid, connecting: true).isRetryable)
        let data = Data(#"{"type":"error","error":{"type":"server_error"}}"#.utf8)
        let event = try JSONDecoder().decode(RealtimeTranscription.Event.self, from: data)
        XCTAssertEqual(event.sessionError, .unavailable)
    }
}
