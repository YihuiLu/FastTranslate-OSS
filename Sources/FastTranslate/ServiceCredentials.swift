import Foundation
import Security

enum CredentialPurpose: String, CaseIterable {
    case compatible, recognition, deepSeek, siliconFlow

    private var preset: TextProvider? {
        switch self {
        case .deepSeek: return .deepSeek
        case .siliconFlow: return .siliconFlow
        default: return nil
        }
    }

    var fixedEndpoint: String? { preset?.endpoint }
    var defaultModel: String { preset?.suggestedModel ?? (self == .compatible ? "deepseek-flash" : "") }
    var label: String { preset?.title ?? (self == .compatible ? "通用 API" : "自定义语音识别") }
    var endpointKey: String { preset != nil ? "credential.\(rawValue).endpoint" : self == .compatible ? "baseURL" : "onlineCaptionEndpoint" }
    var modelKey: String { preset != nil ? "credential.\(rawValue).model" : self == .compatible ? "model" : "onlineCaptionModel" }
    var legacyKey: String { preset != nil ? "credential.\(rawValue).legacy" : self == .compatible ? "apiKey" : "onlineCaptionAPIKey" }
    var referenceKey: String { "credential.\(rawValue).reference" }
    var cleanupKey: String { "credential.\(rawValue).cleanup" }
}

struct EndpointSecret: Codable, Equatable {
    let endpoint: String
    let key: String
}

protocol CredentialVault {
    func read(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret?
    func unlock(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret?
    func add(_ value: EndpointSecret, for purpose: CredentialPurpose, id: String) throws
    func remove(_ purpose: CredentialPurpose, id: String) throws
}

extension CredentialVault {
    func unlock(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret? {
        try read(purpose, id: id)
    }
}

struct CredentialFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    static let verification = Self(message: "钥匙串回读校验失败，已保留原配置。请重试。")
    static let cleanup = Self(message: "钥匙串仍有待清理的旧记录，请解锁后重试。")
}

struct SystemCredentialVault: CredentialVault {
    private func query(_ purpose: CredentialPurpose, _ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.local.fasttranslate.\(purpose.rawValue)",
         kSecAttrAccount as String: id]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw CredentialFailure(message: "无法访问 macOS 钥匙串（\(status)），请解锁或允许访问后重试。")
        }
    }

    func read(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret? {
        try fetch(purpose, id: id, interactive: false)
    }

    func unlock(_ purpose: CredentialPurpose, id: String) throws -> EndpointSecret? {
        try fetch(purpose, id: id, interactive: true)
    }

    private func fetch(_ purpose: CredentialPurpose, id: String, interactive: Bool) throws -> EndpointSecret? {
        var item = KeychainAccess.lookup(query(purpose, id), interactive: interactive)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = try KeychainAccess.perform(interactive: interactive) {
            SecItemCopyMatching(item as CFDictionary, &result)
        }
        if !interactive && KeychainAccess.requiresAuthorization(status) {
            throw CredentialFailure(message: "请到设置中解锁此服务的密钥，然后重试。")
        }
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data,
              let secret = try? JSONDecoder().decode(EndpointSecret.self, from: data) else {
            throw CredentialFailure.verification
        }
        return secret
    }

    func add(_ value: EndpointSecret, for purpose: CredentialPurpose, id: String) throws {
        var item = query(purpose, id)
        item[kSecValueData as String] = try JSONEncoder().encode(value)
        item[kSecAttrLabel as String] = "FastTranslate \(purpose.label)"
        try KeychainAccess.perform { try check(SecItemAdd(item as CFDictionary, nil)) }
    }

    func remove(_ purpose: CredentialPurpose, id: String) throws {
        let status = try KeychainAccess.perform { SecItemDelete(query(purpose, id) as CFDictionary) }
        if status != errSecItemNotFound { try check(status) }
    }
}

final class ServiceCredentials {
    struct Snapshot {
        let endpoint: String
        let model: String
        let key: String
        let issue: String?
    }

    private struct CachedRead {
        let endpoint: String
        let reference: String?
        let result: Result<String, CredentialFailure>
    }

    private let lock = NSLock()
    private let defaults: UserDefaults
    private let vault: CredentialVault
    private let legacy: UserDefaults?
    private let imported = "legacyPreferencesImported"
    private let pendingImport = "legacyCredentialImportPending"
    private var cache: [CredentialPurpose: CachedRead] = [:]

    init(defaults: UserDefaults, vault: CredentialVault, legacy: UserDefaults? = nil) {
        self.defaults = defaults
        self.vault = vault
        self.legacy = legacy
    }

