import Foundation
import Security

enum TranslationService: String, CaseIterable, Identifiable {
    case compatible
    case qwenFlash = "qwen-mt-flash"
    case qwenPlus = "qwen-mt-plus"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compatible: return "通用 API"
        case .qwenFlash: return "百炼 Qwen-MT Flash"
        case .qwenPlus: return "百炼 Qwen-MT Plus"
        }
    }
}

enum BailianCredential {
    static let session = UnlockedSecret()
    static let didChange = Notification.Name("BailianCredentialDidChange")

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.local.fasttranslate.bailian",
        kSecAttrAccount as String: "api-key",
    ]

    enum Failure: LocalizedError {
        case missing, invalid, keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .missing: return "请先在 FastTranslate 设置中保存百炼 API Key"
            case .invalid: return "百炼 API Key 格式无效"
            case .keychain(errSecUserCanceled): return "已取消授权，密钥仍保存在钥匙串。"
            case let .keychain(status) where KeychainAccess.requiresAuthorization(status):
                return "请先点「授权百炼密钥」，完成后重试。也可到「设置 → 服务与模型」授权。"
            case let .keychain(status): return "无法访问 macOS 钥匙串（\(status)）"
            }
        }
    }

    // Opening a window only needs item metadata. / 打开窗口时只查询钥匙串条目是否存在。
    static func checkPresence() throws {
        var lookup = query
        lookup[kSecReturnAttributes as String] = true
        var attributes: CFTypeRef?
        let status = try KeychainAccess.perform {
            SecItemCopyMatching(KeychainAccess.lookup(lookup) as CFDictionary, &attributes)
        }
        guard status != errSecItemNotFound else { throw Failure.missing }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    static func readForBenchmark() async throws -> String { try await readForUse() }

    static func readForUse() async throws -> String {
        try Task.checkCancellation()
        let key = try read()
        try Task.checkCancellation()
        return key
    }

    static func authorize() throws {
        try session.authorize { try fetch(interactive: true) }
    }

    static func read() throws -> String {
        if let authorized = session.current() { return authorized }
        do { return try fetch(interactive: false) }
        catch let Failure.keychain(code) where KeychainAccess.requiresAuthorization(code) {
            Task { @MainActor in BailianAccess.shared.explain() }
            throw Failure.keychain(code)
        }
    }

    private static func fetch(interactive: Bool) throws -> String {
        var lookup = KeychainAccess.lookup(query, interactive: interactive)
        lookup[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = try KeychainAccess.perform(interactive: interactive) {
            SecItemCopyMatching(lookup as CFDictionary, &result)
        }
        guard status != errSecItemNotFound else { throw Failure.missing }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            throw Failure.invalid
        }
        return value
    }

    static func save(_ value: String) throws {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.range(of: #"^(sk|st)-[A-Za-z0-9._~+/=\-]{1,2048}$"#, options: .regularExpression) != nil else {
            throw Failure.invalid
        }
        try KeychainAccess.perform(interactive: true) {
            try store(Data(key.utf8))
            session.clear()
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) }
    }

    private static func store(_ data: Data) throws {
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw Failure.keychain(status) }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "FastTranslate 百炼 API Key"
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.keychain(added) }
    }

    static func remove() throws {
        try KeychainAccess.perform(interactive: true) {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
            session.clear()
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: didChange, object: nil) }
    }
}

struct TranslationExample: Equatable {
    let source: String
    let target: String
}

enum QwenTranslation {
    static let redirectGuard = RedirectGuard()

    final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    static func host(workspace: String) throws -> String {
        let workspace = workspace.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard workspace.isEmpty || workspace.range(
            of: #"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$"#, options: .regularExpression
        ) != nil else { throw TranslatorError.invalidWorkspace }
        return workspace.isEmpty ? "dashscope.aliyuncs.com" : "\(workspace).cn-beijing.maas.aliyuncs.com"
    }

    static func endpoint(workspace: String) throws -> URL {
        let host = try host(workspace: workspace)
        return URL(string: "https://\(host)/compatible-mode/v1/chat/completions")!
    }

    static func request(
        text: String, source: TargetLanguage?, target: TargetLanguage,
        profile: TranslationProfile?, preserved: [String], service: TranslationService,
        workspace: String, apiKey: String, stream: Bool, examples: [TranslationExample] = []
    ) throws -> URLRequest {
        let url = try endpoint(workspace: workspace)
        let direction = TranslationDirection(text: text, source: source, target: target)
        var options: [String: Any] = [
            "source_lang": direction.source.qwenName,
            "target_lang": direction.target.qwenName,
        ]
        if !examples.isEmpty {
            options["tm_list"] = examples.map { ["source": $0.source, "target": $0.target] }
        }
        var terms: [String: String] = [:]
        if let profile {
            for line in profile.glossary.split(whereSeparator: \.isNewline) {
                guard let separator = line.firstIndex(where: { "→:=：＝\t".contains($0) }) else { continue }
                let source = line[..<separator].trimmingCharacters(in: .whitespaces)
                let target = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
                if !source.isEmpty && !target.isEmpty && text.localizedCaseInsensitiveContains(source) {
                    terms[source] = target
                }
            }
        }
        for term in preserved { terms[term] = term }
        if !terms.isEmpty {
            options["terms"] = terms.sorted { $0.key < $1.key }.map { ["source": $0.key, "target": $0.value] }
        }
        if let profile {
            var domain = profile.tone.qwenInstruction
            let background = profile.domain.trimmingCharacters(in: .whitespacesAndNewlines)
            if !background.isEmpty {
                domain += " Use this domain context only to resolve ambiguity: \(background)."
            }
            options["domains"] = domain
        }
        var body: [String: Any] = [
            "model": service.rawValue,
            "messages": [["role": "user", "content": text]],
            "translation_options": options,
            "stream": stream,
        ]
        if stream {
            body["incremental_output"] = true
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

}

private extension TargetLanguage {
    var qwenName: String {
        switch self {
        case .auto: return "auto"
        case .zh: return "Chinese"
        case .zhTW: return "Traditional Chinese"
        case .en: return "English"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .fr: return "French"
        case .de: return "German"
        case .es: return "Spanish"
        case .ru: return "Russian"
        }
    }
}

private extension TranslationTone {
    var qwenInstruction: String {
        switch self {
        case .natural: return "Use natural, idiomatic language and preserve the original meaning."
        case .business: return "Use formal, precise and courteous business language."
        case .concise: return "Use concise language while preserving all material details and conditions."
        }
    }
}
