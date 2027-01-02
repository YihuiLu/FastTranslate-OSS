import Foundation

enum TextProvider: String, CaseIterable {
    case deepSeek, siliconFlow, custom

    var title: String {
        switch self {
        case .deepSeek: return "DeepSeek"
        case .siliconFlow: return "硅基流动"
        case .custom: return "自定义"
        }
    }

    var purpose: CredentialPurpose {
        switch self {
        case .deepSeek: return .deepSeek
        case .siliconFlow: return .siliconFlow
        case .custom: return .compatible
        }
    }

    var endpoint: String? {
        switch self {
        case .deepSeek: return "https://api.deepseek.com/chat/completions"
        case .siliconFlow: return "https://api.siliconflow.cn/v1/chat/completions"
        case .custom: return nil
        }
    }

    var suggestedModel: String {
        switch self {
        case .deepSeek: return "deepseek-flash"
        case .siliconFlow: return "deepseek-ai/DeepSeek-V4-Flash"
        case .custom: return ""
        }
    }

    var keyPage: URL? {
        switch self {
        case .deepSeek: return URL(string: "https://platform.deepseek.com/api_keys")
        case .siliconFlow: return URL(string: "https://cloud.siliconflow.cn/me/account/ak")
        case .custom: return nil
        }
    }
}
