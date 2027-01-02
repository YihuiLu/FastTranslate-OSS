import SwiftUI

enum SelectionTool: Int, CaseIterable {
    case translate = 0, summarize = 1, explain = 2, copy = 4, read = 8

    static let preference = "hiddenSelectionTools"

    static func visible(hidden: Int = UserDefaults.standard.integer(forKey: preference)) -> [Self] {
        allCases.filter { hidden & $0.rawValue == 0 }
    }

    var action: ToolbarAction {
        switch self {
        case .translate: return .request(.translate)
        case .summarize: return .request(.summarize)
        case .explain: return .request(.explain)
        case .copy: return .copy
        case .read: return .read
        }
    }

    var title: String {
        switch self {
        case .translate: return "翻译"
        case .summarize: return "总结"
        case .explain: return "解释"
        case .copy: return "复制"
        case .read: return "朗读"
        }
    }

    var symbol: String {
        switch self {
        case .translate: return "character.bubble"
        case .summarize: return "text.alignleft"
        case .explain: return "lightbulb"
        case .copy: return "doc.on.doc"
        case .read: return "speaker.wave.2"
        }
    }

    var width: CGFloat { self == .translate ? 70 : 63 }
    var local: Bool { self == .copy || self == .read }

    static func width(of tools: [Self]) -> CGFloat {
        let buttons = tools.reduce(0) { $0 + $1.width }
        let spacing = CGFloat(tools.count - 1) * 2
        let divider: CGFloat = tools.contains(where: \.local) ? 9 : 0
        return buttons + spacing + divider + 10
    }
}

struct SelectionToolbarOptions: View {
    @AppStorage(SelectionTool.preference) private var hidden = 0

    var body: some View {
        HStack(spacing: 12) {
            Toggle("翻译", isOn: .constant(true)).disabled(true)
            ForEach(SelectionTool.allCases.dropFirst(), id: \.rawValue) { tool in
                Toggle(tool.title, isOn: Binding(
                    get: { hidden & tool.rawValue == 0 },
                    set: { hidden = $0 ? hidden & ~tool.rawValue : hidden | tool.rawValue }
                ))
            }
        }
        .toggleStyle(.checkbox)
        .help("翻译始终显示，勾选其他需要的划词操作。")
    }
}

// These overrides belong to one selection and never write to the global profile.
// 方向和语气只对当前选区生效，不写入全局配置。
struct SelectionTranslation {
    private let initial: TranslationDirection
    private let inferred: TargetLanguage?
    private var reversed = false
    var profile: TranslationProfile

    init(text: String, source: TargetLanguage = .auto, target: TargetLanguage, profile: TranslationProfile) {
        initial = TranslationDirection(text: text, source: source, target: target, profile: profile)
        inferred = initial.source == .auto ? TargetLanguage.infer(text) : nil
        self.profile = profile
    }

    private var reverseTarget: TargetLanguage {
        if initial.source != .auto && initial.source != initial.target { return initial.source }
        if let inferred, inferred != initial.target { return inferred }
        return initial.target == .zh || initial.target == .zhTW ? .en : .zh
    }

    var source: TargetLanguage { reversed ? initial.target : initial.source }
    var target: TargetLanguage { reversed ? reverseTarget : initial.target }
    var opposite: TargetLanguage { reversed ? initial.target : reverseTarget }

    mutating func reverse() { reversed.toggle() }
}

extension TargetLanguage {
    var selectionTitle: String {
        switch self {
        case .auto: return "自动检测"
        case .zh: return "中文"
        case .zhTW: return "繁体中文"
        case .en: return "英语"
        default: return promptName
        }
    }
}
