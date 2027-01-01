import LocalAuthentication
import Security
import SwiftUI

enum KeychainAccess {
    private static let gate = NSLock()
    static let busy = CredentialFailure(message: "正在处理另一项钥匙串授权，请完成系统提示后重试。")

    // The login keychain can ignore LAContext. Scope its process-wide UI flag to one serialized call.
    // 登录钥匙串可能忽略 LAContext。串行访问，只在当前调用期间调整进程的交互标志。
    static func perform<T>(interactive: Bool = false, _ body: () throws -> T) throws -> T {
        guard gate.lock(before: Date().addingTimeInterval(0.12)) else { throw busy }
        defer { gate.unlock() }
        if interactive { return try body() }
        var previous = DarwinBoolean(true)
        guard SecKeychainGetUserInteractionAllowed(&previous) == errSecSuccess,
              SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else {
            throw CredentialFailure(message: "无法安全读取钥匙串，请稍后再试。")
        }
        defer { SecKeychainSetUserInteractionAllowed(previous.boolValue) }
        return try body()
    }

    static func lookup(_ query: [String: Any], interactive: Bool = false) -> [String: Any] {
        var item = query
        let context = LAContext()
        context.interactionNotAllowed = !interactive
        context.localizedReason = "允许 FastTranslate 读取本机保存的凭据"
        item[kSecUseAuthenticationContext as String] = context
        return item
    }

    static func requiresAuthorization(_ code: OSStatus) -> Bool {
        [errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled].contains(code)
    }
}

final class UnlockedSecret {
    private let lock = NSLock()
    private var value: String?
    private var generation = UUID()

    func current() -> String? { lock.withLock { value } }

    func clear() {
        lock.withLock {
            generation = UUID()
            value = nil
        }
    }

    func authorize(read: () throws -> String) throws {
        let start = lock.withLock { generation }
        let secret = try read()
        try lock.withLock {
            guard start == generation else { throw CancellationError() }
            value = secret
        }
    }
}

@MainActor
final class BailianAccess: ObservableObject {
    static let shared = BailianAccess()
    @Published private(set) var waiting = false
    @Published private(set) var message: String?
    @Published private(set) var granted = false

    func explain() {
        guard !waiting, !granted else { return }
        message = "百炼密钥已保存。请先授权，再重试刚才的操作。"
    }

    func dismiss() { message = nil }

    func reset() {
        BailianCredential.session.clear()
        granted = false
        message = nil
    }

    func authorize() {
        guard !waiting else { return }
        waiting = true
        message = "请在 macOS 钥匙串窗口中允许或拒绝访问。授权不会发送原文或开启收音。"
        Task {
            defer { waiting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try BailianCredential.authorize()
                }.value
                granted = true
                message = "百炼密钥已解锁，可重新翻译或开始同传。"
            } catch is CancellationError {
                message = nil
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

struct KeychainNotice: View {
    @ObservedObject private var access = BailianAccess.shared

    var body: some View {
        if let message = access.message {
            HStack(spacing: 12) {
                Image(systemName: access.granted ? "checkmark.circle" : "key")
                Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if access.waiting {
                    ProgressView().controlSize(.small)
                } else {
                    if !access.granted {
                        Button("授权百炼密钥", action: access.authorize).buttonStyle(.borderedProminent)
                    }
                    FTIconButton("关闭授权提示", "xmark", action: access.dismiss)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 10).background(Color.ftTint)
        }
    }
}
