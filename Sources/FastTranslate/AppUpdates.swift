import SwiftUI

enum UpdateEvent: String { case first, active, upgrade }

struct UpdateSchedule {
    let defaults: UserDefaults

    var automatic: Bool {
        get { defaults.object(forKey: "automaticUpdateChecks") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "automaticUpdateChecks") }
    }

    func begin(manual: Bool, now: Date) -> Bool {
        if manual { return true }
        guard automatic else { return false }
        if let last = defaults.object(forKey: "lastUpdateCheckAttempt") as? Date, now.timeIntervalSince(last) < 86400 {
            return false
        }
        defaults.set(now, forKey: "lastUpdateCheckAttempt")
        return true
    }

    func reserveEvent(manual: Bool, now: Date, version: String) -> UpdateEvent? {
        guard automatic, !manual else { return nil }
        if let last = defaults.object(forKey: "lastUpdateEventAttempt") as? Date,
           Calendar.current.isDate(last, inSameDayAs: now) { return nil }
        defaults.set(now, forKey: "lastUpdateEventAttempt")
        guard let previous = defaults.string(forKey: "lastReportedAppVersion") else { return .first }
        return previous == version ? .active : .upgrade
    }

    func reported(version: String) { defaults.set(version, forKey: "lastReportedAppVersion") }
}

@MainActor
final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()
    private let schedule = UpdateSchedule(defaults: .standard)
    private let installed: String
    private let cacheKey = "lastSignedUpdateFeed"
    private var automaticTask: Task<Void, Never>?
    private var started = false
    lazy var acceptsImage = UpdateManifest.acceptsPublicDMG
    @Published private(set) var available: UpdateManifest?
    @Published private(set) var busy = false
    @Published private(set) var message = ""
    @Published var automatic: Bool {
        didSet {
            schedule.automatic = automatic
            if !automatic { automaticTask?.cancel() }
        }
    }

    private init() {
        installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        automatic = schedule.automatic
        if let cached = schedule.defaults.data(forKey: cacheKey) {
            available = try? UpdateManifest.newer(cached, than: installed)
        }
    }

    static func interactive(bundleID: String?, arguments: [String], environment: [String: String]) -> Bool {
        bundleID == "com.local.fasttranslate" && arguments.dropFirst().allSatisfy { $0.hasPrefix("-psn_") }
            && environment["XCTestConfigurationFilePath"] == nil && environment["XCTestBundlePath"] == nil
            && environment["FASTTRANSLATE_SMOKE_TEST"] == nil
    }

    func start() {
        started = Self.interactive(bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments,
                                   environment: ProcessInfo.processInfo.environment)
        check(manual: false)
    }

    func check(manual: Bool) {
        guard started else {
            if manual { message = "此启动方式不检查更新，请从「应用程序」重新打开 FastTranslate。" }
            return
        }
        guard !busy, UpdateVersion(installed) != nil, schedule.begin(manual: manual, now: Date()) else { return }
        busy = true
        message = "正在检查更新…"
        let task = Task {
            defer { busy = false; automaticTask = nil }
            do {
                let data = try await UpdateTransport.check()
                try Task.checkCancellation()
                available = try UpdateManifest.newer(data, than: installed)
                if available != nil { schedule.defaults.set(data, forKey: cacheKey) }
                else { schedule.defaults.removeObject(forKey: cacheKey) }
                message = available == nil ? "当前已是最新版本。" : ""
                if let event = schedule.reserveEvent(manual: manual, now: Date(), version: installed) {
                    try? await report(event)
                }
            } catch {
                message = Task.isCancelled ? "" : "未能获取或验证更新信息，请稍后重试。"
            }
        }
        if !manual { automaticTask = task }
    }

    private func report(_ event: UpdateEvent) async throws {
        try Task.checkCancellation()
        try await UpdateTransport.count(event, version: installed)
        schedule.reported(version: installed)
    }

    func download() {
        guard started, let available, acceptsImage, !busy, !CaptionWindowController.shared.session.locksModels else { return }
        busy = true
        message = "正在下载安装包并校验…"
        Task {
            defer { busy = false }
            do {
                let image = try await UpdateTransport.download(available)
                guard !CaptionWindowController.shared.session.locksModels else {
                    try? FileManager.default.removeItem(at: image.deletingLastPathComponent())
                    message = "同传进行中，未打开安装包。请在结束后重试。"
                    return
                }
                if NSWorkspace.shared.open(image) {
                    message = "已验证并打开磁盘映像。请先保存记录、退出应用，再手动拖到「应用程序」替换。"
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([image])
                    message = "已验证安装包，请从访达手动打开。"
                }
            } catch {
                message = "下载或校验失败，未打开安装包。请稍后重试。"
            }
        }
    }
}

struct UpdateSettings: View {
    @ObservedObject private var updates = AppUpdates.shared
    @ObservedObject private var session = CaptionWindowController.shared.session

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle("自动检查更新", isOn: $updates.automatic)
                Spacer()
                Button("检查更新") { updates.check(manual: true) }.disabled(updates.busy)
            }
            Text("每 24 小时最多自动检查一次。成功后仅统计平台、版本和首次启动、升级或活跃事件，不含设备标识或翻译内容。关闭后停止统计，手动检查不计数。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let release = updates.available {
                HStack {
                    Text("发现新版本 \(release.tag)").fontWeight(.semibold)
                    Spacer()
                    Link("发行说明 ↗", destination: release.releasePage)
                    if updates.acceptsImage {
                        Button("下载并打开安装包") { updates.download() }
                            .disabled(updates.busy || session.locksModels)
                    }
                }
                if !updates.acceptsImage {
                    Text("本机签名版或自定义构建请沿用原构建方式更新，避免替换签名或丢失本地运行时。")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if session.locksModels {
                    Text("请结束同传后再下载。").foregroundStyle(.secondary)
                }
            }
            if !updates.message.isEmpty { Text(updates.message).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
