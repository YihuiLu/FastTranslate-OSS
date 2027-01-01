import SwiftUI
import AppKit

struct CaptionSetupView: View {
    @ObservedObject var session: CaptionSession
    @ObservedObject var models: LocalModelManager
    @ObservedObject var preferences: OnlineCaptionPreferences
    let start: () -> Void
    @AppStorage("preferCaptionGPU") private var preferGPU = true
    @AppStorage("captionAutoGain") private var autoGain = true
    @AppStorage("captionNoiseReduction") private var noiseReduction = true
    @AppStorage("captionAdvancedExpanded") private var advanced = false
    @AppStorage("captionAutoSave") private var autoSave = true
    @AppStorage("translationService") private var translationService = TranslationService.compatible
    @AppStorage("bailianWorkspace") private var workspace = ""
    @State private var microphones: [MicrophoneDevice] = []
    @State private var microphoneUID = ""
    @State private var bailianIssue: String?

    private var usesBailianASR: Bool {
        session.recognitionSource == .online && preferences.provider == .bailian
    }

    private var needsBailian: Bool {
        usesBailianASR || translationService != .compatible
    }

    private var audioRecipient: String {
        if session.recognitionSource == .local { return "声音仅在本机识别" }
        if usesBailianASR { return "声音发送至百炼" }
        return "声音发送至 " + (URL(string: preferences.endpoint)?.host ?? "自定义识别服务")
    }

    private var textRecipient: String {
        if translationService != .compatible { return "百炼" }
        return URL(string: Config.compatibleRoute.baseURL)?.host ?? "通用 API"
    }

