import Foundation

enum TriggerMode: String, CaseIterable, Identifiable {
    case auto = "划词自动翻译"
    case icon = "划词显示工具条，点击执行"

    var id: String { rawValue }
}

enum ApplicationPolicy: String, CaseIterable, Identifiable {
    case followDefault = "跟随默认"
    case auto = "自动翻译"
    case toolbar = "显示工具条"
    case disabled = "禁用"

    var id: String { rawValue }

    var triggerMode: TriggerMode? {
        switch self {
        case .followDefault, .disabled: return nil
        case .auto: return .auto
        case .toolbar: return .icon
        }
    }
}

enum TranslationTone: String, CaseIterable, Identifiable, Codable {
    case natural = "自然口语"
    case business = "正式商务"
    case concise = "简洁直接"

    var id: String { rawValue }

    var prompt: String {
        switch self {
        case .natural:
            return "译文要自然地道，像母语者日常沟通，不要逐字直译；在准确传达意思的前提下使用简洁、友好的表达。"
        case .business:
            return "使用专业、礼貌、清晰的职场书面表达，准确传达立场和约束，不要过度随意。"
        case .concise:
            return "保留原意和必要语气，尽量简短直接，删去不影响含义的冗余，不要补充原文没有的信息。"
        }
    }
}

enum TargetLanguage: String, CaseIterable, Identifiable {
    case auto, zh, zhTW, en, ja, ko, fr, de, es, ru

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自动（中⇄英）"
        case .zh: return "简体中文"
        case .zhTW: return "繁体中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .es: return "Español"
        case .ru: return "Русский"
        }
    }

    var promptName: String {
        switch self {
        case .auto, .zh: return "简体中文"
        case .zhTW: return "繁体中文"
        case .en: return "英文"
        case .ja: return "日文"
        case .ko: return "韩文"
        case .fr: return "法文"
        case .de: return "德文"
        case .es: return "西班牙文"
        case .ru: return "俄文"
        }
    }
}

enum UIScale: String, CaseIterable, Identifiable {
    case small = "小"
    case medium = "中"
    case large = "大"

    var id: String { rawValue }

    var factor: CGFloat {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.2
        }
    }
}

enum Config {
    private static let defaults = UserDefaults.standard

    static let credentials = ServiceCredentials(
        defaults: defaults, vault: SystemCredentialVault(), legacy: UserDefaults(suiteName: "com.local.aitranslate")
    )

    static func applyFirstRunDefaults(to defaults: UserDefaults, previouslyImported: Bool) -> Bool {
        let existingKeys = ["translationService", "baseURL", "model", "apiKey", "captionRecognitionSource",
                            "triggerMode", "hasSeenGuide", "textProvider", "onlineRecognitionProvider",
                            "onlineCaptionEndpoint", "onlineCaptionModel", "onlineCaptionAPIKey",
                            "legacyCredentialImportPending", "dialogueProvider", "captionModelID",
                            CredentialPurpose.compatible.referenceKey, CredentialPurpose.recognition.referenceKey]
        guard !previouslyImported, existingKeys.allSatisfy({ defaults.object(forKey: $0) == nil }) else { return false }
        defaults.set(TranslationService.qwenFlash.rawValue, forKey: "translationService")
        defaults.set(CaptionRecognitionSource.online.rawValue, forKey: "captionRecognitionSource")
        defaults.set(TextProvider.deepSeek.rawValue, forKey: "textProvider")
        defaults.set(DialogueProvider.bailian.rawValue, forKey: "dialogueProvider")
        defaults.set(TriggerMode.icon.rawValue, forKey: "triggerMode")
        defaults.set(false, forKey: "captionAutoSave")
        return true
    }

    static func migrateLegacyDefaults() { credentials.importLegacyDefaults() }
    static func migrateCredentials() { credentials.migrate() }