    // The absence of a plaintext key no longer signals a fresh installation.
    // 清理明文密钥后不能再用它判断应用是否首次运行。
    func importLegacyDefaults() {
        lock.withLock {
            guard !defaults.bool(forKey: imported) else { return }
            defer { defaults.set(true, forKey: imported) }
            guard let legacy, ["baseURL", "model", "apiKey", CredentialPurpose.compatible.referenceKey]
                .allSatisfy({ defaults.object(forKey: $0) == nil }) else { return }
            for name in ["baseURL", "model", "triggerMode", "targetLanguage", "uiScale", "enabled"] {
                if let value = legacy.object(forKey: name), defaults.object(forKey: name) == nil {
                    defaults.set(value, forKey: name)
                }
            }
            if legacy.object(forKey: "apiKey") != nil { defaults.set(true, forKey: pendingImport) }
        }
    }

    func migrate() {
        lock.withLock {
            cache.removeAll()
            for purpose in CredentialPurpose.allCases {
                if defaults.object(forKey: purpose.legacyKey) != nil || defaults.object(forKey: purpose.cleanupKey) != nil ||
                    (purpose == .compatible && defaults.bool(forKey: pendingImport)) {
                    _ = load(purpose)
                }
            }
        }
    }

    private func address(_ purpose: CredentialPurpose) -> String {
        purpose.fixedEndpoint ?? defaults.string(forKey: purpose.endpointKey) ?? (purpose == .compatible ? "https://api.deepseek.com/v1" : "")
    }

    private func model(_ purpose: CredentialPurpose) -> String {
        defaults.string(forKey: purpose.modelKey) ?? purpose.defaultModel
    }

    var textProvider: TextProvider {
        TextProvider(rawValue: defaults.string(forKey: "textProvider") ?? "") ?? .custom
    }

    var compatibleRoute: (baseURL: String, model: String) {
        let purpose = textProvider.purpose
        return (address(purpose), model(purpose))
    }

    func textSettings(_ provider: TextProvider) -> (endpoint: String, model: String, hasKey: Bool) {
        let purpose = provider.purpose
        let hasKey = defaults.object(forKey: purpose.referenceKey) != nil || defaults.object(forKey: purpose.legacyKey) != nil
            || (purpose == .compatible && defaults.bool(forKey: pendingImport))
        // Leave a new custom slot blank, but retain any implicit legacy defaults. / 新自定义槽位留空，保留旧配置隐含的默认值。
        if provider == .custom, !hasKey, defaults.object(forKey: purpose.endpointKey) == nil,
           defaults.object(forKey: purpose.modelKey) == nil { return ("", "", false) }
        return (address(purpose), model(purpose), hasKey)
    }

    func activate(_ provider: TextProvider, matching expected: CompatibleAPI) throws {
        try lock.withLock {
            let saved = load(provider.purpose)
            guard saved.issue == nil, saved.endpoint == expected.baseURL, saved.key == expected.apiKey,
                  saved.model == expected.model, !saved.model.isEmpty, !saved.key.isEmpty,
                  CompatibleAPI.validAddress(saved.endpoint) else { throw TranslatorError.destinationChanged }
            defaults.set(provider.rawValue, forKey: "textProvider")
            defaults.set(TranslationService.compatible.rawValue, forKey: "translationService")
        }
    }

    func activeTextSnapshot(for provider: TextProvider) throws -> Snapshot {
        try lock.withLock {
            guard provider == textProvider else { throw TranslatorError.destinationChanged }
            return load(provider.purpose)
        }
    }

    func snapshot(_ purpose: CredentialPurpose) -> Snapshot {
        lock.withLock { load(purpose) }
    }

    // Never hold the configuration lock while the system waits for user input.
    // 等待系统授权时释放配置锁，返回后复核引用和服务地址。
    func unlock(_ purpose: CredentialPurpose) -> Snapshot {
        let pending: (String, String)? = lock.withLock {
            cache[purpose] = nil
            guard let id = defaults.string(forKey: purpose.referenceKey),
                  defaults.object(forKey: purpose.legacyKey) == nil,
                  defaults.object(forKey: purpose.cleanupKey) == nil else { return nil }
            return (id, address(purpose))
        }
        guard let (id, endpoint) = pending else { return snapshot(purpose) }
        let result: Result<String, CredentialFailure>
        do {
            let stored = try vault.unlock(purpose, id: id)
            result = .success(stored?.endpoint == endpoint ? stored?.key ?? "" : "")
        } catch {
            result = .failure(error as? CredentialFailure ?? .verification)
        }
        return lock.withLock {
            guard id == defaults.string(forKey: purpose.referenceKey), endpoint == address(purpose) else {
                return Snapshot(endpoint: address(purpose), model: model(purpose), key: "", issue: "配置已变化，请重新解锁。")
            }
            cache[purpose] = CachedRead(endpoint: endpoint, reference: id, result: result)
            return load(purpose)
        }
    }

