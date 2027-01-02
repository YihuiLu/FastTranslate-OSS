import AppKit
import SwiftUI

struct FollowUp: Equatable {
    let question: String
    var answer: String
}

enum ToolbarSelection: Equatable {
    case text(CapturedSelection)
    case copyOnClick(processID: pid_t, point: CGPoint, id: UUID)
}

enum ToolbarAction: Equatable {
    case request(PanelAction)
    case copy
    case read
}

enum PanelState: Equatable {
    case hidden
    case toolbar(ToolbarSelection)
    case loading(action: PanelAction, source: String)
    case result(action: PanelAction, source: String, output: String, followups: [FollowUp])
    case error(action: PanelAction, source: String, message: String)

    var translationSource: String? {
        switch self {
        case .loading(.translate, let source), .result(.translate, let source, _, _),
             .error(.translate, let source, _):
            return source
        default:
            return nil
        }
    }
}

final class PanelModel: ObservableObject {
    @Published var state: PanelState = .hidden
    @Published var canReplaceSelection = false
    @Published var notice: String?
    @Published var isStreaming = false
    @Published var translation: SelectionTranslation?
    @Published var copied = false

    // A visible stream may still be missing punctuation, terms or trailing emoji.
    // 流式片段可能缺少标点、术语或句尾表情，只有最终结果可操作。
    var completedOutput: String? {
        guard !isStreaming, case .result(_, _, let text, _) = state,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    var canReplace: Bool {
        guard canReplaceSelection, completedOutput != nil,
              case .result(.translate, _, _, _) = state else { return false }
        return true
    }
}

private final class TranslationPanel: NSPanel {
    var allowsKeyboardFocus = true
    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }
}

final class FloatingPanelController {
    static let shared = FloatingPanelController()

    let model = PanelModel()

    private lazy var panel: TranslationPanel = {
        let panel = TranslationPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        // Accept focus for text input without activating the app.
        // 文本输入时允许面板获得焦点，不激活整个应用。
        panel.becomesKeyOnlyIfNeeded = true
        let hosting = NSHostingView(rootView: PanelView(model: model))
        hosting.sizingOptions = []
        panel.contentView = hosting
        return panel
    }()

    private var currentTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var keyMonitor: Any?
    private var selection: CapturedSelection?

