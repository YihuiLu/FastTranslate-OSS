import SwiftUI

struct LocalModelsView: View {
    @ObservedObject private var manager = LocalModelManager.shared
    @ObservedObject private var session = CaptionWindowController.shared.session
    @AppStorage("preferCaptionGPU") private var preferGPU = true
    @State private var removal: LocalSpeechModel?
    @State private var issue: String?
    private var occupied: String {
        let bytes = LocalSpeechModel.availableModels.reduce(0) { $0 + manager.diskBytes($1) }
        return bytes == 0 ? "0 MB" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("本地语音识别", systemImage: "waveform").font(.title3.bold())
                    Spacer()
                    Text("已占用 \(occupied)").foregroundStyle(.secondary)
                }
                Text("从 Hugging Face 下载。启用混合模式后，声音留在这台 Mac，文字仍发给翻译服务。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                HStack {
                    Toggle("Whisper 优先使用 GPU（Metal）", isOn: $preferGPU).toggleStyle(.switch).controlSize(.small)
                    Spacer()
                    if session.recognitionSource == .local {
                        Label("已启用混合模式", systemImage: "checkmark.circle").foregroundStyle(Color.captionAccent)
                    } else {
                        Button("启用混合模式") { session.recognitionSource = .local }
                            .disabled(!manager.isReady).buttonStyle(.borderedProminent)
                    }
                }
            }.modelCard().disabled(session.locksModels)
            if session.locksModels {
                Label("结束同传后可管理模型。", systemImage: "lock").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 16) {
                ForEach(LocalSpeechModel.availableModels) { model in
                    if model != LocalSpeechModel.availableModels.first { Divider() }
                    row(model)
                }
                if case let .failed(message) = manager.state { Text(message).foregroundStyle(.orange) }
                if let issue { Text(issue).foregroundStyle(.orange) }
            }.modelCard().disabled(session.locksModels)
            Text("本地模型在开始同传时加载，结束后释放。删除下载文件不会删除会议记录。")
                .font(.callout).foregroundStyle(.secondary)
        }.confirmationDialog("删除本地模型？", isPresented: Binding(get: { removal != nil },
            set: { if !$0 { removal = nil } }), presenting: removal) { model in
            Button("删除下载文件", role: .destructive) {
                guard !session.locksModels else { return }
                do { try manager.removeModel(model); issue = nil }
                catch { issue = error.localizedDescription }
            }
        } message: { model in Text("移除 \(model.displayName) 后，如需使用需重新下载。") }
    }

    private func row(_ model: LocalSpeechModel) -> some View {
        let selected = manager.selectedModel == model
        let installed = manager.isDownloaded(model)
        return HStack(spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? Color.ftBlue : .secondary).font(.title3)
            VStack(alignment: .leading, spacing: 5) {
                Text(model.displayName).font(.headline)
                Text((installed ? "已下载" : "未下载") + " · " + model.sizeLabel + (model == .qwen3ASR ? " · MLX GPU" : ""))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if selected, case let .downloading(fraction) = manager.state {
                ProgressView(value: fraction).frame(maxWidth: 100)
                Text(fraction.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                Button("取消下载") { manager.cancelDownload() }
            } else {
                if installed {
                    if selected { Text("已选择").foregroundStyle(Color.ftBlue) }
                    else { Button("选择") { manager.selectModel(model) }.disabled(manager.isDownloading) }
                    Button("删除", role: .destructive) { removal = model }.disabled(manager.isDownloading)
                } else {
                    Button("下载并选择") {
                        manager.selectModel(model)
                        Task {
                            guard !session.locksModels, manager.selectedModel == model else { return }
                            try? await manager.download()
                        }
                    }.disabled(manager.isDownloading)
                }
            }
        }
    }
}
