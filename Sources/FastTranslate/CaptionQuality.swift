import Foundation

struct CaptionQuality: Codable, Equatable {
    var online: Bool
    var reconnects = 0
    var recognitionFailures = 0
    var emptyFinals = 0
    var previews = 0
    var sampledSeconds = 0
    var quietSeconds = 0
    var clippingSeconds = 0
    var noisySeconds = 0

    mutating func observe(_ health: MicrophoneHealth) {
        sampledSeconds += 1
        if health.isQuiet { quietSeconds += 1 }
        if health.isClipping { clippingSeconds += 1 }
        if health.isNoisy { noisySeconds += 1 }
    }
}

struct CaptionPreview {
    private(set) var source = ""
    private(set) var direction: CaptionEntry.Direction?
    private var lastRequest: TimeInterval = -.infinity

    mutating func resetSource() {
        source = ""
        direction = nil
    }

    mutating func shouldRequest(_ prefix: String, direction next: CaptionEntry.Direction, now: TimeInterval) -> Bool {
        guard now - lastRequest >= 1.8, prefix.count <= 480 else { return false }
        let retained = direction == next && prefix.hasPrefix(source) ? source.count : 0
        guard prefix.count - retained >= ([.zh, .yue, .ja, .ko].contains(next.sourceLanguage) ? 6 : 16),
              prefix.rangeOfCharacter(from: .letters) != nil else { return false }
        source = prefix
        direction = next
        lastRequest = now
        return true
    }
}

struct CaptionSummaryMetrics {
    let completed: Int
    let short: Int
    let compacted: Int
    let translated: Int
    let failed: Int
    let meanMilliseconds: Int?

    init(_ entries: [CaptionEntry]) {
        let finals = entries.filter { $0.unconfirmed != true }
        completed = finals.count
        compacted = entries.filter { $0.rawRecognition != nil }.count
        short = finals.filter { $0.original.unicodeScalars.filter(CharacterSet.alphanumerics.contains).count <= 3 }.count
        translated = finals.filter { !$0.translation.isEmpty && !$0.translationFailed }.count
        failed = finals.filter(\.translationFailed).count
        let times = finals.compactMap(\.translationMilliseconds)
        meanMilliseconds = times.isEmpty ? nil : times.reduce(0, +) / times.count
    }
}

enum CaptionRepetition {
    // Collapse unusually long runs of delimited words, preserving numbers and identifiers.
    // 只折叠带分隔符且连续重复过多的词组，保留数字和型号。
    private static let pattern = try? NSRegularExpression(
        pattern: #"(?<![a-zA-Z0-9_])((?:\p{Han}{1,10}|[A-Za-z]{1,12}(?: [A-Za-z]{1,10})?)[，,、。!！?？… ]{1,3})\1{7,}"#
    )

    static func compact(_ text: String) -> String {
        guard text.utf8.count >= 16, let pattern else { return text }
        return pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1$1")
    }
}

enum CaptionSpeech {
    static let probeSeconds = 0.55

    // Scan speech collected during inference, excluding the preceding segment's overlap.
    // 检查推理期间积累的音频，调用时排除上一段的重叠部分。
    static func isAudible(_ samples: [Float], threshold: Float) -> Bool {
        let window = min(samples.count, Int(probeSeconds * 16_000))
        guard window >= 1600 else { return false }
        let limit = Double(window) * Double(threshold * threshold)
        var energy = 0.0
        for i in samples.indices {
            energy += Double(samples[i] * samples[i])
            if i >= window { energy -= Double(samples[i - window] * samples[i - window]) }
            if energy >= limit { return true }
        }
        return false
    }
}
