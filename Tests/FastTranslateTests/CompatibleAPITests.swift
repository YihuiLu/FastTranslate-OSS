import XCTest
@testable import FastTranslate

final class CompatibleAPITests: XCTestCase {
    private let api = CompatibleAPI(baseURL: "https://example.org/v1/", model: "alpha", apiKey: "fixture")

    func testRouteMustMatchBeforeUsingCurrentCredentials() throws {
        for (baseURL, model) in [("https://old.example/v1", api.model), (api.baseURL, "beta")] {
            let old = TranslationDestination(service: .compatible, workspace: "", baseURL: baseURL, model: model)
            XCTAssertThrowsError(try api.request(path: "chat/completions", for: old)) { error in
                guard case TranslatorError.destinationChanged = error else { return XCTFail() }
            }
        }
        let valid = TranslationDestination(service: .qwenPlus, workspace: "", baseURL: api.baseURL, model: api.model)
        let request = try api.request(path: "chat/completions", for: valid)
        XCTAssertEqual(request.url?.absoluteString, "https://example.org/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
        XCTAssertEqual(try api.request(path: "models").url?.absoluteString, "https://example.org/v1/models")
    }

    func testRejectsUnintendedDestinationsBeforeAddingCredentials() {
        for address in ["http://example.org", "file:///tmp", "https://user@example.org", "https://example.org/?query=1",
                        "https://example.org#fragment", "http://localhost.example.org", "http://127.0.0.1@bad.example", ""] {
            XCTAssertFalse(CompatibleAPI.validAddress(address))
            XCTAssertThrowsError(try CompatibleAPI(baseURL: address, model: "test", apiKey: "fixture").request(path: "models"))
        }
        for address in ["http://localhost:8080/v1", "http://127.0.0.1:8000", "http://[::1]:5000/api", "https://example.org/v1"] {
            XCTAssertTrue(CompatibleAPI.validAddress(address), address)
        }
    }
}
