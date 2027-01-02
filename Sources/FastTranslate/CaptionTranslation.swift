import Foundation

enum CaptionTranslation {
    typealias Direction = CaptionEntry.Direction

    struct Authorization {
        private let destinationID: String
        private let bailianKey: String?

        init(route: TranslationDestination, bailianKey: String?) {
            destinationID = route.id
            self.bailianKey = route.service == .compatible ? nil : bailianKey
        }

        func key(for route: TranslationDestination) throws -> String? {
            guard route.id == destinationID else { throw TranslatorError.destinationChanged }
            if route.service == .compatible { return nil }
            guard let bailianKey else { throw BailianCredential.Failure.missing }
            return bailianKey
        }
    }

    static var destinationID: String { TranslationDestination.current.id }

    static func direction(text: String, language: String?, profile: TranslationProfile) -> Direction {
        let code = language?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first
        let reported: Direction?
        switch code {
        case "zh", "yue", "chinese", "mandarin", "cantonese": reported = .outgoing
        case "en", "english": reported = .incoming
        default: reported = nil
        }

        // Product names are weak language evidence. Use ASR to resolve ambiguous mixtures.
        // 产品名不代表整句语种。中英混合且证据接近时参考识别端语种。
        let evidence = CaptionTerms(profile).removingNames(from: EmojiProtection(text)?.languageText ?? text)
        let han = evidence.matches(of: #/\p{Han}/#).count
        let words = evidence.matches(of: #/[a-zA-Z]+(?:[.’_-][a-zA-Z]+)*/#).count
        if han == 0 && words == 0 {
            return reported ?? Direction.detect(from: text)
        }
        if han == 0 { return .incoming }
        if words == 0 || han >= words * 2 { return .outgoing }
        if words >= 4 && words > han { return .incoming }
        return reported ?? Direction.detect(from: evidence)
    }

    static func run(
        text: String, direction: Direction, profile: TranslationProfile,
        context: [CaptionEntry], destinationID: String? = nil, authorization: Authorization? = nil
    ) async throws -> String {
        try Task.checkCancellation()
        if direction.sourceLanguage == direction.targetLanguage { return text }
        let destination = TranslationDestination.current
        if let destinationID, destination.id != destinationID { throw TranslatorError.destinationChanged }
        let key = try authorization?.key(for: destination)
        let references = examples(context: context, direction: direction, expectedID: destinationID, currentID: destination.id)

        return try await validatedTranslation(references: references) { examples in
            guard destination.id == Self.destinationID else { throw TranslatorError.destinationChanged }
            let result = try await TranslatorService.run(
                action: .translate, text: text, targetLanguage: direction.targetLanguage,
                sourceLanguage: direction.sourceLanguage, profile: profile, route: destination, benchmarkKey: key, examples: examples
            )
            try Task.checkCancellation()
            guard accepts(result, original: text, direction: direction, profile: profile) else {
                throw TranslatorError.unexpectedLanguage
            }
            return result
        }
    }

    static func validatedTranslation(
        references: [TranslationExample],
        translate: ([TranslationExample]) async throws -> String
    ) async throws -> String {
        do {
            return try await translate(references)
        } catch let error as TranslatorError where !references.isEmpty {
            switch error {
            case .unexpectedLanguage, .emptyResponse, .incompleteResponse, .protectedTermsMissing, .httpError(400, _):
                try Task.checkCancellation()
                return try await translate([])
            default:
                throw error
            }
        }
    }

    static func examples(
        context: [CaptionEntry], direction: Direction, expectedID: String?, currentID: String
    ) -> [TranslationExample] {
        guard direction.sourceLanguage != .auto, expectedID == nil || expectedID == currentID else { return [] }
        return context.suffix(3).compactMap { entry in
            let original = entry.original.trimmingCharacters(in: .whitespacesAndNewlines)
            let translation = entry.translation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard entry.direction == direction || entry.direction == direction.reversed,
                  entry.rawRecognition == nil, entry.unconfirmed != true, !entry.translationFailed, !original.isEmpty, !translation.isEmpty,
                  original.count <= 240, translation.count <= 240, original != translation else { return nil }
            return entry.direction == direction
                ? TranslationExample(source: original, target: translation)
                : TranslationExample(source: translation, target: original)
        }
    }

    static func accepts(_ output: String, original: String, direction: Direction, profile: TranslationProfile) -> Bool {
        let protected = EmojiProtection(original)
        if protected?.languageText.isEmpty == true { return original == output }
        let original = protected?.languageText ?? original
        let output = EmojiProtection(output)?.languageText ?? output
        let result = normalized(output)
        guard !result.isEmpty else { return false }
        let source = normalized(original)
        if result == source {
            // Names, codes and measurements can legitimately stay unchanged.
            // 专名、型号和数值可以保留原样。
            let terms = profile.preservedTerms.split(whereSeparator: \.isNewline)
            if terms.contains(where: { normalized(String($0)) == source }) { return true }
            let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !trimmed.contains(#/\p{Han}/#) {
                if trimmed.wholeMatch(of: #/[A-Z][A-Za-z0-9._+\-\/]*/#) != nil { return true }
                if trimmed.wholeMatch(of: #/[0-9.,]+\s*[a-zA-Zµμ%°]{0,4}/#) != nil { return true }
                if trimmed.wholeMatch(of: #/[A-Za-z0-9_.+\-\/]+(?:\s+[A-Za-z0-9_.+\-\/]+){0,2}/#) != nil,
                   trimmed.contains(#/[a-z][A-Z]|[A-Z]{2,}|[a-zA-Z][0-9]|[0-9][a-zA-Z]/#) { return true }
            }
            return false
        }
        if result.allSatisfy(\.isNumber) { return true }
        let han = output.matches(of: #/\p{Han}/#).count
        let latin = output.matches(of: #/\p{Latin}/#).count
        switch direction.targetLanguage {
        case .zh, .zhTW, .yue:
            if han > 0 { return true }
            return Glossary(profile).matches(in: original, target: direction.targetLanguage).contains {
                normalized($0.target) == result
            }
        case .ja: return han > 0 || output.contains(#/[\p{Hiragana}\p{Katakana}]/#)
        case .ko: return output.contains(#/\p{Hangul}/#)
        case .ru, .uk, .bg, .be, .mk: return output.contains(#/\p{Cyrillic}/#)
        case .ar, .fa, .ur: return output.contains(#/\p{Arabic}/#)
        case .hi, .mr, .ne: return output.contains(#/\p{Devanagari}/#)
        case .th: return output.contains(#/\p{Thai}/#)
        case .en: return latin > 0 && latin >= han
        default: return direction.targetLanguage.asr == nil || latin > 0
        }
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
