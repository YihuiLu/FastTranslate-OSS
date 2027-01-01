import AppKit
import SwiftUI

@MainActor
final class CaptionWindowController: NSObject, NSWindowDelegate {
    static let shared = CaptionWindowController()
    let session = CaptionSession()
    private(set) lazy var onlinePreferences = OnlineCaptionPreferences()
    private var floatingPanel: NSPanel?

    var isFloatingVisible: Bool { floatingPanel?.isVisible == true }
    var hasVisibleWindow: Bool { isFloatingVisible }

    func toggleSession(openMainWindow: Bool = false) {
        switch session.controlAction {
        case .start:
            if session.hasUnsavedTranscript { showMain(); return }
            if session.recognitionSource == .online && onlinePreferences.hasPendingChanges {
                showMain()
                onlinePreferences.showPendingChanges = true
                return
            }
            if session.needsSetup {
                session.clearFinishedSession()
                showMain()
            } else if openMainWindow && !isFloatingVisible {
                showMain()
            }
            Task { await session.start() }
        case .stop, .cancelStart:
            Task { await session.stop() }
        case .finishing:
            break
        }
    }

    private func setDockVisible(_ visible: Bool) {
        if visible {
            if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        } else {
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.refreshDockVisibility() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === floatingPanel {
            setDockVisible(false)
        }
    }

    func reopenCaptionWindow() -> Bool {
        if let floatingPanel, floatingPanel.isVisible {
            floatingPanel.orderFrontRegardless()
            return true
        }
        return false
    }

    func showMain() {
        (NSApp.delegate as? AppDelegate)?.showWorkspace(.live)
    }

    func showFloating() {
        (NSApp.delegate as? AppDelegate)?.hideWorkspace()
        setDockVisible(true)
        if floatingPanel == nil {
            let panel = CaptionPanel(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 250),
                styleMask: [.borderless, .resizable, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.delegate = self
            panel.title = "FastTranslate · 悬浮字幕"
            panel.minSize = NSSize(width: 360, height: 150)
            panel.maxSize = NSSize(width: 2400, height: 1600)
            panel.level = .floating
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: FloatingCaptionView(session: session, controller: self))
            if let screen = NSScreen.main {
                var frame = panel.frame
                frame.origin.x = screen.visibleFrame.midX - frame.width / 2
                frame.origin.y = screen.visibleFrame.minY + 70
                panel.setFrame(frame, display: true)
            }
            floatingPanel = panel
        }
        floatingPanel?.orderFront(nil)
    }

    func hideFloating() {
        floatingPanel?.orderOut(nil)
        setDockVisible(false)
    }

    func showRecords() {
        (NSApp.delegate as? AppDelegate)?.showWorkspace(.records)
    }
}

private final class CaptionPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct FloatingCaptionView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var session: CaptionSession
    let controller: CaptionWindowController
    @AppStorage("floatingCaptionOpacity") private var opacity = 0.90
    @AppStorage("floatingCaptionFontSize") private var fontSize = 24.0
    @AppStorage("floatingCaptionMinimal") private var minimal = false
    @AppStorage("captionShowUnconfirmed") private var showUnconfirmed = false
    @AppStorage("captionShowOriginal") private var showOriginal = true

    private var visibleEntries: [CaptionEntry] {
        CaptionVisibleEntries.filter(session.entries, showUnconfirmed: showUnconfirmed)
    }

    private var backdrop: Color {
        scheme == .dark ? Color(red: 0.047, green: 0.085, blue: 0.17) : Color.ftSurface
    }

    private var dragGrip: some View {
        Image(systemName: "circle.grid.2x2.fill")
            .font(.system(size: 11))
            .frame(width: 24, height: 29)
            .foregroundStyle(.secondary)
            .overlay(WindowDragView())
            .help("拖动悬浮字幕")
    }