    private func load(_ purpose: CredentialPurpose) -> Snapshot {
        let endpoint = address(purpose)
        let model = model(purpose)
        let reference = defaults.string(forKey: purpose.referenceKey)
        let result: Result<String, CredentialFailure>
        if let read = cache[purpose], read.endpoint == endpoint, read.reference == reference {
            result = read.result
        } else {
            do {
                try cleanup(purpose)
                var old = defaults.string(forKey: purpose.legacyKey)
                if purpose == .compatible && defaults.bool(forKey: pendingImport) && reference == nil && old == nil {
                    guard let legacy, (legacy.string(forKey: "baseURL") ?? "https://api.deepseek.com/v1") == endpoint,
                          let key = legacy.string(forKey: purpose.legacyKey) else { throw CredentialFailure.verification }
                    old = key
                }
                if let old {
                    let key = old.trimmingCharacters(in: .whitespacesAndNewlines)
                    try replace(purpose, endpoint: endpoint, model: model, key: key)
                    result = .success(key)
                } else if let reference, let stored = try vault.read(purpose, id: reference) {
                    // A changed address must never inherit a key, even after an interrupted upgrade.
                    // 即使升级中断，新地址也不能沿用原地址的密钥。
                    result = .success(stored.endpoint == endpoint ? stored.key : "")
                } else {
                    result = .success("")
                }
            } catch {
                result = .failure(error as? CredentialFailure ?? .verification)
            }
            cache[purpose] = CachedRead(endpoint: endpoint, reference: defaults.string(forKey: purpose.referenceKey), result: result)
        }
        switch result {
        case let .success(key): return Snapshot(endpoint: endpoint, model: model, key: key, issue: nil)
        case let .failure(error): return Snapshot(endpoint: endpoint, model: model, key: "", issue: error.message)
        }
    }

    func save(_ purpose: CredentialPurpose, endpoint: String, model: String, key: String) throws {
        try lock.withLock {
            if let fixed = purpose.fixedEndpoint, fixed != endpoint { throw TranslatorError.badURL }
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            try cleanup(purpose)
            try replace(purpose, endpoint: endpoint, model: model, key: trimmed)
            cache[purpose] = CachedRead(endpoint: endpoint, reference: defaults.string(forKey: purpose.referenceKey), result: .success(trimmed))
        }
    }

    // Stage a separate item and read it back before retiring the previous credential.
    // 先写入独立条目并回读，校验通过后才清理旧密钥。
    private func replace(_ purpose: CredentialPurpose, endpoint: String, model: String, key: String) throws {
        let previous = defaults.string(forKey: purpose.referenceKey)
        if key.isEmpty {
            if let previous { try vault.remove(purpose, id: previous) }
            defaults.removeObject(forKey: purpose.referenceKey)
        } else {
            let id = UUID().uuidString
            let secret = EndpointSecret(endpoint: endpoint, key: key)
            defaults.set(id, forKey: purpose.cleanupKey)
            do {
                try vault.add(secret, for: purpose, id: id)
            } catch {
                defaults.removeObject(forKey: purpose.cleanupKey)
                throw error
            }
            do {
                guard try vault.read(purpose, id: id) == secret else { throw CredentialFailure.verification }
            } catch {
                try? cleanup(purpose)
                throw error
            }
            defaults.set(id, forKey: purpose.referenceKey)
            if let previous { defaults.set(previous, forKey: purpose.cleanupKey) }
        }
        defaults.removeObject(forKey: purpose.legacyKey)
        if purpose == .compatible { defaults.removeObject(forKey: pendingImport) }
        defaults.set(endpoint, forKey: purpose.endpointKey)
        defaults.set(model, forKey: purpose.modelKey)
        cache[purpose] = nil
        try cleanup(purpose)
    }

    private func cleanup(_ purpose: CredentialPurpose) throws {
        guard let id = defaults.string(forKey: purpose.cleanupKey) else { return }
        if id != defaults.string(forKey: purpose.referenceKey) {
            do { try vault.remove(purpose, id: id) }
            catch { throw CredentialFailure.cleanup }
        }
        defaults.removeObject(forKey: purpose.cleanupKey)
    }
}
