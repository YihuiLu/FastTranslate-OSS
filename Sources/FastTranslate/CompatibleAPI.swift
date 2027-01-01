import Foundation

struct CompatibleAPI: Equatable {
    let baseURL: String
    let model: String
    let apiKey: String
    var credentialIssue: String? = nil

    static func validAddress(_ address: String) -> Bool {
        guard let url = URL(string: address), let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let scheme = url.scheme?.lowercased()
        return scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host))
    }

    func request(path: String, for route: TranslationDestination? = nil) throws -> URLRequest {
        if let route {
            guard route.baseURL == baseURL, route.model == model else { throw TranslatorError.destinationChanged }
        }
        guard Self.validAddress(baseURL), let base = URL(string: baseURL) else { throw TranslatorError.badURL }
        if let credentialIssue { throw CredentialFailure(message: credentialIssue) }
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw TranslatorError.notConfigured }
        // Accept the full chat endpoint as well as old base URLs. / 支持完整对话地址和旧版基础地址。
        let parts = base.pathComponents
        let full = parts.suffix(2).elementsEqual(["chat", "completions"])
        let root = full ? base.deletingLastPathComponent().deletingLastPathComponent() : base
        var request = URLRequest(url: root.appendingPathComponent(path))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        return request
    }
}
