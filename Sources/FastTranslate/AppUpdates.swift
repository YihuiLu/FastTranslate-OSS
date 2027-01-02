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

    func shouldNotify(_ tag: String, now: Date) -> Bool {
        guard automatic, defaults.string(forKey: "skippedUpdate") != tag else { return false }
        guard defaults.string(forKey: "deferredUpdate") == tag,
              let until = defaults.object(forKey: "deferredUpdateUntil") as? Date else { return true }
        return now >= until
    }

    func deferUpdate(_ tag: String, now: Date) {
        defaults.set(tag, forKey: "deferredUpdate")
        defaults.set(now.addingTimeInterval(86400), forKey: "deferredUpdateUntil")
    }

    func skip(_ tag: String) { defaults.set(tag, forKey: "skippedUpdate") }
}

@MainActor
final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()
    private let schedule = UpdateSchedule(defaults: .standard)
    private let installed: String
    private let installedTag: String?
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
            if !automatic {
                automaticTask?.cancel()
                available = nil
            }
        }
    }

    private init() {
        installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        installedTag = Bundle.main.object(forInfoDictionaryKey: "FTReleaseTag") as? String
        automatic = schedule.automatic
        if let cached = schedule.defaults.data(forKey: cacheKey) {
            if let candidate = try? UpdateManifest.newer(cached, than: installed, installedTag: installedTag),
               schedule.shouldNotify(candidate.tag, now: Date()) { available = candidate }
        }
    }

    var notification: UpdateManifest? {
        guard let available, !CaptionWindowController.shared.session.locksModels,
              schedule.shouldNotify(available.tag, now: Date()) else { return nil }
        return available
    }

    func dismiss(skip: Bool) {
        guard let tag = available?.tag else { return }
        if skip { schedule.skip(tag) } else { schedule.deferUpdate(tag, now: Date()) }
        available = nil
        message = skip ? "已跳过本版。手动检查可再次查看。" : "将在 24 小时后再次提醒。"
    }

    static func interactive(bundleID: String?, arguments: [String], environment: [String: String]) -> Bool {
        bundleID == "com.local.fasttranslate" && arguments.dropFirst().allSatisfy { $0.hasPrefix("-psn_") }
            && environment["XCTestConfigurationFilePath"] == nil && environment["XCTestBundlePath"] == nil
            && environment["FASTTRANSLATE_SMOKE_TEST"] == nil
    }

    func start() {
        started = Self.interactive(bundleID: Bundle.main.bundleIdentifier, arguments: CommandLine.arguments,
                                   environment: ProcessInfo.processInfo.environment)
        switch ProcessInfo.processInfo.environment["FASTTRANSLATE_UPDATE_RESULT"] {
        case "installed": message = "更新完成，已重新启动。"
        case "restored": message = "未能启动新版，已恢复原版。请检查系统的安装提示。"
        default: check(manual: false)
        }
    }

    func check(manual: Bool) {
        guard started else {
            if manual { message = "此启动方式不检查更新，请从「应用程序」重新打开 FastTranslate。" }
            return
        }
        guard !busy, manual || !CaptionWindowController.shared.session.locksModels,
              UpdateVersion(installed, tag: installedTag) != nil, schedule.begin(manual: manual, now: Date()) else { return }
        busy = true
        message = "正在检查更新…"
        let task = Task {
            defer { busy = false; automaticTask = nil }
            do {
                let data = try await UpdateTransport.check()
                try Task.checkCancellation()
                let candidate = try UpdateManifest.newer(data, than: installed, installedTag: installedTag)
                if candidate != nil { schedule.defaults.set(data, forKey: cacheKey) }
                else { schedule.defaults.removeObject(forKey: cacheKey) }
                available = candidate.flatMap { manual || schedule.shouldNotify($0.tag, now: Date()) ? $0 : nil }
                message = candidate == nil ? "当前已是最新版本。" : ""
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

    private func readyToRestart(editingService: () -> Bool) -> Bool {
        let session = CaptionWindowController.shared.session
        if session.locksModels || session.hasUnfinishedTranslations || session.hasUnsavedTranscript {
            message = "请结束同传，等翻译完成并保存记录后再更新。"
        } else if case .downloading = LocalModelManager.shared.state {
            message = "请等待模型下载完成后再更新。"
        } else if !ManualDraft.shared.canRestartForUpdate {
            message = "请等待原文草稿保存完成。若保存失败或已关闭草稿，请先复制并清空原文。"
        } else if editingService() {
            message = "请先在「服务与密钥」中完成配置或保存更改。"
        } else { return true }
        return false
    }

    func install(editingService: @escaping () -> Bool) {
        guard started, let release = available, !busy, readyToRestart(editingService: editingService) else { return }
        let app = Bundle.main.bundleURL
        let isPublic = acceptsImage
        let mayReplace = UpdateInstaller.canReplace(app)
        guard isPublic || mayReplace else {
            message = "当前目录无法替换应用。请退出并将定制版移至可写的「应用程序」目录后再试。"
            return
        }
        busy = true
        message = isPublic ? "正在下载并校验安装包…" : "正在核对本机签名和运行环境…"
        Task {
            defer { busy = false }
            do {
                let image = isPublic ? try await UpdateTransport.download(release) : nil
                if !mayReplace, let package = image {
                    guard readyToRestart(editingService: editingService) else {
                        try? FileManager.default.removeItem(at: package.deletingLastPathComponent())
                        return
                    }
                    NSWorkspace.shared.open(package)
                    message = "当前目录无法自动替换。请退出应用，将已验证的新版拖入「应用程序」。"
                    return
                }
                let package = image
                defer { if let package { try? FileManager.default.removeItem(at: package.deletingLastPathComponent()) } }
                message = "正在准备更新，原版将保留到新版启动成功。"
                let pair = try await Task.detached {
                    try UpdateInstaller.prepare(app: app, release: release, publicImage: package)
                }.value
                guard readyToRestart(editingService: editingService) else { pair.discard(app: app); return }
                do { try UpdateInstaller.handoff(pair) }
                catch { pair.discard(app: app); throw error }
                NSApp.terminate(nil)
            } catch UpdateInstallError.missingLocal {
                message = "该版本的本机定制包尚未就绪。请先在本机生成同签名包，再点击「核对并更新」。"
            } catch UpdateInstallError.signature {
                message = "签名、版本或本地运行环境不匹配，已保留当前应用。"
            } catch {
                message = "更新未完成。请检查网络、磁盘空间和应用所在目录权限后重试。"
            }
        }
    }
}

struct UpdateBanner: View {
    @ObservedObject private var updates = AppUpdates.shared
    @ObservedObject private var session = CaptionWindowController.shared.session
    @ObservedObject private var settings = SettingsNavigation.shared

    var body: some View {
        if !session.locksModels, let release = updates.notification {
            HStack(spacing: 14) {
                Label("新版 \(release.tag) 已可用", systemImage: "arrow.down.circle.fill")
                    .fontWeight(.semibold).foregroundStyle(Color.ftBlue)
                Spacer()
                Button("明天提醒") { updates.dismiss(skip: false) }.buttonStyle(.borderless)
                Button("查看更新") {
                    settings.section = .support
                    (NSApp.delegate as? AppDelegate)?.openSettings()
                }.buttonStyle(.borderedProminent)
            }.padding(.horizontal, 22).padding(.vertical, 8).background(Color.ftTint).disabled(updates.busy)
        }
    }
}

struct UpdateSettings: View {
    let editingService: () -> Bool
    @ObservedObject private var updates = AppUpdates.shared
    @ObservedObject private var session = CaptionWindowController.shared.session

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle("自动检查更新", isOn: $updates.automatic)
                Spacer()
                if updates.busy { ProgressView().controlSize(.small) }
                Button("检查更新") { updates.check(manual: true) }.disabled(updates.busy)
            }
            Text("每 24 小时最多自动检查一次。成功后仅统计平台、版本和首次启动、升级或活跃事件，不含设备标识或翻译内容。关闭后停止统计，手动检查不计数。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let release = updates.available {
                Divider()
                HStack {
                    Text("发现新版本 \(release.tag)").fontWeight(.semibold)
                    Spacer()
                    Link("发行说明 ↗", destination: release.releasePage)
                }
                if let notes = release.notes, !notes.isEmpty {
                    Text(verbatim: notes).fixedSize(horizontal: false, vertical: true)
                }
                if !updates.acceptsImage {
                    Text("本机定制版只安装已在本机准备、签名和运行环境均匹配的应用包。")
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(session.locksModels ? "请结束同传并保存记录后再更新。" : "更新后将自动重启。请先保存需要保留的译文。")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button(updates.acceptsImage ? "立即更新" : "核对并更新") {
                        updates.install(editingService: editingService)
                    }.buttonStyle(.borderedProminent).disabled(session.locksModels)
                    Button("明天提醒") { updates.dismiss(skip: false) }
                    Button("跳过本版") { updates.dismiss(skip: true) }.buttonStyle(.borderless)
                }.disabled(updates.busy)
            }
            if !updates.message.isEmpty { Text(updates.message).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
