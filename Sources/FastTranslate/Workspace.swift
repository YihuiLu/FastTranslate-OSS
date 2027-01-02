import SwiftUI

extension Notification.Name {
    static let showCostEstimate = Notification.Name("FastTranslate.showCostEstimate")
}

enum WorkspacePage: String, CaseIterable, Identifiable {
    case text = "文本翻译", live = "AI 同传", records = "记录", settings = "设置"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .text: return "character.book.closed"
        case .live: return "waveform"
        case .records: return "clock.arrow.circlepath"
        case .settings: return "slider.horizontal.3"
        }
    }
}

@MainActor
final class WorkspaceNavigation: ObservableObject {
    @Published var page = WorkspacePage.text
    @Published var showWelcome = false
    let benchmark = BenchmarkSession()

    func select(_ page: WorkspacePage) {
        if self.page == .settings && page != .settings { benchmark.stop() }
        self.page = page
    }
}

struct WorkspaceView: View {
    @ObservedObject var navigation: WorkspaceNavigation
    let controller: CaptionWindowController
    @State private var visitedText = false
    @State private var visitedSettings = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                FTBrand()
                Spacer()
                ForEach(WorkspacePage.allCases) { page in
                    let selected = page == navigation.page
                    Button {
                        (NSApp.delegate as? AppDelegate)?.showWorkspace(page)
                    } label: {
                        Label(page.rawValue, systemImage: page.symbol)
                            .font(.system(size: 14, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.ftBlue : .secondary)
                            .padding(.horizontal, 14).frame(height: 36)
                            .background(selected ? Color.ftTint : .clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer()
                FTIconButton("费用估算", "function") { (NSApp.delegate as? AppDelegate)?.openCostEstimate() }
                FTIconButton("使用指南", "questionmark.circle") { navigation.showWelcome = true }
            }.padding(.horizontal, 22).frame(height: 65)
            Divider()
            UpdateBanner()
            KeychainNotice()
            CaptureBanner(session: controller.session, controller: controller, page: navigation.page)
            // Keep unsaved editor and service fields alive when moving between tasks. / 切换任务时保留编辑器和配置草稿。
            ZStack {
                if visitedText || navigation.page == .text {
                    ManualTranslationView(active: navigation.page == .text)
                        .onAppear { visitedText = true }
                        .workspaceVisibility(navigation.page == .text)
                }
                if visitedSettings || navigation.page == .settings {
                    SettingsView(benchmark: navigation.benchmark)
                        .onAppear { visitedSettings = true }
                        .workspaceVisibility(navigation.page == .settings)
                }
                switch navigation.page {
                case .live: LiveCaptionView(session: controller.session, controller: controller)
                case .records: CaptionRecordsView()
                default: EmptyView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 850, minHeight: 610)
        .background(Color.ftSurface)
        .tint(Color.ftBlue)
        .sheet(isPresented: $navigation.showWelcome) {
            QuickStartView { destination in
                navigation.showWelcome = false
                if let destination { (NSApp.delegate as? AppDelegate)?.showWorkspace(destination) }
            }
        }
    }
}

extension View {
    fileprivate func workspaceVisibility(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).disabled(!visible).allowsHitTesting(visible).accessibilityHidden(!visible)
    }
}

private struct CaptureBanner: View {
    @ObservedObject var session: CaptionSession
    let controller: CaptionWindowController
    let page: WorkspacePage

    var body: some View {
        if page != .live && (session.isRunning || session.isPreparing || session.isStopping) {
            HStack(spacing: 14) {
                Circle().fill(.green).frame(width: 8, height: 8)
                Text(session.isStopping ? "正在结束同传" : session.isRunning ? "同传进行中" : "正在准备同传")
                    .fontWeight(.semibold)
                Text(String(format: "%02d:%02d", Int(session.elapsed) / 60, Int(session.elapsed) % 60))
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("返回同传") { controller.showMain() }.buttonStyle(.borderless)
                CaptionControlButton(action: session.controlAction, compact: true) { controller.toggleSession() }
            }.padding(.horizontal, 24).frame(height: 48).background(Color.ftTint)
        }
    }
}

struct QuickStartView: View {
    let finish: (WorkspacePage?) -> Void
    @State private var sample = 0
    private let examples = [
        ("We can get up to eight hours on a single charge.", "充一次电，最长可以用八小时。"),
        ("明天上午我会再检查一遍。", "I’ll check it again tomorrow morning."),
        ("Can we run the test again before Friday?", "周五前能再测一次吗？")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                FTBrand()
                Spacer()
                Link("安装与使用", destination: URL(string: "https://github.com/YihuiLu/FastTranslate-OSS/blob/main/Docs/Install.md")!)
                    .font(.callout)
                FTIconButton("关闭指南", "xmark") { finish(nil) }.keyboardShortcut(.cancelAction)
            }
            Text("开源 AI 同传，直连不加价。").font(.system(size: 28, weight: .bold))
            Text("推荐用自己的密钥直连百炼。也可在 Mac 上识别语音，只把文字发给你选择的翻译服务。")
                .lineSpacing(4).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("双语字幕示例 · 不联网，不收音", systemImage: "waveform").foregroundStyle(.mint)
                    Spacer()
                    Button("下一句") { sample = (sample + 1) % examples.count }
                        .buttonStyle(.plain).foregroundStyle(.white)
                }.font(.callout)
                Text(examples[sample].0).font(.system(size: 16)).foregroundStyle(.white.opacity(0.8))
                Text(examples[sample].1).font(.system(size: 21, weight: .semibold)).foregroundStyle(.white)
            }.padding(24).frame(maxWidth: .infinity, minHeight: 158, alignment: .leading)
                .background(LinearGradient(colors: [Color(red: 0.06, green: 0.12, blue: 0.27), Color(red: 0.09, green: 0.28, blue: 0.48)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
            Label("按需授权。手动输入无需辅助功能，在线同传会发送音频与文字。", systemImage: "lock.shield")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("费用估算") { SettingsNavigation.shared.section = .estimate; finish(.settings) }.buttonStyle(.borderless)
                Spacer()
                Button("打开 AI 同传") { finish(.live) }
                Button("选择翻译方案") { SettingsNavigation.shared.section = .plans; finish(.settings) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }.padding(30).frame(width: 560).background(Color.ftSurface)
    }
}
