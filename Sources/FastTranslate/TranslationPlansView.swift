import SwiftUI

extension CaptionSession {
    var locksModels: Bool { isPreparing || isRunning || isStopping }
}

enum TranslationPlan {
    case cloud, hybrid, custom

    static func current(source: CaptionRecognitionSource, asr: OnlineRecognitionProvider, text: TranslationService) -> Self {
        if source == .local { return .hybrid }
        return asr == .bailian && text == .qwenFlash ? .cloud : .custom
    }
}

struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 24)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
        }
    }
}

extension View {
    func modelCard(active: Bool = false) -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(active ? Color.ftBlue : .ftBorder, lineWidth: active ? 1.6 : 1))
    }

    func modelHero() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(20)
            .foregroundStyle(Color.white).environment(\.colorScheme, .dark)
            .background(LinearGradient(colors: [Color(red: 0.06, green: 0.12, blue: 0.27), Color(red: 0.09, green: 0.28, blue: 0.48)],
                                       startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct TranslationPlansView: View {
    @ObservedObject private var session = CaptionWindowController.shared.session
    @ObservedObject private var online = CaptionWindowController.shared.onlinePreferences
    @ObservedObject private var models = LocalModelManager.shared
    @AppStorage("translationService") private var text = TranslationService.compatible
    @AppStorage("textProvider") private var provider = TextProvider.custom
    @State private var hasBailian = false
    @State private var confirmCloud = false

    private var current: TranslationPlan {
        .current(source: session.recognitionSource, asr: online.provider, text: text)
    }

    private var nextStep: (title: String, action: () -> Void)? {
        if current == .hybrid && !models.isReady {
            return ("下载本地模型", { SettingsNavigation.shared.section = .models })
        }
        if session.recognitionSource == .online && online.provider == .custom &&
            (online.hasPendingChanges || (!online.needsUnlock && online.apiKey.isEmpty)) {
            return ("配置语音识别", { SettingsNavigation.shared.open(.voice) })
        }
        if !hasBailian && (text != .compatible || (current != .hybrid && online.provider == .bailian)) {
            return ("配置百炼密钥", { SettingsNavigation.shared.open(.bailian) })
        }
        if text == .compatible && !Config.credentials.textSettings(provider).hasKey {
            return ("配置文本接口", { SettingsNavigation.shared.open(.text) })
        }
        return nil
    }

    private var speechLabel: String {
        if current == .hybrid { return models.selectedModel.displayName.components(separatedBy: " · ").first ?? "" }
        return online.provider == .bailian ? "Qwen3-ASR Flash Realtime" : (URL(string: online.endpoint)?.host ?? "自定义语音服务")
    }

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("当前方案", systemImage: "waveform").foregroundStyle(.mint).fontWeight(.semibold)
                    Spacer()
                    Button("费用估算  ›") { SettingsNavigation.shared.section = .estimate }.buttonStyle(.plain)
                }
                HStack(spacing: 15) {
                    route("语音识别", speechLabel)
                    Image(systemName: "arrow.right").foregroundStyle(.mint)
                    let saved = Config.credentials.textSettings(provider)
                    route("文字翻译", text == .compatible ? (saved.model.isEmpty ? "待设置" : saved.model) : text.title)
                }
                Divider().overlay(.white.opacity(0.2))
                HStack {
                    Text(current == .hybrid ? "声音留在 Mac，文字发给翻译服务。" : "音频发给识别服务，文字发给翻译服务。")
                        .font(.callout).foregroundStyle(.white.opacity(0.86))
                    Spacer()
                    if let step = nextStep {
                        Button(step.title, action: step.action)
                    } else {
                        Button("打开 AI 同传") { CaptionWindowController.shared.showMain() }
                    }
                }
            }.modelHero()
            HStack(alignment: .top, spacing: 14) {
                plan(.cloud, "云端模式", "cloud.fill", "推荐", "百炼识别和翻译共用一把密钥，无需下载模型。", "使用百炼云端")
                plan(.hybrid, "混合模式", "desktopcomputer", "省识别费", "Mac 本地识别，保留当前文字翻译服务。需要下载模型。", "切换到本地识别")
            }
            if session.locksModels {
                Label("结束同传后可切换方案。", systemImage: "lock").foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Image(systemName: "slider.horizontal.3").font(.title2).foregroundStyle(Color.ftBlue)
                VStack(alignment: .leading, spacing: 5) {
                    Text(current == .custom ? "自定义组合 · 当前使用" : "自定义组合").font(.headline)
                    Text("试试 DeepSeek、硅基流动或自己的兼容接口。").foregroundStyle(.secondary)
                }
                Spacer()
                Button("配置接口") { SettingsNavigation.shared.open(.text) }
                Button("按任务分配") { SettingsNavigation.shared.open(.tasks) }
            }.modelCard(active: current == .custom)
        }
        .onAppear { hasBailian = (try? BailianCredential.checkPresence()) != nil }
        .confirmationDialog("切换为百炼云端？", isPresented: $confirmCloud) {
            Button("使用百炼云端") {
                guard !session.locksModels else { return }
                online.provider = .bailian
                session.recognitionSource = .online
                text = .qwenFlash
            }
        } message: {
            Text("之后的同传音频会发送至百炼。划词、手动和同传将使用百炼 Qwen-MT Flash 翻译。对话服务保持不变。")
        }
    }

    private func route(_ title: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).foregroundStyle(.white.opacity(0.72)).font(.callout)
            Text(name).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.78).help(name)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func plan(_ option: TranslationPlan, _ title: String, _ icon: String,
                      _ badge: String, _ description: String, _ action: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: icon).font(.title3.bold()).foregroundStyle(Color.ftBlue)
                Spacer()
                Text(badge).foregroundStyle(Color.captionAccent).font(.callout.weight(.semibold))
            }
            Text(description).foregroundStyle(.secondary).lineSpacing(3).lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            if current == option {
                Label("当前使用", systemImage: "checkmark.circle.fill").foregroundStyle(Color.ftBlue).frame(height: 24)
            } else {
                Button(action) {
                    guard !session.locksModels else { return }
                    if option == .cloud { confirmCloud = true } else { session.recognitionSource = .local }
                }.disabled(session.locksModels).frame(height: 24)
            }
        }.modelCard(active: current == option)
    }
}

struct ProjectSupportView: View {
    let editingService: () -> Bool
    private let repo = URL(string: "https://github.com/YihuiLu/FastTranslate-OSS")!

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 16) {
                FTBrand()
                Text("开源 AI 同传，直连不加价。").font(.title2.bold())
                Text("版本 \(Bundle.main.object(forInfoDictionaryKey: "FTReleaseTag") as? String ?? "") · Apache-2.0")
                    .foregroundStyle(.secondary)
                UpdateSettings(editingService: editingService)
                Divider()
                HStack(spacing: 20) {
                    Link("查看源码 ↗", destination: repo)
                    Link("版本与下载 ↗", destination: repo.appendingPathComponent("releases"))
                    Link("反馈问题 ↗", destination: repo.appendingPathComponent("issues/new/choose"))
                }
            }.modelCard()
            HStack(spacing: 14) {
                Image(systemName: "heart").foregroundStyle(Color.ftBlue).font(.title2)
                VStack(alignment: .leading, spacing: 5) {
                    Text("支持项目").font(.headline)
                    Text("欢迎在 GitHub 留下建议，或给项目点一颗星。").foregroundStyle(.secondary)
                }
                Spacer()
                Text("赞赏暂未开放").foregroundStyle(.secondary)
            }.modelCard()
        }
    }
}
