import SwiftUI

struct RecognitionCheckView: View {
    @ObservedObject var preferences: OnlineCaptionPreferences
    @AppStorage("bailianWorkspace") private var workspace = ""
    @State private var checking = false
    @State private var result: String?
    @State private var succeeded = false
    @State private var generation = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OnlineCaptionFields(preferences: preferences).disabled(checking)
            Text("检测会连接当前语音服务，验证鉴权与实时会话，不开启麦克风。正式同传的声音来源在开始前选择。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(checking ? "正在连接…" : "测试语音识别", action: check)
                    .disabled(checking || preferences.hasPendingChanges)
                if checking { ProgressView().controlSize(.small) }
                if let result {
                    Label(result, systemImage: succeeded ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(succeeded ? Color.captionAccent : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: workspace) { _ in invalidate() }
        .onChange(of: preferences.provider) { _ in invalidate() }
        .onChange(of: preferences.endpoint) { _ in invalidate() }
        .onChange(of: preferences.apiKey) { _ in invalidate() }
        .onChange(of: preferences.model) { _ in invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: BailianCredential.didChange)) { _ in invalidate() }
    }

    private func invalidate() {
        generation = UUID()
        result = nil
    }

    private func check() {
        checking = true
        invalidate()
        let token = generation
        Task { @MainActor in
            defer { checking = false }
            do {
                let service: OnlineCaptionConfiguration
                if preferences.provider == .bailian {
                    let account = workspace
                    let key = try await BailianCredential.readForUse()
                    service = try OnlineCaptionConfiguration(workspace: account, bailianKey: key)
                } else {
                    service = try await Task.detached { try Config.onlineCaptionConfiguration() }.value
                }
                guard generation == token else { return }
                let stream = OnlineCaptionStream(configuration: service)
                defer { stream.close() }
                try await stream.connect()
                guard generation == token else { return }
                succeeded = true
                result = "\(service.model) 已建立实时会话"
            } catch {
                guard generation == token else { return }
                succeeded = false
                result = error.localizedDescription
            }
        }
    }
}
