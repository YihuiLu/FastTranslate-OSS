import Foundation
import NaturalLanguage

enum LanguageTier: String, CaseIterable {
    case core, extended, experimental

    var title: String {
        switch self {
        case .core: return "核心"
        case .extended: return "扩展"
        case .experimental: return "实验"
        }
    }
}

// Compiled mirror of Quality/languages.json. Catalog tests verify every field.
// 编译时内置 Quality/languages.json 的映射，语种目录测试逐字段校验。
enum TargetLanguage: String, CaseIterable, Identifiable, Codable {
    case auto
    case zh, en, ja, ko, es, fr, de, ru, th, vi
    case id, ms, pt, it, ar, hi, yue, pl, tr, cs
    case sv, da, fi, uk, `is`, nb, tl, zhTW, he, my
    case ta, ur, bn, nl, ro, km, lo, el, hu, bg
    case sr, te, af, hy, `as`, ast, eu, be, bs, ca
    case ceb, hr, arz, et, gl, ka, gu, jv, kn, kk
    case lv, lt, lb, mk, mai, mt, mr, acm, ary, ars
    case ne, az, apc, uz, nn, oc, or, pag, scn, sd
    case si, sk, sl, ajp, sw, acq, sq, aeb, vec, war
    case cy, fa

    private var metadata: (english: String, chinese: String, recognition: String, quality: LanguageTier) {
        switch self {
        case .auto: return ("auto", "自动检测", "", .core)
        case .zh: return ("Chinese", "简体中文", "zh", .core)
        case .en: return ("English", "英语", "en", .core)
        case .ja: return ("Japanese", "日语", "ja", .extended)
        case .ko: return ("Korean", "韩语", "ko", .extended)
        case .es: return ("Spanish", "西班牙语", "es", .extended)
        case .fr: return ("French", "法语", "fr", .extended)
        case .de: return ("German", "德语", "de", .extended)
        case .ru: return ("Russian", "俄语", "ru", .extended)
        case .th: return ("Thai", "泰语", "th", .extended)
        case .vi: return ("Vietnamese", "越南语", "vi", .extended)
        case .id: return ("Indonesian", "印尼语", "id", .extended)
        case .ms: return ("Malay", "马来语", "ms", .extended)
        case .pt: return ("Portuguese", "葡萄牙语", "pt", .extended)
        case .it: return ("Italian", "意大利语", "it", .extended)
        case .ar: return ("Arabic", "阿拉伯语", "ar", .extended)
        case .hi: return ("Hindi", "印地语", "hi", .extended)
        case .yue: return ("Cantonese", "粤语", "yue", .experimental)
        case .pl: return ("Polish", "波兰语", "pl", .extended)
        case .tr: return ("Turkish", "土耳其语", "tr", .extended)
        case .cs: return ("Czech", "捷克语", "cs", .extended)
        case .sv: return ("Swedish", "瑞典语", "sv", .extended)
        case .da: return ("Danish", "丹麦语", "da", .extended)
        case .fi: return ("Finnish", "芬兰语", "fi", .extended)
        case .uk: return ("Ukrainian", "乌克兰语", "uk", .extended)
        case .is: return ("Icelandic", "冰岛语", "is", .extended)
        case .nb: return ("Norwegian Bokmål", "挪威语（书面语）", "no", .experimental)
        case .tl: return ("Tagalog", "他加禄语（菲律宾语）", "fil", .experimental)
        case .zhTW: return ("Traditional Chinese", "繁体中文", "", .experimental)
        case .he: return ("Hebrew", "希伯来语", "", .experimental)
        case .my: return ("Burmese", "缅甸语", "", .experimental)
        case .ta: return ("Tamil", "泰米尔语", "", .experimental)
        case .ur: return ("Urdu", "乌尔都语", "", .experimental)
        case .bn: return ("Bengali", "孟加拉语", "", .experimental)
        case .nl: return ("Dutch", "荷兰语", "", .experimental)
        case .ro: return ("Romanian", "罗马尼亚语", "", .experimental)
        case .km: return ("Khmer", "高棉语", "", .experimental)
        case .lo: return ("Lao", "老挝语", "", .experimental)
        case .el: return ("Greek", "希腊语", "", .experimental)
        case .hu: return ("Hungarian", "匈牙利语", "", .experimental)
        case .bg: return ("Bulgarian", "保加利亚语", "", .experimental)
        case .sr: return ("Serbian", "塞尔维亚语", "", .experimental)
        case .te: return ("Telugu", "泰卢固语", "", .experimental)
        case .af: return ("Afrikaans", "南非荷兰语", "", .experimental)
        case .hy: return ("Armenian", "亚美尼亚语", "", .experimental)
        case .as: return ("Assamese", "阿萨姆语", "", .experimental)
        case .ast: return ("Asturian", "阿斯图里亚斯语", "", .experimental)
        case .eu: return ("Basque", "巴斯克语", "", .experimental)
        case .be: return ("Belarusian", "白俄罗斯语", "", .experimental)
        case .bs: return ("Bosnian", "波斯尼亚语", "", .experimental)
        case .ca: return ("Catalan", "加泰罗尼亚语", "", .experimental)
        case .ceb: return ("Cebuano", "宿务语", "", .experimental)
        case .hr: return ("Croatian", "克罗地亚语", "", .experimental)
        case .arz: return ("Egyptian Arabic", "埃及阿拉伯语", "", .experimental)
        case .et: return ("Estonian", "爱沙尼亚语", "", .experimental)
        case .gl: return ("Galician", "加利西亚语", "", .experimental)
        case .ka: return ("Georgian", "格鲁吉亚语", "", .experimental)
        case .gu: return ("Gujarati", "古吉拉特语", "", .experimental)
        case .jv: return ("Javanese", "爪哇语", "", .experimental)
        case .kn: return ("Kannada", "卡纳达语", "", .experimental)
        case .kk: return ("Kazakh", "哈萨克语", "", .experimental)
        case .lv: return ("Latvian", "拉脱维亚语", "", .experimental)
        case .lt: return ("Lithuanian", "立陶宛语", "", .experimental)
        case .lb: return ("Luxembourgish", "卢森堡语", "", .experimental)
        case .mk: return ("Macedonian", "马其顿语", "", .experimental)
        case .mai: return ("Maithili", "迈蒂利语", "", .experimental)
        case .mt: return ("Maltese", "马耳他语", "", .experimental)
        case .mr: return ("Marathi", "马拉地语", "", .experimental)
        case .acm: return ("Mesopotamian Arabic", "美索不达米亚阿拉伯语", "", .experimental)
        case .ary: return ("Moroccan Arabic", "摩洛哥阿拉伯语", "", .experimental)
        case .ars: return ("Najdi Arabic", "内志阿拉伯语", "", .experimental)
        case .ne: return ("Nepali", "尼泊尔语", "", .experimental)
        case .az: return ("North Azerbaijani", "北阿塞拜疆语", "", .experimental)
        case .apc: return ("North Levantine Arabic", "北黎凡特阿拉伯语", "", .experimental)
        case .uz: return ("Northern Uzbek", "北乌兹别克语", "", .experimental)
        case .nn: return ("Norwegian Nynorsk", "新挪威语", "", .experimental)
        case .oc: return ("Occitan", "奥克语", "", .experimental)
        case .or: return ("Odia", "奥里亚语", "", .experimental)
        case .pag: return ("Pangasinan", "邦阿西楠语", "", .experimental)
        case .scn: return ("Sicilian", "西西里语", "", .experimental)
        case .sd: return ("Sindhi", "信德语", "", .experimental)
        case .si: return ("Sinhala", "僧伽罗语", "", .experimental)
        case .sk: return ("Slovak", "斯洛伐克语", "", .experimental)
        case .sl: return ("Slovenian", "斯洛文尼亚语", "", .experimental)
        case .ajp: return ("South Levantine Arabic", "南黎凡特阿拉伯语", "", .experimental)
        case .sw: return ("Swahili", "斯瓦希里语", "", .experimental)
        case .acq: return ("Ta’izzi-Adeni Arabic", "塔伊兹-亚丁阿拉伯语", "", .experimental)
        case .sq: return ("Tosk Albanian", "托斯克阿尔巴尼亚语", "", .experimental)
        case .aeb: return ("Tunisian Arabic", "突尼斯阿拉伯语", "", .experimental)
        case .vec: return ("Venetian", "威尼斯语", "", .experimental)
        case .war: return ("Waray", "瓦莱语", "", .experimental)
        case .cy: return ("Welsh", "威尔士语", "", .experimental)
        case .fa: return ("Western Persian", "西波斯语", "", .experimental)
        }
    }

