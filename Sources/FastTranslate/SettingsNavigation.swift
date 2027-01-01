import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case services = "服务与模型"
    case estimate = "费用估算"
    case selection = "划词与快捷键"
    case profiles = "风格与术语"
    case benchmark = "模型评测"
    case captions = "同传与音频"
    case general = "外观与通用"

    var id: Self { self }

    var icon: String {
        switch self {
        case .services: return "network"
        case .estimate: return "function"
        case .selection: return "cursorarrow.rays"
        case .profiles: return "character.book.closed"
        case .benchmark: return "chart.bar.xaxis"
        case .captions: return "captions.bubble"
        case .general: return "circle.lefthalf.filled"
        }
    }
}

@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var section: SettingsSection = .services
}
