import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    private struct AppChoice: Identifiable {
        let id: String
        let name: String
    }

    @ObservedObject var benchmark: BenchmarkSession
    @ObservedObject private var draft = ManualDraft.shared
    @State private var credentialIssue: String?
    @State private var baseURL = Config.compatibleRoute.baseURL
    @State private var model = Config.compatibleRoute.model
    @State private var apiKey = ""
    @State private var savedAPI: CompatibleAPI?
    @State private var fetchingKey = false
    @AppStorage("credential.compatible.reference") private var compatibleReference = ""
    @AppStorage("translationService") private var translationService = TranslationService.compatible
    @AppStorage("bailianWorkspace") private var bailianWorkspace = ""
    @ObservedObject private var access = BailianAccess.shared
    @State private var bailianKey = ""
    @State private var bailianKeySaved = false
    @State private var testingBailian = false
    @State private var bailianMessage: String?
    @State private var bailianError = false
    @State private var targetLanguage = Config.targetLanguage
    @State private var uiScale = Config.uiScale
    @ObservedObject private var profiles = TranslationProfiles.shared
    @AppStorage("selectionShortcut") private var shortcut = SelectionShortcut.off
    @State private var shortcutError: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    @State private var availableModels: [String] = []
    @State private var fetchingModels = false
    @State private var fetchError: String?
    @State private var testingConnection = false
    @State private var testMessage: String?
    @State private var testSucceeded = false
    @State private var settingsError: String?
    @State private var installedApps: [AppChoice] = []
    @State private var copyCaptureApps = Config.copyCaptureApplicationIDs

    private let knownApps = [
        AppChoice(id: "com.tencent.xinWeChat", name: "微信"),
        AppChoice(id: "com.apple.Safari", name: "Safari"),
        AppChoice(id: "com.google.Chrome", name: "Google Chrome"),
        AppChoice(id: "com.microsoft.edgemac", name: "Microsoft Edge"),
        AppChoice(id: "org.mozilla.firefox", name: "Firefox"),
        AppChoice(id: "company.thebrowser.Browser", name: "Arc"),
        AppChoice(id: "com.apple.dt.Xcode", name: "Xcode"),
        AppChoice(id: "com.microsoft.VSCode", name: "Visual Studio Code"),
        AppChoice(id: "com.todesktop.230313mzl4w4u92", name: "Cursor"),
    ]

    @ObservedObject private var navigation = SettingsNavigation.shared
    @AppStorage("enabled") private var enabled = true
    @AppStorage("triggerMode") private var trigger = TriggerMode.auto
    @AppStorage("captionAutoSave") private var captionAutoSave = true
    @State private var confirmRemoval = false
    @State private var confirmDelete = false

    private var draftChanged: Bool {
        apiKey != (savedAPI?.apiKey ?? "") || model != Config.compatibleRoute.model || baseURL != Config.compatibleRoute.baseURL
    }

    private func loadCompatible() {
        guard !fetchingKey else { return }
        fetchingKey = true
        Task { @MainActor in
            let saved = await Task.detached {
                let saved = Config.credentials.unlock(.compatible)
                return CompatibleAPI(baseURL: saved.endpoint, model: saved.model, apiKey: saved.key, credentialIssue: saved.issue)
            }.value
            fetchingKey = false
            credentialIssue = saved.credentialIssue
            guard credentialIssue == nil else { return }
            savedAPI = saved
            apiKey = saved.apiKey
            model = saved.model
            baseURL = saved.baseURL
            testMessage = nil
            fetchError = nil
        }
    }

    private func saveCompatible() {
        let address = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard CompatibleAPI.validAddress(address) else {
            testMessage = "请输入完整的 HTTPS 接口地址。本机回环服务也可使用 HTTP。"
            testSucceeded = false
            return
        }
        baseURL = address
        apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let draft = CompatibleAPI(baseURL: baseURL, model: model, apiKey: apiKey)
            try Config.saveCompatibleAPI(draft)
            savedAPI = draft
            credentialIssue = nil
        } catch {
            credentialIssue = Config.compatibleCredentialIssue
            testSucceeded = false
            testMessage = error.localizedDescription
            return
        }
        testSucceeded = true
        testMessage = apiKey.isEmpty ? "配置已保存，未设置密钥" : "配置已保存，可以测试连接"
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("设置").font(.title.bold()).padding(.leading, 12).padding(.bottom, 15)
                ForEach(SettingsSection.allCases) { section in
                    let selected = navigation.section == section
                    Button {
                        navigation.section = section
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.icon).frame(width: 19)
                            Text(section.rawValue).fontWeight(selected ? .semibold : .regular)
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(height: 39)
                        .foregroundStyle(selected ? Color.ftBlue : .primary)
                        .background(selected ? Color.ftTint : .clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
                Button {
                    (NSApp.delegate as? AppDelegate)?.openManualTranslation()
                } label: { Label("打开文本翻译", systemImage: "arrow.up.right.square") }
                    .buttonStyle(.borderless).padding(.leading, 10)
            }
            .padding(18).frame(width: 210).background(Color.ftCanvas)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(navigation.section.rawValue).font(.title2.bold()).padding(.horizontal, 24).padding(.top, 22)
                if navigation.section == .estimate {
                    CostEstimateView()
                } else {
                Form {
                    switch navigation.section {
                    case .services: services
                    case .estimate: EmptyView()
                    case .profiles: terminology
                    case .selection: selection
                    case .benchmark: BenchmarkView(benchmark: benchmark)
                    case .captions: captions
                    case .general: general
                    }
                }
                .id(navigation.section)
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 734, minHeight: 470)
        .background(Color.ftCanvas)
        .confirmationDialog("移除百炼密钥？", isPresented: $confirmRemoval) {
            Button("移除密钥", role: .destructive, action: removeBailianKey)
        }
        .confirmationDialog("删除当前自定义配置及其术语？", isPresented: $confirmDelete) {
            Button("删除配置", role: .destructive) { profiles.removeCurrent() }
        }
        .onDisappear { benchmark.stop() }
        .onChange(of: translationService) { _ in bailianMessage = nil }
        .onChange(of: bailianWorkspace) { _ in bailianMessage = nil }
        .onReceive(NotificationCenter.default.publisher(for: BailianCredential.didChange)) { _ in
            access.reset()
            if benchmark.service != .compatible { benchmark.stop() }
        }
        .onAppear {
            refreshShortcut()
            copyCaptureApps = Config.copyCaptureApplicationIDs
            let known = Dictionary(uniqueKeysWithValues: knownApps.map { ($0.id, $0.name) })
            installedApps = Config.configuredApplicationIDs.union(known.keys).compactMap { id in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                return AppChoice(id: id, name: known[id] ?? url.deletingPathExtension().lastPathComponent)
            }
            sortInstalledApps()
        }
    }

    @ViewBuilder private var services: some View {
        let saved = Config.compatibleRoute
        ServiceRoutingControls(
            compatibleReady: !compatibleReference.isEmpty && !saved.model.isEmpty && CompatibleAPI.validAddress(saved.baseURL),
            bailianReady: bailianKeySaved && (try? QwenTranslation.host(workspace: bailianWorkspace)) != nil
        )
        if translationService == .compatible {
            compatibleForm
            bailianForm
        } else {
            bailianForm
            compatibleForm
        }
        Section("实时语音识别") {
            RecognitionCheckView(preferences: CaptionWindowController.shared.onlinePreferences)
        }
    }

    @ViewBuilder private var compatibleForm: some View {
        Section("通用 API（OpenAI 兼容接口）") {
            Text("支持完整的 /chat/completions 地址，也可填到 /v1。密钥保存在本机钥匙串。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let issue = credentialIssue {
                Label(issue, systemImage: "key").foregroundStyle(.orange)
                Button("重试钥匙串") { loadCompatible() }.disabled(fetchingKey)
            } else if savedAPI == nil && !compatibleReference.isEmpty {
                LabeledContent("已保存接口", value: URL(string: baseURL)?.host ?? "检查接口地址")
                LabeledContent("模型", value: model)
                Button(fetchingKey ? "正在等待钥匙串…" : "编辑或测试通用 API") { loadCompatible() }
                    .disabled(fetchingKey)
            } else {
                compatibleEditor
            }
        }
    }

    @ViewBuilder private var compatibleEditor: some View {
            TextField("接口地址", text: Binding(
                get: { baseURL },
                set: { address in
                    guard address != baseURL else { return }
                    apiKey = address == savedAPI?.baseURL ? savedAPI?.apiKey ?? "" : ""
                    baseURL = address
                    availableModels = []
                    testMessage = nil
                    fetchError = nil
                }
            ), prompt: Text("https://…/v1"))
            SecureField("API Key", text: $apiKey)
            HStack {
                TextField("模型", text: $model)
                if !availableModels.isEmpty {
                    Menu("选择模型") {
                        ForEach(availableModels, id: \.self) { name in
                            Button(name) { model = name }
                        }
                    }.fixedSize()
                }
            }
            if draftChanged {
                Text("当前仍使用上次保存的配置。更换地址后请重新输入密钥。").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Button("保存配置", action: saveCompatible).disabled(credentialIssue != nil || !draftChanged || testingConnection || fetchingModels)
                if draftChanged {
                    Button("还原") {
                        baseURL = Config.compatibleRoute.baseURL
                        apiKey = savedAPI?.apiKey ?? ""
                        model = Config.compatibleRoute.model
                        testMessage = nil
                        fetchError = nil
                    }
                }
                Button(fetchingModels ? "获取中…" : "获取模型", action: fetchModels)
                    .disabled(draftChanged || apiKey.isEmpty || fetchingModels || testingConnection)
                Button(testingConnection ? "测试中…" : "测试翻译", action: testConnection)
                    .disabled(draftChanged || apiKey.isEmpty || testingConnection || fetchingModels || model.isEmpty)
            }
            if let fetchError {
                Text(fetchError)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            if let testMessage, !draftChanged || !testSucceeded {
                Text(testMessage)
                    .font(.caption)
                    .foregroundColor(testSucceeded ? .green : .red)
            }
    }

    @ViewBuilder private var bailianForm: some View {
        Section("阿里云百炼") {
            Text("翻译、对话和线上识别可共用北京地域密钥。直连百炼，FastTranslate 不加价。")
                .font(.caption).foregroundStyle(.secondary)
            TextField("业务空间 ID", text: $bailianWorkspace, prompt: Text("可选"))
            SecureField(bailianKeySaved ? "已保存密钥，可输入新密钥" : "百炼 API Key", text: $bailianKey)
                .disabled(testingBailian || access.waiting)
                .onSubmit { if !bailianKey.isEmpty { saveBailianKey() } }
                .onAppear { bailianKeySaved = (try? BailianCredential.checkPresence()) != nil }
            HStack {
                Button("保存到钥匙串", action: saveBailianKey)
                    .disabled(bailianKey.isEmpty || testingBailian)
                Button(testingBailian ? "测试中…" : "测试翻译", action: testBailianConnection)
                    .disabled(!bailianKeySaved || !bailianKey.isEmpty || testingBailian)
                if bailianKeySaved {
                    Button("移除密钥", role: .destructive) { confirmRemoval = true }
                        .disabled(testingBailian)
                }
            }
            if bailianKeySaved {
                HStack {
                    Button(access.granted ? "结束本次授权" : "授权百炼密钥") {
                        if access.granted { access.reset() } else { access.authorize() }
                    }.disabled(access.waiting || testingBailian)
                    Text(access.granted ? "已解锁，锁屏或退出时清除临时授权。" : "需要授权时再点此处。仅解锁密钥，不发送测试数据。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let bailianMessage {
                Text(bailianMessage).font(.caption).foregroundStyle(bailianError ? .red : .secondary)
            }
        }
    }

    @ViewBuilder private var terminology: some View {
        Section("翻译") {
            Picker("目标语言", selection: $targetLanguage) {
                ForEach(TargetLanguage.allCases) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .onChange(of: targetLanguage) { Config.targetLanguage = $0 }
            TranslationProfilePicker(profiles: profiles)
            if !profiles.current.isBuiltIn {
                TextField("配置名称", text: profiles.binding(\.name))
            }
            Picker("表达风格", selection: profiles.binding(\.tone)) {
                ForEach(TranslationTone.allCases) { Text($0.rawValue).tag($0) }
            }
        }
        Section("专业词汇") {
            Text("中英双向用「焦距 → focal length」，单向用「夹具 ⇒ fixture」。每行一组。").font(.caption).foregroundStyle(.secondary)
            TextField("行业背景", text: profiles.binding(\.domain), axis: .vertical)
                .lineLimit(1...3)
            TextField("术语与固定译法（每行一条）", text: profiles.binding(\.glossary), axis: .vertical)
                .lineLimit(2...4)
            TextField("保留原文的词（每行一条）", text: profiles.binding(\.preservedTerms), axis: .vertical)
                .lineLimit(1...3)
            GlossaryTools(profiles: profiles)
            TextField("语音识别提示词（可选）", text: profiles.binding(\.recognitionHintsText), axis: .vertical)
                .lineLimit(1...3)
            Text("填写容易听错的人名或型号，每行一条，仅用于本机语音识别。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("新建配置") { profiles.add() }
                if !profiles.current.isBuiltIn {
                    Button("删除此配置", role: .destructive) { confirmDelete = true }
                }
            }
        }

    }

    @ViewBuilder private var selection: some View {
        Section("默认划词方式") {
            Picker("选中后", selection: Binding(
                get: { enabled ? (trigger == .auto ? 0 : 1) : 2 },
                set: { mode in
                    if mode == 0 && !AppDelegate.confirmAutomaticTranslation() { return }
                    enabled = mode != 2
                    if enabled { trigger = mode == 0 ? .auto : .icon }
                    SelectionMonitor.shared.cancelPendingCapture()
                    FloatingPanelController.shared.hide()
                }
            )) {
                Text("自动翻译").tag(0)
                Text("显示工具条").tag(1)
                Text("关闭").tag(2)
            }.pickerStyle(.segmented)
            if !AXIsProcessTrusted() {
                Button("在系统设置中允许辅助功能…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
        }
        Section("主动翻译") {
            Picker("翻译所选文字", selection: $shortcut) {
                ForEach(SelectionShortcut.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: shortcut) { _ in refreshShortcut() }
            if let shortcutError {
                Text(shortcutError).font(.caption).foregroundColor(.red)
            }
            Text("手动快捷键与鼠标划词相互独立。")
                .font(.caption)
                .foregroundColor(.secondary)
        }

        Section("工具条操作") {
            SelectionToolbarOptions()
        }
        Section("分应用划词") {
            Text("只在无法直接取词且点击工具条时使用复制取词。可能影响原应用的选区。").font(.caption).foregroundStyle(.secondary)
            ForEach(installedApps) { app in
                VStack(alignment: .leading, spacing: 5) {
                    Picker(app.name, selection: policyBinding(for: app.id)) {
                        ForEach(ApplicationPolicy.allCases) { policy in
                            Text(policy.rawValue).tag(policy)
                        }
                    }
                    Toggle("点击工具条时允许复制取词", isOn: copyCaptureBinding(for: app.id))
                        .accessibilityLabel("\(app.name)：点击工具条时允许复制取词")
                }
            }
            Button("添加应用…", action: addApplication)
        }

    }

    @ViewBuilder private var captions: some View {
        Section("AI 同传") {
            Toggle("自动保存同传文字到本机", isOn: $captionAutoSave)
            CaptionTranslationOptions()
            Text("预译会额外请求翻译服务。启用上下文时，最多附带同一会话最近 3 条已译句对。")
                .font(.caption)
                .foregroundStyle(.secondary)
            CaptionIdlePicker(session: CaptionWindowController.shared.session)
            Text("长时间安静会自动结束，提前 30 秒提示。按会话开始时的设置保存文字，可能包含标记为未定稿的中断片段。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Section("设备与识别") {
            Text("在 AI 同传中选择麦克风、设置本机或线上识别、调节降噪和增益。")
            HStack {
                Button("打开 AI 同传") { CaptionWindowController.shared.showMain() }
                Button("会议记录") { CaptionWindowController.shared.showRecords() }
            }
        }
    }

    @ViewBuilder private var general: some View {
        Section("外观") {
            ThemePicker().pickerStyle(.segmented).labelsHidden()
            Picker("划词字号", selection: $uiScale) {
                ForEach(UIScale.allCases) { scale in
                    Text(scale.rawValue).tag(scale)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: uiScale) { Config.uiScale = $0 }
        }
        Section("文本翻译草稿") {
            Toggle("在本机加密保留未发送的原文", isOn: Binding(get: { draft.enabled }, set: draft.setEnabled))
                .disabled(draft.unlocking)
            Text("保留最后编辑后 24 小时。重启后只恢复原文，不会自动发送。翻译成功、清空或关闭此选项会删除本机草稿。")
                .font(.caption).foregroundStyle(.secondary)
            if draft.failed {
                HStack {
                    Text(draft.status).foregroundStyle(.orange)
                    Button("重试", action: draft.retry).disabled(draft.unlocking)
                }
            }
        }
        Section("通用") {
            Toggle("登录时自动启动", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin, perform: updateLaunchAtLogin)
            if let settingsError {
                Text(settingsError)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            HStack {
                Text("FastTranslate \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · 公开测试版")
                    .foregroundColor(.secondary)
                Spacer()
                Link("版本与下载", destination: URL(string: "https://github.com/YihuiLu/FastTranslate-OSS/releases")!)
                Link("反馈问题", destination: URL(string: "https://github.com/YihuiLu/FastTranslate-OSS/issues/new/choose")!)
            }.font(.caption)
        }
    }

    private func saveBailianKey() { changeBailianKey(bailianKey) }
    private func removeBailianKey() { changeBailianKey(nil) }

    private func changeBailianKey(_ value: String?) {
        guard !testingBailian, !access.waiting else { return }
        testingBailian = true
        bailianMessage = "正在更新钥匙串，请按系统提示操作。"
        bailianError = false
        Task { @MainActor in
            defer { testingBailian = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    if let value { try BailianCredential.save(value) }
                    else { try BailianCredential.remove() }
                }.value
                bailianKey = ""
                bailianKeySaved = value != nil
                bailianMessage = value != nil ? "百炼密钥已保存" : "百炼密钥已移除"
            } catch {
                bailianMessage = error.localizedDescription
                bailianError = true
            }
        }
    }

    private func testBailianConnection() {
        let service = translationService == .compatible ? .qwenFlash : translationService
        let workspace = bailianWorkspace
        testingBailian = true
        bailianMessage = nil
        Task { @MainActor in
            defer { testingBailian = false }
            do {
                try await TranslatorService.testBailianConnection(service: service)
                guard workspace == bailianWorkspace, service == (translationService == .compatible ? .qwenFlash : translationService) else { return }
                bailianMessage = "\(service.title) 连接成功"
                bailianError = false
            } catch {
                bailianMessage = error.localizedDescription
                bailianError = true
            }
        }
    }

    private func sortInstalledApps() {
        installedApps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func addApplication() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier,
              !installedApps.contains(where: { $0.id == id }) else { return }
        installedApps.append(AppChoice(id: id, name: url.deletingPathExtension().lastPathComponent))
        sortInstalledApps()
    }

    private func copyCaptureBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { copyCaptureApps.contains(id) },
            set: { enabled in
                if enabled { copyCaptureApps.insert(id) } else { copyCaptureApps.remove(id) }
                Config.copyCaptureApplicationIDs = copyCaptureApps
            }
        )
    }

    private func refreshShortcut() {
        let app = NSApp.delegate as? AppDelegate
        shortcutError = app?.registerSelectionShortcut() == false ? "这个快捷键已被占用，请选一组其他按键。" : nil
    }

    private func policyBinding(for bundleIdentifier: String) -> Binding<ApplicationPolicy> {
        Binding(
            get: { Config.applicationPolicy(for: bundleIdentifier) },
            set: { Config.setApplicationPolicy($0, for: bundleIdentifier) }
        )
    }

    private func fetchModels() {
        fetchingModels = true
        fetchError = nil
        Task { @MainActor in
            do {
                let models = try await TranslatorService.fetchModels()
                guard !draftChanged else { fetchingModels = false; return }
                availableModels = models
                if models.isEmpty { fetchError = "未列出模型，请手动输入模型名称。" }
            } catch {
                fetchError = error.localizedDescription
            }
            fetchingModels = false
        }
    }

    private func testConnection() {
        testingConnection = true
        testMessage = nil
        Task { @MainActor in
            do {
                let compatible = Config.compatibleAPI
                let route = TranslationDestination(service: .compatible, workspace: "", baseURL: compatible.baseURL, model: compatible.model)
                try await TranslatorService.testConnection(route: route)
                guard !draftChanged else { testingConnection = false; return }
                testSucceeded = true
                testMessage = "连接成功，当前模型可用"
            } catch {
                testSucceeded = false
                testMessage = error.localizedDescription
            }
            testingConnection = false
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled && service.status != .enabled {
                try service.register()
            } else if !enabled && service.status == .enabled {
                try service.unregister()
            }
            settingsError = nil
        } catch {
            launchAtLogin = service.status == .enabled
            settingsError = "登录启动设置失败：\(error.localizedDescription)"
        }
    }
}
