import CryptoKit
import Security
import SwiftUI

struct DraftStore: Sendable {
    struct Entry: Codable, Equatable {
        let source: String
        let edited: Date
        func valid(at date: Date) -> Bool {
            (0..<DraftStore.lifetime).contains(date.timeIntervalSince(edited))
        }
    }

    static let lifetime: TimeInterval = 24 * 60 * 60
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("FastTranslate/Drafts", isDirectory: true)
    private let file: URL
    private final class CachedKey: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: SymmetricKey?
        private var generation = UUID()
        func forget() { lock.withLock { generation = UUID(); stored = nil } }
        func resolve(_ read: () throws -> SymmetricKey) throws -> SymmetricKey {
            let (cached, id) = lock.withLock { (stored, generation) }
            if let cached { return cached }
            let value = try read()
            return try lock.withLock {
                guard generation == id else { throw CancellationError() }
                stored = value
                return value
            }
        }
    }
    private let cache = CachedKey()
    private let key: @Sendable (_ create: Bool, _ interactive: Bool) throws -> SymmetricKey
    private let format = Data("FastTranslate.ManualDraft.v1".utf8)

    init(directory: URL = directory, key: @escaping @Sendable (Bool, Bool) throws -> SymmetricKey = { try DraftStore.keychainKey(create: $0, interactive: $1) }) {
        file = directory.appendingPathComponent("manual.v1")
        self.key = key
    }

    func remove() throws {
        do { try FileManager.default.removeItem(at: file) }
        catch CocoaError.fileNoSuchFile { }
    }

    func prepare() throws { _ = try cache.resolve { try key(true, true) } }
    func forget() { cache.forget() }

    func save(_ entry: Entry) throws {
        let secret = try cache.resolve { try key(true, false) }
        let data = try JSONEncoder().encode(entry)
        guard let encrypted = try AES.GCM.seal(data, using: secret, authenticating: format).combined else {
            throw CocoaError(.fileWriteUnknown)
        }
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        try encrypted.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    func restore(at date: Date = Date(), interactive: Bool = false) throws -> Entry? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let modified, date.timeIntervalSince(modified) >= Self.lifetime {
            try remove()
            return nil
        }
        let data = try Data(contentsOf: file)
        let secret = try cache.resolve { try key(false, interactive) }
        let clear = try AES.GCM.open(.init(combined: data), using: secret, authenticating: format)
        let entry = try JSONDecoder().decode(Entry.self, from: clear)
        guard entry.valid(at: date) else { try remove(); return nil }
        return entry
    }

    private static func keychainKey(create: Bool, interactive: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.local.fasttranslate.drafts",
            kSecAttrAccount as String: "manual.v1",
            kSecAttrSynchronizable as String: false
        ]
        return try KeychainAccess.perform(interactive: interactive) {
            var lookup = KeychainAccess.lookup(query, interactive: interactive)
            lookup[kSecReturnData as String] = true
            var value: CFTypeRef?
            let status = SecItemCopyMatching(lookup as CFDictionary, &value)
            if status == errSecSuccess, let data = value as? Data, data.count == 32 {
                return SymmetricKey(data: data)
            }
            guard status == errSecItemNotFound, create else {
                throw CredentialFailure(message: "草稿密钥不可用，请解锁钥匙串。")
            }
            var item = query
            let key = SymmetricKey(size: .bits256)
            item[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
            item[kSecAttrLabel as String] = "FastTranslate 本机草稿"
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
                throw CredentialFailure(message: "无法建立本机草稿密钥。")
            }
            return key
        }
    }
}

@MainActor
final class ManualDraft: ObservableObject {
    static let shared = ManualDraft()
    @Published private(set) var text = ""
    @Published private(set) var enabled: Bool
    @Published private(set) var status = ""
    @Published private(set) var failed = false
    @Published private(set) var unreadable = false
    @Published private(set) var unlocking = false
    private let store: DraftStore
    private let defaults: UserDefaults
    private let preference = "keepManualDraft"
    private let io = DispatchQueue(label: "FastTranslate.manualDraft", qos: .utility)
    private var pending: DraftStore.Entry?
    private var revision = UUID()
    private var expiry: Task<Void, Never>?
    private var writer: DispatchWorkItem?

    init(store: DraftStore = DraftStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        enabled = (defaults.object(forKey: preference) as? Bool) ?? true
        if !enabled { persist(nil); return }
        do { restored(try store.restore()) }
        catch { restoreFailed() }
    }

    private func restored(_ entry: DraftStore.Entry?) {
        unreadable = false
        failed = false
        text = entry?.source ?? ""
        pending = entry
        status = entry == nil ? "" : "已恢复草稿"
        scheduleExpiry()
    }

    private func restoreFailed() {
        unreadable = true
        failed = true
        status = "未能读取旧草稿"
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled, !unlocking else { return }
        enabled = value
        defaults.set(value, forKey: preference)
        unreadable = false
        persist(pending.flatMap { $0.valid(at: Date()) ? $0 : nil })
    }

    func edit(_ value: String) {
        guard !unlocking, !unreadable || value.isEmpty else { return }
        unreadable = false
        text = value
        let entry = value.isEmpty ? nil : DraftStore.Entry(source: value, edited: Date())
        persist(entry)
    }

    func submitted(_ input: String) {
        guard input == text, !unreadable else { return }
        persist(nil)
    }

    var canRestartForUpdate: Bool {
        !unlocking && writer == nil && (pending == nil || (enabled && !failed))
    }

    func flush() { io.sync {} }
    func forgetKey() { store.forget() }

    func expire(at date: Date = Date()) {
        if let pending, !pending.valid(at: date) { persist(nil) }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let pending else { return }
        let delay = max(0, pending.edited.addingTimeInterval(DraftStore.lifetime).timeIntervalSinceNow)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.expire()
        }
    }

    // Queue edits, submission and deletion in order. A late save must never resurrect a discarded draft.
    // 编辑、提交和删除按顺序写入，防止延迟保存让已清空的草稿重新出现。
    private func persist(_ entry: DraftStore.Entry?) {
        pending = entry
        scheduleExpiry()
        let entry = enabled ? entry : nil
        let id = UUID()
        revision = id
        failed = false
        status = entry == nil ? "" : "保存中…"
        writer?.cancel()
        let operation = DispatchWorkItem { [store, weak self] in
            let result = Result {
                if let entry { try store.save(entry) }
                else { try store.remove() }
            }
            DispatchQueue.main.async {
                guard let self, self.revision == id else { return }
                switch result {
                case .success:
                    self.writer = nil
                    self.status = entry == nil ? "" : "草稿已加密"
                case .failure:
                    self.failed = true
                    self.status = entry == nil ? "未能删除草稿" : "草稿未保存"
                }
            }
        }
        writer = operation
        io.async(execute: operation)
    }

    func retry() {
        guard !unlocking else { return }
        if !unreadable, pending == nil { persist(nil); return }
        unlocking = true
        let restore = unreadable
        let id = revision
        Task {
            defer { unlocking = false }
            do {
                // Explicit authorization may block. Keep it off the file queue and the main thread.
                // 系统授权可能长时间等待，避免阻塞文件队列和主线程。
                let loaded = try await Task.detached { [store] in
                    if restore { return try store.restore(interactive: true) }
                    try store.prepare()
                    return nil
                }.value
                guard id == revision else { return }
                if restore { restored(loaded) }
                else { persist(pending) }
            } catch {
                if restore { restoreFailed() }
                else { failed = true; status = "草稿未保存" }
            }
        }
    }
}
