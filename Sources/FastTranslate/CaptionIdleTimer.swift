import Foundation

enum CaptionIdleLimit: Int, CaseIterable {
    case off = 0, one = 1, five = 5, ten = 10, fifteen = 15, thirty = 30

    static let key = "captionIdleMinutes"
    static let defaultLimit = CaptionIdleLimit.ten

    var title: String { self == .off ? "不自动停止" : "\(rawValue) 分钟" }
}

struct CaptionIdleTimer {
    enum State: Equatable {
        case active
        case warning(Int)
        case stop
    }

    private var lastActivity: TimeInterval
    private var graceUntil: TimeInterval?

    init(now: TimeInterval) {
        lastActivity = now
    }

    mutating func recognize(_ text: String, now: TimeInterval) {
        guard text.rangeOfCharacter(from: .alphanumerics) != nil else { return }
        self = Self(now: now)
    }

    mutating func check(now: TimeInterval, limit: CaptionIdleLimit, pendingSpeech: Bool) -> State {
        guard limit != .off else { return .active }
        let deadline = lastActivity + TimeInterval(limit.rawValue * 60)
        // Give speech at the deadline one chance to produce a transcript, even with background noise.
        // 临近截止时仅延长一次，给识别留出时间，避免底噪无限续期。
        if now >= deadline - 1, pendingSpeech, graceUntil == nil {
            graceUntil = deadline + 5
        }
        let remaining = Int(ceil((graceUntil ?? deadline) - now))
        if remaining <= 0 { return .stop }
        return remaining <= 30 ? .warning(remaining) : .active
    }
}
