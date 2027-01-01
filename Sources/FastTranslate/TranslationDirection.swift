import Foundation
import NaturalLanguage

struct TranslationDirection {
    let source: TargetLanguage
    let target: TargetLanguage

    init(text: String, source: TargetLanguage? = nil, target: TargetLanguage, profile: TranslationProfile? = nil) {
        guard target == .auto else {
            self.source = source ?? .auto
            self.target = target
            return
        }
        let language = source.flatMap { $0 == .auto ? nil : $0 } ?? Self.detect(text, profile: profile)
        self.source = language
        self.target = language == .zh || language == .zhTW ? .en : .zh
    }

    private static func detect(_ text: String, profile: TranslationProfile?) -> TargetLanguage {
        var body = (EmojiProtection(text)?.languageText ?? text).replacingOccurrences(
            of: #"(?i)(?:https?://|www\.)[^\s\p{Han}]+|[a-z0-9.+_-]*@[a-z0-9._-]+"#,
            with: " ", options: .regularExpression
        )
        if let profile, body.contains(#/\p{Han}/#), body.contains(#/[a-zA-Z]/#),
           !profile.glossary.isEmpty || !profile.preservedTerms.isEmpty {
            let evidence = Glossary(profile).removingNames(from: body)
            if evidence.contains(#/[\p{Han}a-zA-Z]/#) { body = evidence }
        }
        let han = body.matches(of: #/\p{Han}/#).count
        guard han > 0 else { return .auto }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(body)
        let language = recognizer.dominantLanguage
        if language == .japanese && body.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil {
            return .ja
        }
        if language == .korean { return .ko }

        // Count English words, not letters in a name or model number. / 按英文单词计数，避免长名称或型号影响判断。
        let words = body.matches(of: #/[A-Za-z0-9]+(?:[._'-][A-Za-z0-9]+)*/#).filter {
            $0.output.contains(where: \.isLetter)
        }.count
        if words <= 1 || han >= words * 2 {
            return language == .traditionalChinese ? .zhTW : .zh
        }
        if words >= 4 && words > han { return .auto }
        switch language {
        case .traditionalChinese: return .zhTW
        case .simplifiedChinese: return .zh
        default: return han >= words ? .zh : .auto
        }
    }
}