    private init() {
        // Escape closes the focused panel. / 面板获得焦点时按 ESC 关闭。
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, self.panel.isKeyWindow else { return event }
            self.hide()
            return nil
        }
    }

    var isVisible: Bool { model.state != .hidden && panel.isVisible }

    func isMouseInside() -> Bool {
        isVisible && !panel.ignoresMouseEvents && panel.frame.contains(NSEvent.mouseLocation)
    }

    private func resetSelection(_ captured: CapturedSelection? = nil) {
        currentTask?.cancel()
        currentTask = nil
        feedbackTask?.cancel()
        feedbackTask = nil
        Speech.shared.stop()
        if model.copied { panel.ignoresMouseEvents = false }
        model.state = .hidden
        selection = captured
        model.canReplaceSelection = captured?.canReplace ?? false
        model.isStreaming = false
        model.translation = nil
        model.copied = false
        model.notice = nil
    }

    func hide() {
        resetSelection()
        panel.orderOut(nil)
    }

    func handleSelection(_ selection: CapturedSelection, triggerMode: TriggerMode) {
        let location = NSEvent.mouseLocation
        resetSelection(selection)
        switch triggerMode {
        case .icon:
            show(.toolbar(.text(selection)), near: location)
        case .auto:
            run(.translate, text: selection.text, near: location)
        }
    }

    func offerCopySelection(in processID: pid_t, at point: CGPoint) {
        resetSelection()
        show(.toolbar(.copyOnClick(processID: processID, point: point, id: UUID())), near: NSEvent.mouseLocation)
    }

    func performToolbarAction(_ action: ToolbarAction) {
        let state = model.state
        guard case .toolbar(let source) = state, !model.isStreaming, !model.copied else { return }
        model.notice = nil
        model.isStreaming = true
        let captured: CapturedSelection?
        switch source {
        case .text(let selection):
            captured = selection
        case .copyOnClick(let processID, let point, _):
            captured = TextCapture.selectedTextForAction(
                in: processID, at: point, preserveClipboard: action != .copy, useCopy: true
            )
        }
        guard model.state == state else { return }
        model.isStreaming = false
        guard let captured else {
            model.notice = "请重新选中文字"
            show(state, near: nil)
            return
        }
        selection = captured
        model.canReplaceSelection = captured.canReplace
        switch action {
        case .request(let action):
            run(action, text: captured.text, near: nil)
        case .copy:
            // Copy-on-click already left the original rich content on the pasteboard.
            // 点击复制取词已将原始富文本留在剪贴板上，保留这些格式。
            if case .text = source, !writeToPasteboard(captured.text) { return }
            confirmCopy(dismiss: true)
        case .read:
            show(.toolbar(.text(captured)), near: nil)
            Speech.shared.toggle(captured.text)
        }
    }

    func run(_ action: PanelAction, text: String, near point: NSPoint?) {
        currentTask?.cancel()
        feedbackTask?.cancel()
        Speech.shared.stop()
        model.copied = false
        model.notice = nil
        model.isStreaming = true
        show(.loading(action: action, source: text), near: point)
        currentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                if action == .translate && self.model.translation == nil {
                    self.model.translation = SelectionTranslation(
                        text: text, source: Config.sourceLanguage, target: Config.targetLanguage, profile: TranslationProfiles.shared.current
                    )
                }
                let options = action == .translate ? self.model.translation : nil
                let output = try await TranslatorService.run(
                    action: action, text: text, targetLanguage: options?.target,
                    sourceLanguage: options?.source, profile: options?.profile
                ) { partial in
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        self.show(.result(action: action, source: text, output: partial, followups: []), near: nil)
                    }
                }
                guard !Task.isCancelled else { return }
                if action == .translate && TranslationChecks.changedNumbers(text, output) {
                    self.model.notice = "数字有变化，请对照原文核对"
                }
                self.show(.result(action: action, source: text, output: output, followups: []), near: nil)
                self.model.isStreaming = false
            } catch {
                guard !Task.isCancelled else { return }
                self.show(.error(action: action, source: text, message: error.localizedDescription), near: nil)
                self.model.isStreaming = false
            }
        }
    }

    func retry() {
        switch model.state {
        case .result(let action, let source, _, _), .error(let action, let source, _):
            run(action, text: source, near: nil)
        default:
            break
        }
    }

    func changeLanguage(_ language: TargetLanguage, source: Bool) {
        guard let text = model.state.translationSource, let current = model.translation else { return }
        let from = source ? language : current.source
        let to = source ? current.target : language
        guard from != to, to != .auto, from != current.source || to != current.target else { return }
        model.translation = SelectionTranslation(text: text, source: from, target: to, profile: current.profile)
        run(.translate, text: text, near: nil)
    }

    func reverseTranslation() {
        guard let source = model.state.translationSource, model.translation != nil else { return }
        model.translation?.reverse()
        run(.translate, text: source, near: nil)
    }

    func applyTone(_ tone: TranslationTone) {
        guard let source = model.state.translationSource, let current = model.translation,
              current.profile.tone != tone else { return }
        model.translation?.profile.tone = tone
        run(.translate, text: source, near: nil)
    }

    func readOutput() {
        guard let text = model.completedOutput else { return }
        Speech.shared.toggle(text)
    }

    func copyOutput() {
        guard let text = model.completedOutput, writeToPasteboard(text) else { return }
        confirmCopy(dismiss: false)
    }

    private func writeToPasteboard(_ text: String) -> Bool {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        guard clipboard.setString(text, forType: .string) else {
            model.notice = "复制失败，请重试"
            show(model.state, near: nil)
            return false
        }
        return true
    }

    private func confirmCopy(dismiss: Bool) {
        model.notice = nil
        model.copied = true
        panel.ignoresMouseEvents = dismiss
        show(model.state, near: nil)
        feedbackTask?.cancel()
        feedbackTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(dismiss ? 650 : 1500)) } catch { return }
            guard !Task.isCancelled else { return }
            if dismiss { self?.hide() }
            else { self?.model.copied = false }
        }
    }

    func replaceSelection(source: String, output: String) {
        guard model.canReplace, model.completedOutput == output, source == model.state.translationSource,
              let selection, selection.text == source else { return }
        if TextCapture.replaceSelection(original: source, in: selection.processID, with: output) {
            hide()
        } else {
            model.notice = "无法替换原文，请复制译文后粘贴。"
            show(model.state, near: nil)
        }
    }

    func askFollowUp(_ question: String) {
        guard !model.isStreaming, case .result(let action, let source, let output, var followups) = model.state,
              followups.last?.answer != "" else { return }
        model.notice = nil
        followups.append(FollowUp(question: question, answer: ""))
        show(.result(action: action, source: source, output: output, followups: followups), near: nil)

        currentTask?.cancel()
        currentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var messages: [[String: String]] = [
                ["role": "system", "content": "用户正在处理以下这段文字，后续问题都围绕它回答，用中文简洁回答。\n\n\(source)"],
                ["role": "assistant", "content": output],
            ]
            for followUp in followups.dropLast() {
                messages.append(["role": "user", "content": followUp.question])
                messages.append(["role": "assistant", "content": followUp.answer])
            }
            messages.append(["role": "user", "content": question])

            do {
                let answer = try await TranslatorService.chat(messages: messages)
                guard !Task.isCancelled else { return }
                if case .result(let a, let s, let o, var fs) = self.model.state,
                   fs.last?.question == question {
                    fs[fs.count - 1].answer = answer
                    self.show(.result(action: a, source: s, output: o, followups: fs), near: nil)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.model.notice = error.localizedDescription
                self.show(.result(action: action, source: source, output: output, followups: Array(followups.dropLast())), near: nil)
            }
        }
    }

    private func show(_ state: PanelState, near point: NSPoint?) {
        var width = state.windowWidth
        if case .toolbar = state {
            panel.allowsKeyboardFocus = false
            if model.notice != nil { width = max(width, 140 * Config.uiScale.factor) }
        } else {
            panel.allowsKeyboardFocus = true
        }
        let noticeHeight = model.notice == nil ? 0 : ceil(24 * Config.uiScale.factor)
        model.state = state
        let screen = point.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
            ?? panel.screen ?? NSScreen.main
        let maxHeight = (screen?.visibleFrame.height ?? 640) - 24
        let height = min(state.windowHeight + noticeHeight, maxHeight)
        resize(to: NSSize(width: width, height: height))
        if let point { positionPanel(near: point) }
        clampToScreen()
        if !panel.isVisible {
            panel.orderFront(nil)
        }
    }

    private func resize(to size: NSSize) {
        let oldFrame = panel.frame
        guard oldFrame.size != size else { return }
        let origin = NSPoint(x: oldFrame.minX, y: oldFrame.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    private func positionPanel(near point: NSPoint) {
        let size = panel.frame.size
        var origin = NSPoint(x: point.x + 12, y: point.y - size.height - 12)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            if origin.x + size.width > frame.maxX { origin.x = frame.maxX - size.width - 8 }
            if origin.x < frame.minX { origin.x = frame.minX + 8 }
            if origin.y < frame.minY { origin.y = point.y + 20 }
        }
        panel.setFrameOrigin(origin)
    }

    private func clampToScreen() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        var origin = panel.frame.origin
        origin.x = min(max(origin.x, frame.minX + 4), frame.maxX - panel.frame.width - 4)
        origin.y = min(max(origin.y, frame.minY + 4), frame.maxY - panel.frame.height - 4)
        panel.setFrameOrigin(origin)
    }
}