    private var setupIssue: String? {
        if session.mode.usesMicrophone && microphoneUID.isEmpty { return "请选择可用麦克风或切换为「视频与媒体」" }
        if session.recognitionSource == .local && !models.isReady { return "需下载本地语音模型，或切换为线上识别" }
        if session.recognitionSource == .online && preferences.provider == .custom {
            if preferences.hasPendingChanges { return "请先保存或还原识别配置" }
            if preferences.credentialIssue != nil || (!preferences.needsUnlock && preferences.apiKey.isEmpty) { return "请配置线上识别服务" }
        }
        if needsBailian, let bailianIssue { return bailianIssue }
        if translationService == .compatible {
            let route = Config.compatibleRoute
            if !CompatibleAPI.validAddress(route.baseURL) || route.model.isEmpty { return "请先配置翻译服务" }
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("AI 同传")
                            .font(.system(size: 27, weight: .bold))
                        Spacer()
                        HStack(spacing: 13) {
                            Text("中文")
                            Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                            Text("英语")
                        }
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 9)
                        .background(Color.ftCanvas, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("自动中英互译")
                    }
                    HStack(spacing: 14) {
                        ForEach(CaptionAudioMode.allCases) { mode in modeButton(mode) }
                    }
                    audioSource
                        .padding(.horizontal, 17)
                        .frame(height: 56)
                        .background(Color.ftCanvas, in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.ftBorder))
                    if session.mode.usesMicrophone {
                        TimelineView(.periodic(from: .now, by: 3)) { _ in
                            if let warning = MicrophoneDevice.lidWarning(
                                mode: session.mode, selected: microphones.first { $0.id == microphoneUID }
                            ) {
                                Label(warning, systemImage: "exclamationmark.triangle.fill")
                                    .font(.callout)
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("caption-lid-warning")
                            }
                        }
                    }
                    optionsBar
                    if advanced {
                        detailedOptions
                    }
                }
                .frame(maxWidth: 840, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 30)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: advanced ? .infinity : 430)
            footer
                .frame(maxWidth: 840)
                .padding(.horizontal, 32)
                .padding(.bottom, 22)
        }
        .frame(maxHeight: .infinity)
        .background(Color.ftSurface)
        .onAppear {
            refreshMicrophones()
            refreshBailian()
            revealRequiredOptions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshMicrophones()
            refreshBailian()
        }
        .onChange(of: session.recognitionSource) { _ in revealRequiredOptions() }
        .onChange(of: workspace) { _ in refreshBailian() }
        .onChange(of: needsBailian) { _ in refreshBailian() }
        .onReceive(NotificationCenter.default.publisher(for: BailianCredential.didChange)) { _ in refreshBailian() }
        .onChange(of: preferences.showPendingChanges) { if $0 { advanced = true } }
        .onChange(of: session.mode) { _ in refreshMicrophones() }
    }

    private func revealRequiredOptions() {
        if session.recognitionSource == .local ? !models.isReady : (preferences.provider == .custom && (preferences.hasPendingChanges || (!preferences.needsUnlock && preferences.apiKey.isEmpty))) {
            advanced = true
        }
    }

    private func refreshBailian() {
        guard needsBailian else { return }
        do {
            _ = try QwenTranslation.host(workspace: workspace)
            try BailianCredential.checkPresence()
            bailianIssue = nil
        } catch { bailianIssue = error.localizedDescription }
    }

    private func modeButton(_ mode: CaptionAudioMode) -> some View {
        let selected = session.mode == mode
        return Button {
            session.mode = mode
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(selected ? Color.ftBlue : .secondary)
                        .frame(height: 26)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(selected ? Color.ftBlue : Color.secondary.opacity(0.45))
                }
                Text(mode.rawValue)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(selected ? Color.ftBlue : .primary)
                    .padding(.top, 10)
                Text(mode.sources)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 21)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.ftTint : Color.ftSurface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16)
                .strokeBorder(selected ? Color.ftBlue : Color.ftBorder, lineWidth: selected ? 1.6 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(mode.rawValue)，\(mode.sources)")
    }

    private var audioSource: some View {
        HStack(spacing: 11) {
            if session.mode.usesMicrophone {
                Image(systemName: "mic").foregroundStyle(Color.ftBlue).font(.system(size: 17))
                Picker("麦克风", selection: Binding(
                    get: { microphoneUID },
                    set: { id in
                        microphoneUID = id
                        Config.captionMicrophoneUID = id
                    }
                )) {
                    if microphoneUID.isEmpty {
                        Text(microphones.isEmpty ? "未找到麦克风" : "请选择麦克风").tag("")
                    }
                    ForEach(microphones) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .disabled(microphones.isEmpty)
                .frame(maxWidth: 290)
                FTIconButton("刷新麦克风列表", "arrow.clockwise") { refreshMicrophones() }
                Spacer(minLength: 0)
                if session.mode.usesSystemAudio {
                    Label("电脑声音", systemImage: "speaker.wave.2").foregroundStyle(.secondary)
                    Divider().frame(height: 17)
                }
                Toggle("自动增益", isOn: $autoGain)
                    .help("自动调节人声强弱，不修改系统麦克风音量")
                Toggle("室内降噪", isOn: $noiseReduction)
                    .help("降低麦克风的低频轰鸣和持续底噪，保留会议系统声音")
            } else {
                Label("电脑播放的声音", systemImage: "speaker.wave.2")
                    .foregroundStyle(Color.ftBlue)
                Spacer()
                Text("不打开麦克风 · 需要系统音频录制权限").foregroundStyle(.secondary)
            }
        }
        .controlSize(.small)
        .toggleStyle(.switch)
    }

    private var optionsBar: some View {
        HStack(spacing: 14) {
            Image(systemName: "book").foregroundStyle(.secondary)
            TranslationProfilePicker().labelsHidden().frame(width: 113)
            Picker("识别方式", selection: $session.recognitionSource) {
                ForEach(CaptionRecognitionSource.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 165)
            Button {
                advanced.toggle()
            } label: {
                Label(advanced ? "收起选项" : "同传选项", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Color.ftBlue)
            .help("切换识别模型、翻译服务、长句预译、上下文与静音自动停止")
            Spacer(minLength: 4)
            Toggle("自动保存记录", isOn: $autoSave)
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("仅将双语文字和质量数据保存在本机。关闭后可在结束时手动保存。")
        }
        .padding(.vertical, 4)
    }

    private var detailedOptions: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 24) {
                TranslationServicePicker()
                Button { (NSApp.delegate as? AppDelegate)?.configureService() } label: {
                    Label("服务与密钥", systemImage: "key")
                }.buttonStyle(.link)
            }
            if session.recognitionSource == .local {
                localModel
            } else {
                OnlineCaptionFields(preferences: preferences)
            }
            Divider()
            HStack(spacing: 20) {
                CaptionTranslationOptions()
                Spacer()
                CaptionIdlePicker(session: session).frame(width: 208)
            }
            Text("长句预译会在定稿前额外翻译稳定片段。上下文翻译最多附带最近 90 秒内的三组句对。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .captionSurface()
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 11) {
            Divider()
            HStack(spacing: 14) {
                if let issue = setupIssue {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                        .help(issue)
                } else {
                    Label(session.recognitionSource == .local ? models.selectedModel.displayName : (usesBailianASR ? "百炼语音" : "自定义语音"),
                          systemImage: session.recognitionSource == .local ? "internaldrive" : "cloud")
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    Text(translationService.title).lineLimit(1)
                }
                Button { (NSApp.delegate as? AppDelegate)?.configureService() } label: {
                    Label("设置服务", systemImage: "gearshape")
                }.buttonStyle(.link).fixedSize()
                Spacer()
                CaptionControlButton(action: .start, perform: start)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.top, 7)
            HStack(alignment: .top) {
                Text("\(audioRecipient)。文字、预译及上下文发送至 \(textRecipient)，实际费用按服务商计费。"
                     + (session.mode.usesSystemAudio ? "电脑声音可能包含通知。" : ""))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                CaptionCostButton()
            }
            .font(.callout)
        }
    }

    private func refreshMicrophones() {
        guard session.mode.usesMicrophone else { return }
        microphones = LiveAudioCapture.availableMicrophones()
        microphoneUID = MicrophoneDevice.preferredUID(in: microphones, configured: Config.captionMicrophoneUID)
    }

    private var localModel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 22) {
                Picker("识别模型", selection: Binding(
                    get: { models.selectedModel },
                    set: { models.selectModel($0) }
                )) {
                    ForEach(LocalSpeechModel.availableModels) { model in
                        Text("\(model.displayName) · \(model.sizeLabel)").tag(model)
                    }
                }
                .disabled(models.isDownloading)
                if models.selectedModel != .qwen3ASR {
                    Toggle("优先使用 Metal GPU", isOn: $preferGPU)
                        .controlSize(.small)
                        .toggleStyle(.switch)
                }
            }
            modelStatus
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        switch models.state {
        case .ready:
            Label("本地模型已就绪", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Color.captionAccent)
        case .downloading(let progress):
            HStack {
                ProgressView(value: progress)
                Text("\(Int(progress * 100))%").monospacedDigit()
                Button("取消下载", role: .cancel) { models.cancelDownload() }
            }
        case .notDownloaded:
            HStack {
                Text("开始前请下载识别模型").foregroundStyle(.secondary)
                Button("下载模型（\(models.selectedModel.sizeLabel)）", action: downloadModel)
            }
        case .failed(let message):
            HStack {
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                Button("重试下载", action: downloadModel)
            }
        }
    }

    private func downloadModel() {
        Task {
            do { try await models.download() }
            catch { session.errorMessage = error.localizedDescription }
        }
    }
}

