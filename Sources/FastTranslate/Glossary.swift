import Foundation

struct Glossary {
    struct Pair: Codable, Equatable, Hashable {
        let source: String
        let target: String
        let bidirectional: Bool

        var line: String { source + (bidirectional ? " → " : " ⇒ ") + target }

        init(source: String, target: String, bidirectional: Bool) {
            self.source = source
            self.target = target
            self.bidirectional = bidirectional
        }

        init?(_ line: String) {
            guard let range = line.range(of: #"->|=>|[⇒↔→:=：＝\t]"#, options: .regularExpression) else { return nil }
            let left = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            guard !left.isEmpty, !right.isEmpty else { return nil }
            let marker = line[range]
            self.init(source: left, target: right, bidirectional: marker != "⇒" && marker != "=>")
        }
    }

    struct File: Codable, Equatable {
        let version: Int
        let terms: [Pair]
        let preserved: [String]

        init(terms: [Pair], preserved: [String]) {
            self.version = 1
            self.terms = terms
            self.preserved = preserved
        }

        static func decode(_ data: Data, json: Bool) throws -> File {
            guard data.count <= 1_048_576 else { throw Failure.tooLarge }
            if json {
                guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == 1 else {
                    throw Failure.badJSON
                }
                guard file.terms.allSatisfy({ Pair($0.line) == $0 && Self.valid($0.source) && Self.valid($0.target) }),
                      file.preserved.allSatisfy(Self.valid) else { throw Failure.invalidLine }
                return try file.checked()
            }
            guard let raw = String(data: data, encoding: .utf8) else { throw Failure.invalidLine }
            let parsed = Glossary(raw.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}")))
            guard parsed.invalidLines.isEmpty else { throw Failure.invalidLine }
            return try parsed.file.checked()
        }

        private static func valid(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            text.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil && text.count <= 256
        }

        func checked() throws -> File {
            guard !terms.isEmpty || !preserved.isEmpty else { throw Failure.empty }
            guard terms.count + preserved.count <= 2000 else { throw Failure.tooLarge }
            guard terms.allSatisfy({ Self.valid($0.source) && Self.valid($0.target) }),
                  preserved.allSatisfy(Self.valid) else { throw Failure.invalidLine }
            return self
        }
    }

    enum Failure: LocalizedError {
        case invalidLine, tooLarge, badJSON, empty, conflict, edited
        var errorDescription: String? {
            switch self {
            case .invalidLine: return "请检查 UTF-8 编码、术语格式和空行。每个词最多 256 字符。"
            case .tooLarge: return "请将文件拆分为每份不超过 1 MB、2,000 条的词表。"
            case .badJSON: return "文件格式不受支持，请使用 FastTranslate 版本 1 词表。"
            case .empty: return "词表为空，请先添加术语或保留词。"
            case .conflict: return "请先修正格式或冲突，避免同一个词使用多种译法。"
            case .edited: return "配置已更改，请重新预览后再导入。"
            }
        }
    }

    let file: File
    let invalidLines: [Int]
    let conflicts: [String]
    private let translations: [String: String]

    init(_ text: String, preserved: String = "") {
        var entries: [Pair] = []
        var invalid: [Int] = []
        var seen = Set<Pair>()
        for (offset, raw) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard let pair = Pair(line) else { invalid.append(offset + 1); continue }
            if seen.insert(pair).inserted { entries.append(pair) }
        }
        var keep: [String] = []
        var names = Set<String>()
        for raw in preserved.split(whereSeparator: \.isNewline) {
            let name = raw.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && names.insert(name).inserted { keep.append(name) }
        }
        file = File(terms: entries, preserved: keep)
        invalidLines = invalid
        var mapping = [String: String]()
        var collisions = Set<String>()
        let retained = Set(keep.map { $0.lowercased() })
        func add(_ source: String, _ target: String) {
            let key = source.lowercased()
            if let existing = mapping[key], existing != target {
                collisions.insert(key)
            }
            if retained.contains(key), key != target.lowercased() { collisions.insert(key) }
            mapping[key] = target
        }
        for pair in entries {
            add(pair.source, pair.target)
            // Older glossary pairs were reversible for Chinese and English. / 旧版中英词对继续支持反向匹配。
            if pair.bidirectional && pair.source.contains(#/\p{Han}/#) != pair.target.contains(#/\p{Han}/#) {
                add(pair.target, pair.source)
            }
        }
        conflicts = collisions.sorted()
        translations = mapping.filter { !collisions.contains($0.key) }
    }

    init(_ profile: TranslationProfile) {
        self.init(profile.glossary, preserved: profile.preservedTerms)
    }

    var problem: String? {
        if !invalidLines.isEmpty { return "格式待修正 · 第 " + invalidLines.prefix(5).map(String.init).joined(separator: "、") + " 行" }
        if !conflicts.isEmpty { return "冲突词暂不应用 · " + conflicts.prefix(5).joined(separator: "、") }
        return nil
    }

    func applying(_ imported: File, replace: Bool) -> Glossary {
        let terms = (replace ? [] : file.terms) + imported.terms
        let preserved = (replace ? [] : file.preserved) + imported.preserved
        return Glossary(terms.map(\.line).joined(separator: "\n"), preserved: preserved.joined(separator: "\n"))
    }

    func matches(in text: String, target: TargetLanguage) -> [Pair] {
        let chinese = target == .zh || target == .zhTW
        let candidates = translations.filter { source, translation in
            if translation.contains(#/\p{Han}/#) { return chinese }
            if source.contains(#/\p{Han}/#) { return target == .en }
            return true
        }
        guard let regex = Self.matcher(Array(candidates.keys)) else { return [] }
        var seen = Set<String>()
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let term = String(text[range])
            guard let translation = candidates[term.lowercased()], seen.insert(term).inserted else { return nil }
            return Pair(source: term, target: translation, bidirectional: false)
        }
    }

    func selected(for text: String, target: TargetLanguage) -> String {
        matches(in: text, target: target).prefix(64).map { "\($0.source) → \($0.target)" }.joined(separator: "\n")
    }

    func removingNames(from text: String) -> String {
        let latin = file.terms.flatMap { [$0.source, $0.target] }.filter { !$0.contains(#/\p{Han}/#) }
        guard let pattern = Self.matcher(latin + file.preserved) else { return text }
        return pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    static func matcher(_ terms: [String]) -> NSRegularExpression? {
        guard !terms.isEmpty else { return nil }
        func word(_ c: Character?) -> Bool {
            guard let c else { return false }
            return c.isASCII && (c.isNumber || c.isLetter || c == "_")
        }
        let pattern = Set(terms).sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }.map { term in
            let left = word(term.first) ? "(?<![A-Za-z0-9_])" : ""
            let right = word(term.last) ? "(?![A-Za-z0-9_])" : ""
            return left + NSRegularExpression.escapedPattern(for: term) + right
        }.joined(separator: "|")
        return try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }
}

struct CaptionTerms {
    private let terms: Glossary
    init(_ profile: TranslationProfile) { terms = Glossary(profile) }
    func removingNames(from text: String) -> String { terms.removingNames(from: text) }
    func glossary(for text: String, direction: CaptionEntry.Direction) -> String {
        terms.selected(for: text, target: direction.targetLanguage)
    }
}
