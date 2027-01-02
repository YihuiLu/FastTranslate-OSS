import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case plans = "翻译方案"
    case services = "服务与密钥"
    case models = "本地模型"
    case estimate = "费用估算"
    case benchmark = "模型对比"
    case selection = "划词与快捷键"
    case profiles = "风格与术语"
    case captions = "同传与音频"
    case general = "外观与通用"
    case support = "关于与支持"

    var id: Self { self }

    var icon: String {
        switch self {
        case .plans: return "rectangle.3.group"
        case .services: return "key"
        case .models: return "internaldrive"
        case .estimate: return "function"
        case .selection: return "cursorarrow.rays"
        case .profiles: return "character.book.closed"
        case .benchmark: return "chart.bar.xaxis"
        case .captions: return "captions.bubble"
        case .general: return "circle.lefthalf.filled"
        case .support: return "heart"
        }
    }
}

enum ServicePane: String, CaseIterable {
    case bailian = "百炼"
    case text = "其他文本接口"
    case voice = "语音识别"
    case tasks = "按任务分配"
}

@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var section: SettingsSection = .plans
    @Published var servicePane: ServicePane = .bailian

    func open(_ pane: ServicePane) {
        servicePane = pane
        section = .services
    }
}