private extension View {
    func captionSurface() -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 15)
            .background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.075)))
    }
}

struct OnlineCaptionFields: View {
    @ObservedObject var preferences: OnlineCaptionPreferences
    @State private var confirmRemoval = false
    @AppStorage("bailianWorkspace") private var workspace = ""
    @State private var credentialStatus = ""
    @State private var ready = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Picker("识别服务", selection: $preferences.provider) {
                    Text("百炼 · Qwen3-ASR").tag(OnlineRecognitionProvider.bailian)
                    Text("自定义 · 兼容接口").tag(OnlineRecognitionProvider.custom)
                }
                .frame(maxWidth: 310, alignment: .leading)
                if preferences.provider == .bailian {
                    Label(credentialStatus, systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(ready ? Color.captionAccent : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                        .onAppear(perform: refreshCredential)
                        .onChange(of: workspace) { _ in refreshCredential() }
                        .onReceive(NotificationCenter.default.publisher(for: BailianCredential.didChange)) { _ in
                            refreshCredential()
                        }
                }
            }
            if preferences.provider == .bailian {
                if let url = try? OnlineCaptionConfiguration.realtimeEndpoint(workspace: workspace) {
                    Text("\(OnlineCaptionConfiguration.realtimeModel)  ·  wss://\(url.host ?? "")\(url.path)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
            } else if preferences.needsUnlock {
                HStack(spacing: 12) {
                    Label("已保存自定义密钥", systemImage: "lock")
                        .font(.callout)
                    Text(URL(string: preferences.endpoint)?.host ?? "自定义识别服务")
                        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Spacer()
                    Button(preferences.unlocking ? "正在解锁…" : "解锁编辑") {
                        Task { await preferences.unlock() }
                    }.disabled(preferences.unlocking)
                }
                Text("开始同传或测试连接时会读取此地址绑定的密钥。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                TextField("WebSocket 地址", text: $preferences.endpoint, prompt: Text("wss://…/api-ws/v1/inference"))
                    .accessibilityLabel("线上识别 WebSocket 地址")
                HStack {
                    TextField("线上模型名称", text: $preferences.model)
                    SecureField("线上识别 API Key", text: $preferences.apiKey)
                }
                HStack(spacing: 10) {
                    if let issue = preferences.credentialIssue {
                        Text(issue).foregroundStyle(.orange)
                        Button("重试钥匙串") { Task { await preferences.retryCredential() } }
                            .disabled(preferences.unlocking)
                    } else if preferences.hasPendingChanges {
                        Button("保存识别配置", action: preferences.save)
                        Button("还原", action: preferences.restore)
                        Text(preferences.error ?? "请保存或还原后再开始同传。更换地址需重新输入密钥。")
                            .foregroundStyle(.orange)
                    } else if !preferences.apiKey.isEmpty {
                        if let error = preferences.error {
                            Text(error).foregroundStyle(.orange)
                        } else {
                            Label("自定义识别密钥已保存到钥匙串", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(Color.captionAccent)
                        }
                        Button("移除密钥…", role: .destructive) { confirmRemoval = true }
                            .confirmationDialog("移除自定义识别密钥？", isPresented: $confirmRemoval) {
                                Button("移除密钥", role: .destructive, action: preferences.removeKey)
                            }
                    } else {
                        Text("填写识别地址、模型和密钥后保存。").foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
        }
        .textFieldStyle(.roundedBorder)
        .alert("自定义识别配置尚未保存", isPresented: $preferences.showPendingChanges) {
            Button("返回修改", role: .cancel) {}
        } message: {
            Text("请先保存或还原配置，再开始同传。")
        }
    }

    private func refreshCredential() {
        do {
            _ = try OnlineCaptionConfiguration.realtimeEndpoint(workspace: workspace)
            try BailianCredential.checkPresence()
            credentialStatus = "已保存百炼密钥，启动时从钥匙串读取"
            ready = true
        } catch {
            credentialStatus = error.localizedDescription
            ready = false
        }
    }
}

@MainActor
final class OnlineCaptionPreferences: ObservableObject {
    private static let providerKey = "onlineRecognitionProvider"
    private let defaults: UserDefaults
    private let credentials: ServiceCredentials
    private var saved: ServiceCredentials.Snapshot
    @Published var provider: OnlineRecognitionProvider {
        didSet { defaults.set(provider.rawValue, forKey: Self.providerKey) }
    }
    @Published var endpoint: String {
        didSet {
            guard endpoint != oldValue else { return }
            // Only restore the saved credential at its exact original endpoint. / 仅在恢复原地址时回填对应的密钥。
            apiKey = endpoint == saved.endpoint ? saved.key : ""
        }
    }
    @Published var model: String { didSet { error = nil } }
    @Published var apiKey: String { didSet { error = nil } }
    @Published private(set) var error: String?
    @Published private(set) var credentialIssue: String?
    @Published var showPendingChanges = false
    @Published private(set) var needsUnlock: Bool
    @Published private(set) var unlocking = false

    var hasPendingChanges: Bool {
        provider == .custom && (endpoint != saved.endpoint || model != saved.model || apiKey != saved.key)
    }

    convenience init() {
        self.init(defaults: .standard, fallback: Config.defaultRecognitionProvider, credentials: Config.credentials)
    }

    init(defaults: UserDefaults, fallback: OnlineRecognitionProvider, credentials: ServiceCredentials) {
        self.defaults = defaults
        self.credentials = credentials
        provider = OnlineRecognitionProvider(rawValue: defaults.string(forKey: Self.providerKey) ?? "") ?? fallback
        // Keep the unused custom credential sealed while browsing the built-in service.
        // 浏览内置服务时不读取未选中的自定义密钥。
        let purpose = CredentialPurpose.recognition
        let address = defaults.string(forKey: purpose.endpointKey) ?? ""
        let modelName = defaults.string(forKey: purpose.modelKey) ?? ""
        saved = ServiceCredentials.Snapshot(endpoint: address, model: modelName, key: "", issue: nil)
        endpoint = address
        model = modelName
        apiKey = ""
        needsUnlock = defaults.object(forKey: purpose.referenceKey) != nil
            || defaults.object(forKey: purpose.legacyKey) != nil
            || defaults.object(forKey: purpose.cleanupKey) != nil
    }

    func unlock() async {
        guard provider == .custom, needsUnlock, !unlocking else { return }
        unlocking = true
        defer { unlocking = false }
        let stored = await Task.detached(priority: .userInitiated) { [credentials] in
            credentials.unlock(.recognition)
        }.value
        guard provider == .custom, !Task.isCancelled else { return }
        apply(stored)
    }

    func retryCredential() async {
        guard provider == .custom, !unlocking, credentialIssue != nil else { return }
        unlocking = true
        defer { unlocking = false }
        let stored = await Task.detached(priority: .userInitiated) { [credentials] in
            credentials.unlock(.recognition)
        }.value
        guard provider == .custom, !Task.isCancelled else { return }
        apply(stored)
    }

    func restore() {
        guard !needsUnlock else { return }
        apply(credentials.snapshot(.recognition))
    }

    private func apply(_ stored: ServiceCredentials.Snapshot) {
        saved = stored
        needsUnlock = false
        credentialIssue = saved.issue
        endpoint = saved.endpoint
        model = saved.model
        apiKey = saved.key
    }

    func save() {
        guard hasPendingChanges, !needsUnlock, credentialIssue == nil else { return }
        do {
            let config = try OnlineCaptionConfiguration(endpoint: endpoint, model: model, apiKey: apiKey)
            try credentials.save(.recognition, endpoint: config.endpoint.absoluteString, model: config.model, key: config.apiKey)
            restore()
        } catch {
            credentialIssue = credentials.snapshot(.recognition).issue
            self.error = error.localizedDescription
        }
    }

    func removeKey() {
        guard !needsUnlock else { return }
        do {
            try credentials.save(.recognition, endpoint: saved.endpoint, model: saved.model, key: "")
            restore()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