    static var enabled: Bool {
        get { defaults.object(forKey: "enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "enabled") }
    }

    static var compatibleRoute: (baseURL: String, model: String) { credentials.compatibleRoute }

    static var compatibleAPI: CompatibleAPI {
        let saved = credentials.snapshot(credentials.textProvider.purpose)
        return CompatibleAPI(baseURL: saved.endpoint, model: saved.model, apiKey: saved.key, credentialIssue: saved.issue)
    }

    static var translationService: TranslationService {
        get { TranslationService(rawValue: defaults.string(forKey: "translationService") ?? "") ?? .compatible }
        set { defaults.set(newValue.rawValue, forKey: "translationService") }
    }

    static var bailianWorkspace: String {
        defaults.string(forKey: "bailianWorkspace") ?? ""
    }

    static var triggerMode: TriggerMode {
        get { TriggerMode(rawValue: defaults.string(forKey: "triggerMode") ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "triggerMode") }
    }

    static var targetLanguage: TargetLanguage {
        get { TargetLanguage(rawValue: defaults.string(forKey: "targetLanguage") ?? "") ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "targetLanguage") }
    }

    static func applicationPolicy(for bundleIdentifier: String) -> ApplicationPolicy {
        let policies = defaults.dictionary(forKey: "applicationPolicies") as? [String: String] ?? [:]
        return ApplicationPolicy(rawValue: policies[bundleIdentifier] ?? "") ?? .followDefault
    }

    static func setApplicationPolicy(_ policy: ApplicationPolicy, for bundleIdentifier: String) {
        var policies = defaults.dictionary(forKey: "applicationPolicies") as? [String: String] ?? [:]
        if policy == .followDefault {
            policies.removeValue(forKey: bundleIdentifier)
        } else {
            policies[bundleIdentifier] = policy.rawValue
        }
        defaults.set(policies, forKey: "applicationPolicies")
    }

    static var copyCaptureApplicationIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "copyCaptureApplications") ?? []) }
        set { defaults.set(newValue.sorted(), forKey: "copyCaptureApplications") }
    }

    static var configuredApplicationIDs: Set<String> {
        let policies = defaults.dictionary(forKey: "applicationPolicies") ?? [:]
        return copyCaptureApplicationIDs.union(policies.keys)
    }

    static func migrateCopyCapturePreferences() {
        guard defaults.object(forKey: "copyCaptureApplications") == nil else { return }
        // Carry forward the copy behavior from earlier versions. / 沿用旧版本的复制取词偏好。
        copyCaptureApplicationIDs = ["com.tencent.xinWeChat"]
    }

    static var captionRecognitionSource: CaptionRecognitionSource {
        get { CaptionRecognitionSource(rawValue: defaults.string(forKey: "captionRecognitionSource") ?? "") ?? .local }
        set { defaults.set(newValue.rawValue, forKey: "captionRecognitionSource") }
    }

    static var defaultRecognitionProvider: OnlineRecognitionProvider {
        let fields = ["onlineCaptionEndpoint", "onlineCaptionModel", "onlineCaptionAPIKey"]
        return fields.contains { !(defaults.string(forKey: $0) ?? "").isEmpty } ? .custom : .bailian
    }

    static func onlineCaptionConfiguration() throws -> OnlineCaptionConfiguration {
        let stored = defaults.string(forKey: "onlineRecognitionProvider") ?? ""
        let provider = OnlineRecognitionProvider(rawValue: stored) ?? defaultRecognitionProvider
        if provider == .bailian {
            return try OnlineCaptionConfiguration(workspace: bailianWorkspace, bailianKey: BailianCredential.read())
        }
        let saved = credentials.snapshot(.recognition)
        if let issue = saved.issue { throw CredentialFailure(message: issue) }
        return try OnlineCaptionConfiguration(endpoint: saved.endpoint, model: saved.model, apiKey: saved.key)
    }

    static var captionAudioMode: CaptionAudioMode {
        get { CaptionAudioMode(rawValue: defaults.string(forKey: "captionAudioMode") ?? "") ?? .faceToFace }
        set { defaults.set(newValue.rawValue, forKey: "captionAudioMode") }
    }

    static var captionMicrophoneUID: String {
        get { defaults.string(forKey: "captionMicrophoneUID") ?? "" }
        set { defaults.set(newValue, forKey: "captionMicrophoneUID") }
    }

    static var captionPreview: Bool {
        defaults.object(forKey: "captionPreview") as? Bool ?? true
    }

    static var captionContext: Bool {
        defaults.object(forKey: "captionContext") as? Bool ?? true
    }

    static var captionNoiseReduction: Bool {
        defaults.object(forKey: "captionNoiseReduction") as? Bool ?? true
    }

    static var preferCaptionGPU: Bool {
        defaults.object(forKey: "preferCaptionGPU") as? Bool ?? true
    }

    static var captionModelID: String {
        get { defaults.string(forKey: "captionModelID") ?? LocalSpeechModel.defaultModel.rawValue }
        set { defaults.set(newValue, forKey: "captionModelID") }
    }

    static var uiScale: UIScale {
        get { UIScale(rawValue: defaults.string(forKey: "uiScale") ?? "") ?? .medium }
        set { defaults.set(newValue.rawValue, forKey: "uiScale") }
    }
}
