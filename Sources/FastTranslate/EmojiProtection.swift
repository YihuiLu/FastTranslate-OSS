import Foundation

struct EmojiProtection {
    typealias Update = (String) async -> Void
    private let original: String
    private let parts: [Substring]
    private let markerPrefix: String
    private let markers: [String]

    init?(_ text: String) {
        let ranges = TranslationEmoji.ranges(in: text)
        guard !ranges.isEmpty else { return nil }
        original = text

        // Keep edge emoji, adjacent runs and their surrounding spaces entirely local.
        // 首尾表情、连续表情及周围空白都留在本机，保留原始格式。
        var start = text.startIndex
        var parts: [Substring] = []
        for range in ranges + [text.endIndex..<text.endIndex] {
            let fragment = text[start..<range.lowerBound]
            start = range.upperBound
            guard Self.hasContent(fragment),
                  let first = fragment.firstIndex(where: { !$0.isWhitespace }),
                  let last = fragment.lastIndex(where: { !$0.isWhitespace }) else { continue }
            parts.append(fragment[first...last])
        }
        self.parts = parts
        var prefix = "⟦E"
        while text.contains(prefix) { prefix.append("X") }
        markerPrefix = prefix
        markers = parts.indices.dropFirst().map { "\(prefix)\($0)⟧" }
    }

    var languageText: String { parts.joined(separator: " ") }

    private static func hasContent(_ text: Substring) -> Bool {
        text.contains { !$0.isWhitespace && !$0.isPunctuation }
    }

    private var body: String {
        var result = ""
        for (i, part) in parts.enumerated() {
            // Isolate markers on their own line so word reordering stays within each clause.
            // 标记独占一行，让翻译服务在各分句内部调整语序。
            if i > 0 { result += "\n" + markers[i - 1] + "\n" }
            result += part
        }
        return result
    }

    private func translatedPart(_ text: Substring, index: Int, complete: Bool) -> String? {
        if !markers.isEmpty {
            guard !text.contains(markerPrefix) else { return nil }
            if (text.contains("⟦") || text.contains("⟧")) && !parts[index].contains("⟦") { return nil }
        }
        // The provider received no emoji. Remove any it invented before restoring the originals.
        // 服务端未收到原文表情，先移除它自行补出的表情，再按原序还原。
        var clean = String(text)
        for range in TranslationEmoji.ranges(in: clean).reversed() { clean.removeSubrange(range) }
        if complete && !Self.hasContent(clean[...]) { return nil }
        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Validate each boundary before displaying it, including during streaming.
    // 流式显示和最终输出都要检查表情边界，避免显示缺损或错序标记。
    private func restore(_ output: String, final: Bool) -> String? {
        var result = ""
        var start = original.startIndex
        var remaining = output[...]
        for (i, part) in parts.enumerated() {
            let match = i < markers.count ? remaining.range(of: markers[i]) : nil
            if final && i < markers.count && match == nil { return nil }
            let end = match?.lowerBound ?? remaining.endIndex
            guard let translated = translatedPart(remaining[..<end], index: i, complete: final || match != nil) else {
                return nil
            }
            result += original[start..<part.startIndex]
            result += translated
            start = part.endIndex
            guard let match else { break }
            remaining = remaining[match.upperBound...]
        }
        if final { result += original[start...] }
        return result
    }

    func translate(
        onUpdate: Update?,
        using request: (String, [String], Update?) async throws -> String
    ) async throws -> String {
        guard !parts.isEmpty else { return original }
        let stream: Update? = onUpdate.map { update in
            { partial in
                if let text = restore(partial, final: false), !text.isEmpty { await update(text) }
            }
        }
        let output = try await request(body, markers, stream)
        if let restored = restore(output, final: true) { return restored }

        // Bound extra requests if the model rewrites a marker. Never retry network failures here.
        // 仅在模型改写标记时分段补译，限制额外请求次数，不重试网络错误。
        guard !markers.isEmpty, parts.count <= 6 else { throw TranslatorError.emojiMismatch }
        var result = ""
        var start = original.startIndex
        for (i, part) in parts.enumerated() {
            try Task.checkCancellation()
            let output = try await request(String(part), [], nil)
            guard let translated = translatedPart(output[...], index: i, complete: true) else {
                throw TranslatorError.emojiMismatch
            }
            result += original[start..<part.startIndex]
            result += translated
            start = part.endIndex
        }
        result += original[start...]
        return result
    }
}
