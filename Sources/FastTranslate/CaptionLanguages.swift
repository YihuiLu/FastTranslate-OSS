import Foundation
import NaturalLanguage

struct CaptionLanguages: Codable, Equatable {
    enum Mode: String, Codable, CaseIterable {
        case twoWay, oneWay, meeting

        var title: String {
            switch self {
            case .twoWay: return "双向对话"
            case .oneWay: return "单向翻译"
            case .meeting: return "多语会议"
            }
        }
    }

    var mode: Mode = .twoWay
    var source: TargetLanguage = .zh
    var target: TargetLanguage = .en

    var forward: CaptionEntry.Direction { .init(source: source, target: target) }
    var fixedSource: TargetLanguage? { mode == .oneWay ? source : nil }
    var targets: [TargetLanguage] { mode == .twoWay ? TargetLanguage.spoken : TargetLanguage.textLanguages }
    var isValid: Bool {
        source.asr != nil && targets.contains(target) && (mode == .meeting || source != target)
    }

    var whisperSpeechNotice: String? {
        guard mode == .twoWay, [source, target].contains(.zh), [source, target].contains(.yue) else { return nil }
        return "Whisper 无法可靠区分普通话和粤语，请使用单向翻译或切换到线上识别。"
    }

    var qwenSpeechIssue: String? {
        let inputs = mode == .meeting ? [] : (mode == .twoWay ? [source, target] : [source])
        guard let missing = inputs.first(where: { $0.qwenSpeechName == nil }) else { return nil }
        return "本地 Qwen3-ASR 不支持识别\(missing.displayName)，请选择 Whisper 或切换到线上识别。"
    }

    mutating func chooseMode(_ next: Mode) {
        mode = next
        if !isValid {
            target = source == .en ? .zh : .en
        }
    }

    static func load(defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: "captionLanguages"),
              let value = try? JSONDecoder().decode(Self.self, from: data), value.isValid else { return Self() }
        return value
    }

    func save(defaults: UserDefaults = .standard) {
        guard isValid, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: "captionLanguages")
    }

    func direction(text: String, language: String?, profile: TranslationProfile) -> CaptionEntry.Direction? {
        let reported = TargetLanguage.detected(language)
        if mode == .oneWay { return forward }
        if mode == .meeting {
            return .init(source: reported ?? .auto, target: target)
        }
        let raw = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if reported == nil && !raw.isEmpty && raw != "auto" { return nil }
        let pair = [source, target]
        if pair.contains(.zh), pair.contains(.en) {
            if let reported, ![.zh, .en, .yue].contains(reported) { return nil }
            return CaptionTranslation.direction(text: text, language: language, profile: profile)
        }
        if let reported {
            if reported == source { return forward }
            if reported == target { return forward.reversed }
            // Prefer exact matches for Mandarin–Cantonese, then allow merged ASR labels.
            // 普通话和粤语互译时优先使用明确的语种，再兼容合并返回的识别标签。
            if reported == .yue && pair.contains(.zh) { return source == .zh ? forward : forward.reversed }
            if reported == .zh && pair.contains(.yue) { return source == .yue ? forward : forward.reversed }
            return nil
        }

        // Some custom recognizers omit the language. Restrict detection to the selected pair.
        // 自定义识别服务可能不返回语种，只在选定的两种语言中判断。
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = pair.map { lang in
            lang == .zh ? .simplifiedChinese : NLLanguage(rawValue: lang.rawValue)
        }
        recognizer.processString(text)
        if let inferred = TargetLanguage.detected(recognizer.dominantLanguage?.rawValue) {
            if inferred == target { return forward.reversed }
            if inferred == source { return forward }
        }
        return nil
    }
}