    var id: String { rawValue }
    var code: String { self == .zhTW ? "zh_tw" : rawValue }
    var qwenName: String { metadata.english }
    var displayName: String { self == .auto ? "自动（中⇄英）" : metadata.chinese }
    var promptName: String { metadata.chinese }
    var asr: String? { metadata.recognition.isEmpty ? nil : metadata.recognition }
    var tier: LanguageTier { metadata.quality }
    var qwenSpeechName: String? {
        guard asr != nil, ![.uk, .is, .nb].contains(self) else { return nil }
        return self == .tl ? "Filipino" : qwenName
    }
    var whisperCode: String {
        switch self {
        case .nb: return "no"
        case .yue: return "zh"
        default: return rawValue
        }
    }
    var shortName: String {
        switch self {
        case .auto: return "自动"
        case .zh: return "中"
        case .zhTW: return "繁"
        default: return rawValue.uppercased()
        }
    }

    static let textLanguages = allCases.filter { $0 != .auto }
    static let spoken = textLanguages.filter { $0.asr != nil }

    static func infer(_ text: String) -> Self? {
        let body = EmojiProtection(text)?.languageText ?? text
        guard body.filter(\.isLetter).count >= 3 || !body.allSatisfy(\.isASCII) else { return nil }
        guard let raw = NLLanguageRecognizer.dominantLanguage(for: body)?.rawValue else { return nil }
        if raw == "zh-Hant" { return .zhTW }
        return detected(raw) ?? TargetLanguage(rawValue: raw)
    }

    static func detected(_ raw: String?) -> Self? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        let code = String(trimmed.lowercased().prefix { $0 != "-" && $0 != "_" })
        switch code {
        case "mandarin", "cn", "cmn": return .zh
        case "cantonese": return .yue
        case "filipino": return .tl
        case "norwegian": return .nb
        case "jw": return .jv
        default: return spoken.first { $0.asr == code || $0.rawValue == code || $0.qwenName.lowercased() == trimmed.lowercased() }
        }
    }
}
