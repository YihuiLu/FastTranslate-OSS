import AppKit

@MainActor
struct CaptionQuitPrompt {
    let unsaved: Bool
    let translating: Bool

    func confirm(save: () -> Bool, present: @MainActor (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }) -> Bool {
        guard unsaved || translating else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = unsaved ? "退出前要保存这场同传吗？" : "还有译文未返回，要退出吗？"
        var details: [String] = []
        if unsaved { details.append("只保存本次不会更改自动保存设置。放弃未保存的内容后无法恢复。") }
        if translating { details.append("现在退出将中止仍在等待的翻译。可返回同传，稍后再退出。") }
        alert.informativeText = details.joined(separator: "\n")
        alert.addButton(withTitle: "返回同传")
        if unsaved { alert.addButton(withTitle: "保存本次并退出") }
        let quit = alert.addButton(withTitle: unsaved ? "放弃未保存内容并退出" : "仍然退出")
        quit.hasDestructiveAction = true
        switch present(alert) {
        case .alertSecondButtonReturn: return !unsaved || save()
        case .alertThirdButtonReturn: return unsaved
        default: return false
        }
    }
}
