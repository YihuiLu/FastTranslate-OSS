import SwiftUI

@MainActor
final class TextServiceDraft: ObservableObject {
    let store: ServiceCredentials
    @Published private(set) var provider: TextProvider
    @Published var endpoint: String {
        didSet {
            guard endpoint != oldValue else { return }
            key = endpoint == saved?.baseURL ? saved?.apiKey ?? "" : ""
            models = []
            result = nil
        }
    }
    @Published var key = "" { didSet { result = nil; models = [] } }
    @Published var model: String { didSet { result = nil } }
    @Published private(set) var locked: Bool
    @Published private(set) var busy: String?
    @Published private(set) var models: [String] = []
    @Published private(set) var result: String?
    @Published private(set) var failed = false
    private var saved: CompatibleAPI?

    init(_ store: ServiceCredentials = Config.credentials) {
        self.store = store
        provider = store.textProvider
        let settings = store.textSettings(store.textProvider)
        endpoint = settings.endpoint
        model = settings.model
        locked = settings.hasKey
    }

    var api: CompatibleAPI {
        CompatibleAPI(baseURL: endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
                      model: model.trimmingCharacters(in: .whitespacesAndNewlines),
                      apiKey: key.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var changed: Bool {
        let defaults = store.textSettings(provider)
        return api != (saved ?? CompatibleAPI(baseURL: defaults.endpoint, model: defaults.model, apiKey: ""))
    }

    var valid: Bool { CompatibleAPI.validAddress(api.baseURL) && !api.apiKey.isEmpty && !locked }

    func select(_ provider: TextProvider) {
        guard busy == nil else { return }
        self.provider = provider
        saved = nil
        let settings = store.textSettings(provider)
        endpoint = settings.endpoint
        model = settings.model
        locked = settings.hasKey
        key = ""
    }

    func unlock() async {
        guard busy == nil, locked else { return }
        busy = "正在等待钥匙串授权…"
        defer { busy = nil }
        let purpose = provider.purpose
        let account = await Task.detached(priority: .userInitiated) { [store] in store.unlock(purpose) }.value
        if let issue = account.issue {
            failed = true
            result = issue
            return
        }
        locked = false
        endpoint = account.endpoint
        model = account.model
        key = account.key
        saved = api
    }

    func save(removingKey: Bool = false) async {
        guard busy == nil, !locked else { return }
        let value: CompatibleAPI
        if removingKey {
            guard let saved else { return }
            value = CompatibleAPI(baseURL: saved.baseURL, model: saved.model, apiKey: "")
        } else {
            value = api
        }
        let purpose = provider.purpose
        guard CompatibleAPI.validAddress(value.baseURL), removingKey || (!value.apiKey.isEmpty && !value.model.isEmpty) else { return }
        busy = "正在更新钥匙串…"
        defer { busy = nil }
        do {
            try await Task.detached(priority: .userInitiated) { [store] in
                try store.save(purpose, endpoint: value.baseURL, model: value.model, key: value.apiKey)
            }.value
            endpoint = value.baseURL
            model = value.model
            key = value.apiKey
            saved = value
            failed = false
            result = removingKey ? "密钥已移除" : "已保存到本机钥匙串"
        } catch {
            failed = true
            result = error.localizedDescription
        }
    }

    func activate() {
        guard !changed, valid, busy == nil else { return }
        do {
            try store.activate(provider, matching: api)
            failed = false
            result = "已用于划词、文本翻译和同传。"
        } catch {
            failed = true
            result = error.localizedDescription
        }
    }

    func check(list: Bool) async {
        guard busy == nil, valid, list || !api.model.isEmpty else { return }
        busy = list ? "正在获取模型…" : "正在测试翻译…"
        defer { busy = nil }
        do {
            if list {
                models = try await TranslatorService.fetchModels(api: api)
                result = models.isEmpty ? "未列出模型，可手动填写。" : "获取成功，请选择支持对话的文本模型。"
            } else {
                try await TranslatorService.testCompatibleTranslation(api)
                result = "已收到流式译文。"
            }
            failed = false
        } catch {
            failed = true
            result = error.localizedDescription
        }
    }
}

struct TextServiceEditor: View {
    @ObservedObject var draft: TextServiceDraft
    @State private var pending: TextProvider?
    @State private var confirmRemoval = false
    @AppStorage("textProvider") private var active = TextProvider.custom
    @AppStorage("translationService") private var translation = TranslationService.compatible
    @AppStorage("dialogueProvider") private var dialogue = DialogueProvider.compatible

    var body: some View {
        Section("选择文本服务商") {
            Picker("服务商", selection: Binding(get: { draft.provider }, set: { provider in
                if draft.changed { pending = provider } else { draft.select(provider) }
            })) {
                ForEach(TextProvider.allCases, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text("每个服务商单独保存密钥。切换标签仅查看配置。").foregroundStyle(.secondary)
                Spacer()
                if let url = draft.provider.keyPage { Link("获取密钥 ↗", destination: url) }
            }
            if draft.provider == .custom {
                Text("支持 OpenAI 聊天补全格式。填写完整 HTTPS 地址或以 /v1 结尾的基础地址，本机回环可用 HTTP。更换地址需重新填密钥。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if draft.locked || draft.provider != .custom {
                LabeledContent("接口地址", value: draft.endpoint).textSelection(.enabled)
            } else {
                TextField("接口地址", text: $draft.endpoint, prompt: Text("https://…/v1"))
            }
            if draft.locked {
                LabeledContent("模型", value: draft.model)
                Button("解锁后编辑或测试") { Task { await draft.unlock() } }
            } else {
                SecureField("API Key", text: $draft.key, prompt: Text("粘贴此服务商的密钥"))
                HStack {
                    TextField("模型 ID", text: $draft.model)
                    if !draft.models.isEmpty {
                        Menu("选择模型") {
                            ForEach(draft.models, id: \.self) { name in Button(name) { draft.model = name } }
                        }.fixedSize()
                    }
                    Button("获取模型") { Task { await draft.check(list: true) } }.disabled(!draft.valid)
                }
                HStack {
                    Button("测试翻译") { Task { await draft.check(list: false) } }.disabled(!draft.valid || draft.api.model.isEmpty)
                    Button("保存到钥匙串") { Task { await draft.save() } }
                        .disabled(!draft.valid || !draft.changed || draft.api.model.isEmpty)
                    if draft.changed {
                        Button("还原") { draft.select(draft.provider) }
                    }
                    Spacer()
                    if draft.store.textSettings(draft.provider).hasKey {
                        Button("移除密钥", role: .destructive) { confirmRemoval = true }
                    }
                }
                Text("测试会向上面的地址发送一句英文样例，可能计费。保存后，正在使用这个服务商的任务会采用新配置。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let busy = draft.busy {
                HStack { ProgressView().controlSize(.small); Text(busy) }
            } else if let result = draft.result {
                Label(result, systemImage: draft.failed ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(draft.failed ? Color.orange : .captionAccent)
            }
        }.disabled(draft.busy != nil)
        Section("通用 API") {
            HStack {
                Text(translation == .compatible ? "翻译使用 \(active.title)" : "翻译使用 \(translation.title)")
                Spacer()
                Button("用于翻译") { draft.activate() }
                    .disabled(!draft.valid || draft.changed || draft.busy != nil || (translation == .compatible && active == draft.provider))
                    .buttonStyle(.borderedProminent)
            }
            if dialogue == .compatible {
                Text("总结、解释与追问也使用通用 API，会一起切换。可在「按任务分配」中修改。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .confirmationDialog("放弃未保存的修改并切换服务商？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { provider in
            Button("放弃修改", role: .destructive) { draft.select(provider) }
        }
        .confirmationDialog("移除\(draft.provider.title)的 API 密钥？", isPresented: $confirmRemoval) {
            Button("移除密钥", role: .destructive) { Task { await draft.save(removingKey: true) } }
        }
    }
}