    private var opacityControl: some View {
        HStack(spacing: 6) {
            Text("背景")
            Slider(value: $opacity, in: 0.0...1.0, step: 0.05)
                .tint(Color.ftBlue)
                .controlSize(.small)
                .frame(width: 77)
                .accessibilityLabel("背景不透明度")
            Text(opacity, format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit())
                .frame(width: 34, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("调节悬浮字幕背景不透明度")
    }

    private var displayMenu: some View {
        Menu {
            Picker("字幕字号", selection: $fontSize) {
                ForEach([16.0, 18.0, 21.0, 24.0, 26.0, 32.0, 40.0], id: \.self) { size in
                    Text("\(Int(size)) 磅").tag(size)
                }
            }
            Menu("背景不透明度") {
                ForEach([0, 25, 50, 75, 90, 100], id: \.self) { percent in
                    Button("\(percent)%") { opacity = Double(percent) / 100 }
                }
            }
            Divider()
            Toggle("显示原文", isOn: $showOriginal)
            Toggle("显示未定稿", isOn: $showUnconfirmed)
            Button("查看记录") { controller.showRecords() }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("字幕显示选项")
        .help("字号、不透明度、原文、未定稿和记录")
    }

    private var activity: some View {
        HStack(spacing: 7) {
            if session.isRunning {
                AudioLevelMeter(level: session.inputLevel)
                Text(session.formattedElapsed)
                    .font(.system(.callout, design: .monospaced))
            } else {
                Text(session.entries.isEmpty ? "AI 同传" : "同传已结束")
                    .fontWeight(.medium)
            }
        }
        .foregroundStyle(Color.captionAccent)
        .fixedSize()
    }

    private var fontControls: some View {
        HStack(spacing: 2) {
            FTIconButton("缩小字幕", "minus") { fontSize = max(16, fontSize - 2) }
                .disabled(fontSize <= 16)
            Text("字").font(.callout).foregroundStyle(.secondary)
            FTIconButton("放大字幕", "plus") { fontSize = min(40, fontSize + 2) }
                .disabled(fontSize >= 40)
        }
    }

    @ViewBuilder private var actionButton: some View {
        if session.hasUnsavedTranscript {
            Button("保存本次") {
                if session.saveFinishedSession() { controller.showMain() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        } else {
            CaptionControlButton(action: session.controlAction, compact: true) { controller.toggleSession() }
                .fixedSize()
        }
    }

    private var controlBar: some View {
        HStack(spacing: 7) {
            dragGrip
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    activity
                    Spacer(minLength: 10)
                    fontControls
                    opacityControl
                    toggleOriginal
                }
                HStack(spacing: 8) {
                    activity
                    Spacer(minLength: 4)
                    opacityControl
                    toggleOriginal
                }
                HStack {
                    activity
                    Spacer(minLength: 4)
                    toggleOriginal
                }
                HStack { Spacer(minLength: 0); toggleOriginal }
            }
            .frame(maxWidth: .infinity)
            displayMenu
            FTIconButton("极简字幕", "arrow.down.right.and.arrow.up.left") { minimal = true }
            FTIconButton("返回主窗", "pip.exit") { controller.showMain() }
            actionButton
            FTIconButton("隐藏悬浮字幕", "xmark") { controller.hideFloating() }
        }
        .padding(.horizontal, 12)
        .frame(height: 49)
        .background(WindowDragView())
        .background((scheme == .dark ? Color.black : Color.white).opacity(0.16))
    }

    private var toggleOriginal: some View {
        FTIconButton(showOriginal ? "隐藏原文" : "显示原文", showOriginal ? "eye" : "eye.slash") {
            showOriginal.toggle()
        }
    }

    private var minimalBar: some View {
        HStack(spacing: 10) {
            dragGrip
            Button { minimal = false } label: {
                Label("显示工具条", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.plain)
            FTIconButton("返回主窗", "pip.exit") { controller.showMain() }
            actionButton
        }
        .foregroundStyle(.white)
        .padding(.vertical, 4)
        .padding(.horizontal, 12)
        .background(WindowDragView())
        .background(Color(red: 0.04, green: 0.07, blue: 0.14).opacity(0.82), in: Capsule())
        .environment(\.colorScheme, .dark)
        .padding(.bottom, 9)
    }

    @ViewBuilder private var transcript: some View {
        if session.isPreparing || (session.entries.isEmpty && !session.isRunning) {
            VStack(spacing: 8) {
                if session.isPreparing {
                    ProgressView().controlSize(.small)
                    Text(session.isStopping ? "正在取消启动…" : "正在准备音频和识别服务…")
                } else {
                    Text(session.mode.rawValue + " · " + session.recognitionSource.title).fontWeight(.medium)
                    Text("点「开始同传」收听，返回主窗可更改设置")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if minimal {
            MinimalCaptionText(
                latest: visibleEntries.last, partial: session.partialOriginal, draft: session.partialTranslation,
                showOriginal: showOriginal, fontSize: fontSize, running: session.isRunning
            )
        } else {
            TranscriptList(entries: visibleEntries, partial: session.partialOriginal,
                           draft: session.partialTranslation, compact: true, running: session.isRunning)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !minimal {
                controlBar
                Divider()
            }
            CaptionIdleWarning(session: session)
            transcript
            if let hint = session.errorMessage ?? session.networkStatus ?? session.notice ?? session.microphoneWarning
                ?? (session.isRunning && session.mode.usesMicrophone ? session.microphoneHealth.hint : nil) {
                Text(hint)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .help(hint)
            }
            if minimal { minimalBar }
        }
        .environment(\.colorScheme, minimal ? .dark : scheme)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: minimal || scheme == .dark ? .black.opacity(0.8) : .white.opacity(0.9),
                radius: minimal || opacity < 0.65 ? 2 : 0, y: 1)
        .background(minimal ? Color.clear : backdrop.opacity(opacity))
        .overlay {
            if !minimal {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.14))
            }
        }
        .overlay(ResizeHandles())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(3)
    }
}

private struct MinimalCaptionText: View {
    let latest: CaptionEntry?
    let partial: String
    let draft: String
    let showOriginal: Bool
    let fontSize: Double
    let running: Bool

    private var original: String {
        if !partial.isEmpty { return showOriginal ? partial : "" }
        guard let latest, showOriginal || latest.unconfirmed == true || latest.translationFailed else { return "" }
        return latest.original
    }

    private var translation: String {
        if !partial.isEmpty { return draft.isEmpty ? "正在识别…" : "预译 · " + draft }
        guard let latest else { return running ? "正在聆听…" : "同传已结束" }
        if latest.unconfirmed == true { return "识别中断 · 未定稿" }
        if latest.translationFailed { return "翻译失败，返回主窗可重试" }
        return latest.translation.isEmpty ? "正在翻译…" : latest.translation
    }

    var body: some View {
        VStack(spacing: 5) {
            if !original.isEmpty {
                Text(original)
                    .font(.system(size: fontSize * 0.76))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(2)
            }
            Text(translation)
                .font(.system(size: fontSize * 1.08, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(3)
                .layoutPriority(1)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.68)
        .padding(.horizontal, 22)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: .black, radius: 2, y: 1)
        .background(WindowDragView())
    }
}

private struct ResizeHandles: View {
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    CaptionResizeView(edges: [.left, .top]).frame(width: 14, height: 14)
                    CaptionResizeView(edges: [.top]).frame(maxWidth: .infinity, maxHeight: 8)
                    CaptionResizeView(edges: [.right, .top]).frame(width: 14, height: 14)
                }
                HStack(spacing: 0) {
                    CaptionResizeView(edges: [.left]).frame(maxWidth: 8, maxHeight: .infinity)
                    Spacer()
                    CaptionResizeView(edges: [.right]).frame(maxWidth: 8, maxHeight: .infinity)
                }
                HStack(spacing: 0) {
                    CaptionResizeView(edges: [.left, .bottom]).frame(width: 14, height: 14)
                    CaptionResizeView(edges: [.bottom]).frame(maxWidth: .infinity, maxHeight: 8)
                    CaptionResizeView(edges: [.right, .bottom]).frame(width: 14, height: 14)
                }
            }
        }
    }
}

struct WindowDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView { WindowDragNSView() }
    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

final class WindowDragNSView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

private struct CaptionResizeView: NSViewRepresentable {
    let edges: ResizeEdges
    func makeNSView(context: Context) -> CaptionResizeNSView {
        CaptionResizeNSView(edges: edges)
    }
    func updateNSView(_ nsView: CaptionResizeNSView, context: Context) {
        nsView.edges = edges
    }
}

private struct ResizeEdges: OptionSet {
    let rawValue: Int
    static let left = ResizeEdges(rawValue: 1)
    static let right = ResizeEdges(rawValue: 2)
    static let top = ResizeEdges(rawValue: 4)
    static let bottom = ResizeEdges(rawValue: 8)
}

private final class CaptionResizeNSView: NSView {
    var edges: ResizeEdges
    private var initialFrame: NSRect = .zero
    private var initialMouse: NSPoint = .zero
    private var tracking: NSTrackingArea?

    init(edges: ResizeEdges) {
        self.edges = edges
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(tracking!)
    }

    override func mouseEntered(with event: NSEvent) {
        if edges == [.left, .right] || edges == [.left] || edges == [.right] {
            NSCursor.resizeLeftRight.set()
        } else if edges == [.top] || edges == [.bottom] {
            NSCursor.resizeUpDown.set()
        } else {
            NSCursor.openHand.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        initialFrame = window?.frame ?? .zero
        initialMouse = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - initialMouse.x
        let dy = mouse.y - initialMouse.y
        var frame = initialFrame
        if edges.contains(.right) {
            frame.size.width = max(window.minSize.width, initialFrame.width + dx)
        }
        if edges.contains(.left) {
            let width = max(window.minSize.width, initialFrame.width - dx)
            frame.origin.x = initialFrame.maxX - width
            frame.size.width = width
        }
        if edges.contains(.top) {
            frame.size.height = max(window.minSize.height, initialFrame.height + dy)
        }
        if edges.contains(.bottom) {
            let height = max(window.minSize.height, initialFrame.height - dy)
            frame.origin.y = initialFrame.maxY - height
            frame.size.height = height
        }
        window.setFrame(frame, display: true)
    }
}
