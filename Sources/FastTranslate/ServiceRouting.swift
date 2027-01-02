import SwiftUI

enum DialogueProvider: String, CaseIterable {
    case compatible, bailian

    static var current: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: "dialogueProvider") ?? "") ?? .compatible
    }

    var title: String {
        switch self {
        case .compatible: return "通用 API"
        case .bailian: return "百炼 Qwen Plus"
        }
    }
}

extension TranslationDestination {
    static var dialogue: Self { dialogue(for: .current, provider: .current) }

    static func dialogue(for settings: Self, provider: DialogueProvider) -> Self {
        var destination = Self(service: .compatible, workspace: settings.workspace, baseURL: settings.baseURL, model: settings.model)
        if provider == .bailian {
            let host = try? QwenTranslation.host(workspace: settings.workspace)
            destination = Self(service: .compatible, workspace: settings.workspace,
                               baseURL: host.map { "https://\($0)/compatible-mode/v1" } ?? "", model: "qwen-plus")
        }
        destination.dialogueProvider = provider
        destination.textProvider = settings.textProvider
        return destination
    }

    func checkDialogue(against current: Self) throws {
        guard let provider = dialogueProvider else { return }
        guard current.dialogueProvider == provider, baseURL == current.baseURL, model == current.model,
              provider != .compatible || textProvider == current.textProvider,
              provider != .bailian || workspace == current.workspace else { throw TranslatorError.destinationChanged }
    }

    func chatRequest() throws -> URLRequest {
        try checkDialogue(against: .dialogue)
        if dialogueProvider == .bailian {
            // Rebuild the trusted URL before attaching credentials. / 附加凭据前重新构造可信的百炼地址。
            var request = URLRequest(url: try QwenTranslation.endpoint(workspace: workspace))
            request.setValue("Bearer \(try BailianCredential.read())", forHTTPHeaderField: "Authorization")
            return request
        }
        guard !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslatorError.missingModel
        }
        let saved = try Config.credentials.activeTextSnapshot(for: textProvider)
        return try CompatibleAPI(baseURL: saved.endpoint, model: saved.model, apiKey: saved.key, credentialIssue: saved.issue)
            .request(path: "chat/completions", for: self)
    }
}

struct ServiceRoutingControls: View {
    let compatibleReady: Bool
    let bailianReady: Bool
    @AppStorage("translationService") private var translation = TranslationService.compatible
    @AppStorage("textProvider") private var active = TextProvider.custom
    @AppStorage("dialogueProvider") private var dialogue = DialogueProvider.compatible
    @AppStorage("speechVoice") private var voice = ""
    @ObservedObject private var session = CaptionWindowController.shared.session
    @State private var checking = false
    @State private var checkResult: String?
    @State private var checkFailed = false

    var body: some View {
        Section("按任务选择服务") {
            HStack {
                Label(translation == .compatible ? (URL(string: Config.compatibleRoute.baseURL)?.host ?? "请检查文本接口") : ((try? QwenTranslation.host(workspace: Config.bailianWorkspace)) ?? "请检查业务空间"), systemImage: "network")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button("费用估算") { SettingsNavigation.shared.section = .estimate }.buttonStyle(.link)
            }
            TranslationServicePicker()
            if !(translation == .compatible ? compatibleReady : bailianReady) {
                guidance(compatible: translation == .compatible)
            }
            HStack {
                Picker("总结、解释与追问", selection: $dialogue) {
                    ForEach(DialogueProvider.allCases, id: \.self) {
                        Text($0 == .compatible ? "通用 API · \(active.title)" : $0.title).tag($0)
                    }
                }.disabled(checking).onChange(of: dialogue) { _ in checkResult = nil }
                Button(checking ? "测试中…" : "测试对话", action: test)
                    .disabled(checking || !(dialogue == .compatible ? compatibleReady : bailianReady))
            }
            if (dialogue == .compatible) != (translation == .compatible), !(dialogue == .compatible ? compatibleReady : bailianReady) {
                guidance(compatible: dialogue == .compatible)
            }
            if let checkResult {
                Text(checkResult).font(.callout).foregroundStyle(checkFailed ? Color.orange : .secondary)
            }
            Picker("语音识别", selection: $session.recognitionSource) {
                ForEach(CaptionRecognitionSource.allCases) { Text($0.title).tag($0) }
            }
            Picker("本机朗读", selection: $voice) {
                Text("按语言自动选择").tag("")
                ForEach(Speech.voices, id: \.identifier) { item in
                    Text("\(item.name) · \(item.language)").tag(item.identifier)
                }
            }
            Text("划词、手动和同传使用所选翻译服务。追问会将原文、结果及问题发送给对话服务，会议总结也使用该服务。测试会发送简短样例并可能计费。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func guidance(compatible: Bool) -> some View {
        HStack {
            Label(compatible ? "需要填写接口地址、模型和密钥。" : "需要保存百炼密钥并检查业务空间。",
                  systemImage: "exclamationmark.circle").foregroundStyle(.orange)
            Spacer()
            Button("去配置") { SettingsNavigation.shared.open(compatible ? .text : .bailian) }.buttonStyle(.link)
        }.font(.callout)
    }

    private func test() {
        checking = true
        checkResult = nil
        let route = TranslationDestination.dialogue
        Task { @MainActor in
            defer { checking = false }
            do {
                try await TranslatorService.testConnection(route: route)
                checkFailed = false
                checkResult = "\(route.model) 已响应"
            } catch {
                checkFailed = true
                checkResult = error.localizedDescription
            }
        }
    }
}
