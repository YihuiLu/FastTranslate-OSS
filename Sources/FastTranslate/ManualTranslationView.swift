import SwiftUI

struct ManualTranslationView: View {
    var active = true
    @AppStorage("enabled") private var enabled = true
    @AppStorage("triggerMode") private var trigger = TriggerMode.auto
    @ObservedObject private var draft = ManualDraft.shared
    @State private var discard = false
    private var source: String { draft.text }
    @State private var translation = ""
    @AppStorage("targetLanguage") private var defaultLanguage = TargetLanguage.auto
    @State private var language = Config.targetLanguage
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var copied = false
    @State private var speaking = false
    @AppStorage("translationService") private var service = TranslationService.compatible
    @FocusState private var sourceFocused: Bool
    @ObservedObject private var profiles = TranslationProfiles.shared

    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }
    private var empty: Bool { source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var ready: Bool { !translation.isEmpty && task == nil && error == nil }
    @State private var target: TargetLanguage = .auto

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Text("文本翻译").font(.system(size: 25, weight: .bold))
                Spacer()
                TranslationProfilePicker(profiles: profiles).labelsHidden().frame(width: 136)
                TranslationServicePicker().labelsHidden().frame(width: 200)
                FTIconButton("配置接口与密钥", "slider.horizontal.3") { app?.configureService() }
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    HStack {
                        Spacer()
                        Text("自动检测")
                            .fontWeight(.semibold)
                        Spacer()
                    }.frame(maxWidth: .infinity)
                    FTIconButton("交换原文和译文", "arrow.left.arrow.right") {
                        draft.edit(translation)
                        language = .auto
                        sourceFocused = true
                    }.disabled(!ready)
                    HStack {
                        Spacer()
                        Picker("目标语言", selection: $language) {
                            ForEach(TargetLanguage.allCases) { Text($0.displayName).tag($0) }
                        }.labelsHidden().frame(width: 146)
                        if language == .auto && !empty {
                            Text("译为\(target.selectionTitle)").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.frame(maxWidth: .infinity)
                }.frame(height: 54).background(Color.ftCanvas)
                Divider()
                HStack(spacing: 0) {
                    editor
                    Divider()
                    result
                }
                Divider()
                HStack(spacing: 12) {
                    Button { app?.configureService() } label: {
                        Label(service == .compatible ? (URL(string: Config.compatibleRoute.baseURL)?.host ?? "设置接口") : "百炼直连 · 不加价", systemImage: "checkmark.shield")
                            .foregroundStyle(service == .compatible ? Color.secondary : Color.captionAccent)
                    }.buttonStyle(.plain)
                    Spacer()
                    if task != nil {
                        ProgressView().controlSize(.small)
                        Button("取消", action: cancel).keyboardShortcut(.cancelAction)
                    } else {
                        Text("⌘ ↩").font(.callout).foregroundStyle(.secondary)
                        Button(action: translate) {
                            Label(error == nil ? "翻译" : "重试", systemImage: error == nil ? "arrow.right" : "arrow.clockwise")
                                .frame(minWidth: 86)
                        }.keyboardShortcut(.return, modifiers: .command)
                            .buttonStyle(.borderedProminent).tint(Color(red: 0.15, green: 0.35, blue: 0.86))
                            .controlSize(.large).disabled(empty || !active)
                    }
                }.padding(.horizontal, 20).frame(height: 66)
            }.background(Color.ftSurface)
                .clipShape(RoundedRectangle(cornerRadius: 17))
                .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.ftBorder) }
            HStack(spacing: 14) {
                Button {
                    SettingsNavigation.shared.section = .selection
                    app?.openSettings()
                } label: { Label("划词与快捷键", systemImage: "cursorarrow.rays") }
                .buttonStyle(.borderless)
                Spacer()
                Text("选中文字后").foregroundStyle(.secondary)
                Picker("划词触发方式", selection: Binding(
                    get: { enabled ? (trigger == .auto ? 0 : 1) : 2 },
                    set: { mode in
                        if mode == 0 && !AppDelegate.confirmAutomaticTranslation() { return }
                        enabled = mode != 2
                        if enabled { trigger = mode == 0 ? .auto : .icon }
                        SelectionMonitor.shared.cancelPendingCapture()
                        FloatingPanelController.shared.hide()
                        if enabled && !AXIsProcessTrusted() {
                            SettingsNavigation.shared.section = .selection
                            app?.openSettings()
                        }
                    }
                )) {
                    Text("工具条").tag(1)
                    Text("自动翻译").tag(0)
                    Text("手动").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 250)
            }
        }
        .padding(.horizontal, 44).padding(.vertical, 32)
        .background(Color.ftSurface)
        .frame(minWidth: 760, minHeight: 410)
        .onAppear {
            sourceFocused = active
            target = TranslationDirection(text: source, target: .auto, profile: profiles.current).target
        }
        .confirmationDialog("删除无法读取的本机草稿？", isPresented: $discard) {
            Button("删除草稿", role: .destructive) { draft.edit("") }
        }
        .onChange(of: active) { value in
            sourceFocused = value
            if !value { stopReading() }
        }
        .onDisappear { cancel(); stopReading() }
        .onChange(of: source) { input in
            clearTranslation()
            target = TranslationDirection(text: input, target: .auto, profile: profiles.current).target
        }
        .onChange(of: defaultLanguage) { language = $0 }
        .onChange(of: language) { _ in clearTranslation() }
        .onChange(of: service) { _ in clearTranslation() }
        .onChange(of: profiles.current) { profile in
            clearTranslation()
            target = TranslationDirection(text: source, target: .auto, profile: profile).target
        }
        .task(id: speaking) {
            while speaking && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled && !Speech.shared.isSpeaking { speaking = false }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("原文").font(.headline)
                Spacer()
                if !draft.status.isEmpty {
                    Label(draft.status, systemImage: draft.failed ? "exclamationmark.triangle" : "lock")
                        .font(.caption).foregroundStyle(draft.failed ? Color.orange : .secondary)
                        .help("只保留最后一次编辑后 24 小时内未发送的原文。可在外观与通用中关闭。")
                }
                if draft.failed {
                    Button(draft.unlocking ? "等待授权…" : "重试", action: draft.retry)
                        .buttonStyle(.link).disabled(draft.unlocking)
                }
                FTIconButton("清空原文", "xmark.circle") {
                    if draft.unreadable { discard = true }
                    else { draft.edit(""); sourceFocused = true }
                }.disabled((source.isEmpty && !draft.unreadable) || draft.unlocking)
            }
            ZStack(alignment: .topLeading) {
                if source.isEmpty {
                    Text(draft.unreadable ? "请重试解锁，或点清空按钮丢弃旧草稿" : "输入或粘贴要翻译的文字").foregroundStyle(.tertiary).padding(.leading, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: Binding(get: { source }, set: draft.edit))
                    .disabled(draft.unreadable || draft.unlocking)
                    .focused($sourceFocused)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("原文")
            }
            .font(.system(size: 18)).lineSpacing(5).padding(.horizontal, -5)
            HStack {
                Text("\(source.count) 字符").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        draft.edit(text)
                        sourceFocused = true
                    }
                } label: { Label("粘贴", systemImage: "doc.on.clipboard") }
                .disabled(draft.unreadable || draft.unlocking)
            }.frame(height: 28)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("译文").font(.headline).foregroundStyle(Color.ftBlue)
                Spacer()
                if ready && TranslationChecks.changedNumbers(source, translation) {
                    Label("数字有变化，请核对", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                if task != nil { Text("正在翻译…").font(.callout).foregroundStyle(.secondary) }
                FTIconButton(speaking ? "停止朗读" : "朗读译文", speaking ? "stop.circle" : "speaker.wave.2") {
                    Speech.shared.toggle(translation)
                    speaking = Speech.shared.isSpeaking
                }.disabled(!ready)
            }
            if let error {
                VStack(alignment: .leading, spacing: 12) {
                    Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                    Button("检查翻译服务") { app?.configureService() }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if translation.isEmpty {
                VStack(spacing: 12) {
                    TranslationMark().fill(Color.ftBlue.opacity(0.35)).frame(width: 40, height: 40)
                    Text(task == nil ? "译文将在这里显示" : "正在等待译文…").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Group {
                        if ready { Text(translation).textSelection(.enabled) }
                        else { Text(translation).textSelection(.disabled) }
                    }
                    .font(.system(size: 18)).lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                Button {
                    draft.edit(translation)
                    language = .auto
                    sourceFocused = true
                } label: { Label("用作原文", systemImage: "arrow.left") }
                .help("将本次译文放入原文栏，自动检测语言")
                Spacer()
                Button(action: copy) {
                    Label(copied ? "已复制" : "复制译文", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }.disabled(!ready).frame(height: 28)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)

    }

    private func translate() {
        clearTranslation()
        let id = requestID
        let input = source
        let target = language
        let profile = profiles.current
        task = Task { @MainActor in
            defer {
                if requestID == id { task = nil }
            }
            do {
                let output = try await TranslatorService.run(action: .translate, text: input, targetLanguage: target, profile: profile) { partial in
                    await MainActor.run {
                        if requestID == id { translation = partial }
                    }
                }
                guard requestID == id else { return }
                translation = output
                if !output.isEmpty { draft.submitted(input) }
            } catch {
                guard requestID == id else { return }
                translation = ""
                self.error = error.localizedDescription
            }
        }
    }

    private func stopReading() {
        if speaking { Speech.shared.stop(); speaking = false }
    }

    private func cancel() {
        if task != nil { translation = "" }
        requestID = UUID()
        task?.cancel()
        task = nil
    }

    private func clearTranslation() {
        cancel()
        stopReading()
        translation = ""
        error = nil
        copied = false
    }

    private func copy() {
        guard ready else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(translation, forType: .string)
    }
}
