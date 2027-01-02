import SwiftUI
import AppKit

enum CaptionLayout: String, CaseIterable, Identifiable {
    case dual = "双栏"
    case single = "单栏"
    var id: String { rawValue }
}

enum CaptionControlAction {
    case start, stop, cancelStart, finishing

    var title: String {
        switch self {
        case .start: return "开始同传"
        case .stop: return "结束同传"
        case .cancelStart: return "取消启动"
        case .finishing: return "正在结束…"
        }
    }

    var symbol: String {
        switch self {
        case .start: return "play.fill"
        case .stop: return "stop.fill"
        case .cancelStart: return "xmark"
        case .finishing: return "hourglass"
        }
    }

    var menuSymbol: String {
        switch self {
        case .start: return "play.circle.fill"
        case .stop: return "stop.circle.fill"
        case .cancelStart: return "xmark.circle"
        case .finishing: return symbol
        }
    }
}

struct CaptionControlButton: View {
    let action: CaptionControlAction
    var compact = false
    let perform: () -> Void
    @State private var hovered = false

    private var fill: Color {
        switch action {
        case .start: return Color(red: 0.145, green: 0.349, blue: 0.882)
        case .stop, .cancelStart: return Color(red: 0.80, green: 0.19, blue: 0.27)
        case .finishing: return .gray
        }
    }

    var body: some View {
        Button(action: perform) {
            Label(action.title, systemImage: action.symbol)
                .font(.system(size: compact ? 12 : (action == .start ? 16 : 14), weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, compact ? 11 : (action == .start ? 34 : 17))
                .frame(height: compact ? 30 : (action == .start ? 48 : 40))
                .background {
                    RoundedRectangle(cornerRadius: compact ? 7 : 9)
                        .fill(fill.opacity(hovered ? 0.8 : 1))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .disabled(action == .finishing)
        .help(action.title)
        .accessibilityIdentifier("caption-session-control")
    }
}

struct CaptionIdleWarning: View {
    @ObservedObject var session: CaptionSession

    var body: some View {
        if let seconds = session.idleWarning {
            HStack(spacing: 10) {
                Label("未识别到说话，\(seconds) 秒后停止", systemImage: "timer")
                    .monospacedDigit()
                Button("继续收听") { session.continueListening() }
                    .controlSize(.small)
            }
            .font(.caption)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(.orange.opacity(0.14))
        }
    }
}

struct CaptionIdlePicker: View {
    @ObservedObject var session: CaptionSession

    var body: some View {
        Picker("静音自动停止", selection: $session.idleLimit) {
            ForEach(CaptionIdleLimit.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .help("连续未识别到说话时自动结束同传，按当前设置保存记录。停止前 30 秒可选择继续收听。")
    }
}

struct CaptionCostButton: View {
    var body: some View {
        Button {
            NotificationCenter.default.post(name: .showCostEstimate, object: nil)
        } label: {
            Label("费用估算", systemImage: "function")
        }
        .buttonStyle(.link)
        .fixedSize()
    }
}

struct LiveCaptionView: View {
    @ObservedObject var session: CaptionSession
    let controller: CaptionWindowController
    @AppStorage("captionLayout") private var layout = CaptionLayout.single
    @AppStorage("captionColumnsFlipped") private var flipped = false
    @AppStorage("captionShowUnconfirmed") private var showUnconfirmed = false
    @AppStorage("captionShowOriginal") private var showOriginal = true
    @State private var confirmReset = false
    @State private var copied = false

    private var useColumns: Bool { layout == .dual && session.activeLanguages.mode == .twoWay }

    private var configuring: Bool {
        !session.isRunning && !session.isPreparing && !session.isStopping && session.entries.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            if !configuring { header }
            CaptionIdleWarning(session: session)
            if let error = session.errorMessage {
                messageBar(error, color: .red) { session.errorMessage = nil }
            }
            if let notice = session.notice {
                messageBar(notice, color: .orange) { session.notice = nil }
            }
            if configuring {
                CaptionSetupView(session: session, models: session.modelManager, preferences: controller.onlinePreferences) {
                    controller.toggleSession()
                }
            } else if session.isPreparing {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text(session.isStopping ? "正在取消启动…" :
                         session.networkStatus ?? (session.recognitionSource == .online ? "正在连接线上识别并启动音频…" : "正在加载本地模型并启动音频…"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 12) {
                    if !useColumns {
                        transcriptColumn(nil)
                    } else {
                        transcriptColumn(flipped ? session.activeLanguages.forward : session.activeLanguages.forward.reversed)
                        transcriptColumn(flipped ? session.activeLanguages.forward.reversed : session.activeLanguages.forward)
                    }
                }
                .padding(.horizontal, !useColumns ? 0 : 16)
                .padding(.vertical, !useColumns ? 0 : 12)
                Divider()
                CaptionQualityBar(session: session)
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .background(Color.ftCanvas)
        .alert("这场同传尚未保存在本机", isPresented: $confirmReset) {
            Button("保存并继续") {
                if session.saveFinishedSession() { session.clearFinishedSession() }
            }
            Button("放弃本次记录", role: .destructive) { session.clearFinishedSession() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("返回设置将清空当前字幕。只保存本次不会开启自动保存。")
        }
        .onChange(of: session.isRunning) { _ in copied = false }
    }

    private var header: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                Circle().fill(session.isRunning ? Color.captionAccent : Color.secondary).frame(width: 8, height: 8)
                Text(session.isStopping ? "正在结束" : session.isPreparing ? "正在启动" : session.isRunning ? "正在聆听" : "同传已结束")
                if !session.isPreparing { Text(session.formattedElapsed).monospacedDigit() }
            }
            .foregroundStyle(session.isRunning ? Color.captionAccent : .secondary)
            .font(.system(size: 14, weight: .semibold))
            .fixedSize()
            Divider().frame(height: 18)
            Label(session.mode.rawValue, systemImage: session.mode.symbol)
                .foregroundStyle(.secondary)
            if session.isRunning {
                Text(session.backend?.rawValue ?? session.recognitionSource.title)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if !session.isPreparing {
                FTIconButton(showOriginal ? "隐藏原文" : "显示原文", showOriginal ? "eye" : "eye.slash") {
                    showOriginal.toggle()
                }
                Menu {
                    if session.activeLanguages.mode == .twoWay {
                        Picker("显示布局", selection: $layout) {
                            ForEach(CaptionLayout.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.inline)
                        if useColumns {
                            Button("交换左右栏") { flipped.toggle() }
                        }
                        Divider()
                    }
                    Toggle("显示原文", isOn: $showOriginal)
                    Toggle("显示未定稿", isOn: $showUnconfirmed)
                } label: {
                    Image(systemName: !useColumns ? "rectangle.grid.1x2" : "rectangle.split.2x1")
                        .font(.system(size: 15, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("字幕布局")
                .help("字幕布局、原文与未定稿")
            }
            if session.isRunning || session.isPreparing || session.isStopping {
                if session.isRunning && !session.isStopping {
                    Button { controller.showFloating() } label: {
                        Label("悬浮字幕", systemImage: "pip.enter")
                            .font(.system(size: 14, weight: .medium))
                            .padding(.horizontal, 15)
                            .frame(height: 39)
                            .background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ftBorder))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("切换到悬浮字幕，继续当前同传")
                }
                CaptionControlButton(action: session.controlAction) { controller.toggleSession() }
            } else {
                finishedControls
            }
        }
        .padding(.horizontal, 26)
        .frame(height: 70)
        .background(Color.ftSurface)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var finishedControls: some View {
        HStack(spacing: 13) {
            FTIconButton(copied ? "已复制双语字幕" : "复制双语字幕", copied ? "checkmark" : "doc.on.doc") {
                let text = CaptionRecord.copyText(session.entries)
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
            }
            if session.hasUnsavedTranscript {
                Button {
                    if session.saveFinishedSession() {
                        session.selectRecord()
                        controller.showRecords()
                    }
                } label: { Label("保存本次", systemImage: "square.and.arrow.down") }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                Button {
                    session.selectRecord()
                    controller.showRecords()
                } label: { Label("查看记录", systemImage: "clock.arrow.circlepath") }
                .controlSize(.large)
            }
            Button {
                if session.hasUnsavedTranscript { confirmReset = true }
                else { session.clearFinishedSession() }
            } label: { Label("同传设置", systemImage: "slider.horizontal.3") }
            .controlSize(.large)
        }
    }

    private func transcriptColumn(_ direction: CaptionEntry.Direction?) -> some View {
        let entries = CaptionVisibleEntries.filter(session.entries, direction: direction, showUnconfirmed: showUnconfirmed)
        let showsPartial = direction == nil || session.partialDirection == direction
        return VStack(spacing: 0) {
            if let direction {
                HStack(spacing: 8) {
                    Circle().fill(direction == session.activeLanguages.forward.reversed ? Color.ftBlue : Color.captionAccent).frame(width: 7, height: 7)
                    Text(direction.label).fontWeight(.semibold)
                    Spacer()
                    Text("\(entries.count) 条").foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color.ftSurface)
                Divider()
            }
            TranscriptList(entries: entries, partial: showsPartial ? session.partialOriginal : "",
                           draft: showsPartial ? session.partialTranslation : "", compact: false, running: session.isRunning)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ftCanvas)
        .clipShape(RoundedRectangle(cornerRadius: direction == nil ? 0 : 14, style: .continuous))
        .overlay {
            if direction != nil { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ftBorder) }
        }
    }

    private func messageBar(_ text: String, color: Color, dismiss: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
        }
        .foregroundColor(color)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(color.opacity(0.08))
    }
}

enum CaptionVisibleEntries {
    static let livePageSize = 180

    // Keep the live UI small, but pin the oldest visible row while the user reviews history.
    // 跟随同传时限制界面行数，手动回看时保留已经加载的历史。
    static func window(count: Int, running: Bool, firstLoaded: Int?) -> Range<Int> {
        let first = running ? max(0, count - livePageSize) : 0
        return min(first, max(0, firstLoaded ?? first))..<count
    }

    static func filter(_ entries: [CaptionEntry], direction: CaptionEntry.Direction? = nil, showUnconfirmed: Bool) -> [CaptionEntry] {
        if direction == nil && (showUnconfirmed || !entries.contains { $0.unconfirmed == true }) { return entries }
        return entries.filter {
            (direction == nil || $0.direction == direction) && (showUnconfirmed || $0.unconfirmed != true)
        }
    }
}

struct AudioLevelMeter: View {
    let level: Float

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(level * 25 > Float(index) ? Color.captionAccent : Color.primary.opacity(0.14))
                    .frame(width: 4, height: CGFloat(5 + index * 2))
            }
        }
    }
}

struct TranscriptList: View {
    let entries: [CaptionEntry]
    let partial: String
    let draft: String
    let compact: Bool
    var running = true
    @AppStorage("floatingCaptionFontSize") private var fontSize = 21.0
    @State private var followLatest = true
    @State private var firstLoaded: Int?
    @AppStorage("captionShowOriginal") private var showOriginal = true

    var body: some View {
        let window = CaptionVisibleEntries.window(count: entries.count, running: running, firstLoaded: firstLoaded)
        ScrollViewReader { proxy in
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(spacing: compact ? 10 : 4) {
                        if entries.isEmpty && partial.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "waveform")
                                    .font(.system(size: 30))
                                Text(running ? "正在聆听，识别后会在这里显示字幕" : "本栏没有可显示的字幕")
                                    .font(compact ? .caption : .body)
                            }
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, compact ? 8 : 80)
                        }
                        if window.lowerBound > 0 {
                            Button("查看较早字幕（还有 \(window.lowerBound) 条）") {
                                followLatest = false
                                let earlier = max(0, window.lowerBound - CaptionVisibleEntries.livePageSize)
                                firstLoaded = earlier
                                let anchor = entries[earlier].id
                                DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
                            }
                            .buttonStyle(.link)
                            .padding(.vertical, 8)
                        }
                        ForEach(entries[window]) { entry in
                            CaptionEntryView(entry: entry, compact: compact, highlighted: !compact && partial.isEmpty && entry.id == entries.last?.id)
                                .id(entry.id)
                        }
                        if !partial.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(draft.isEmpty ? "正在识别" : "预译 · 定稿后校正", systemImage: "waveform")
                                    .font(.caption)
                                    .foregroundColor(Color.captionAccent)
                                if showOriginal {
                                    Text(partial)
                                        .font(.system(size: compact ? fontSize * 0.78 : 16))
                                        .foregroundColor(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                if !draft.isEmpty {
                                    Text(draft)
                                        .font(.system(size: compact ? fontSize : 20, weight: .semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .foregroundColor(.primary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(compact ? 10 : 16)
                            .background(compact ? Color.clear : Color.ftSurface, in: RoundedRectangle(cornerRadius: 13))
                            .id("partial")
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, compact ? 12 : 22)
                    .padding(.vertical, compact ? 8 : 16)
                    .frame(maxWidth: compact ? .infinity : 900)
                    .frame(maxWidth: .infinity)
                }
                .modifier(TranscriptScrollTracking(followLatest: $followLatest))
                if !followLatest {
                    Button {
                        followLatest = true
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                    } label: {
                        Label("回到最新", systemImage: "arrow.down.circle.fill")
                            .font(.caption)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                }
            }
            .onAppear { scrollToLatest(proxy) }
            .onChange(of: followLatest) { follows in
                if follows { firstLoaded = nil }
                else if firstLoaded == nil { firstLoaded = window.lowerBound }
            }
            .onChange(of: running) { if $0 { followLatest = true; firstLoaded = nil } }
            .onChange(of: entries.last?.translation) { _ in scrollToLatest(proxy) }
            .onChange(of: entries.count) { _ in scrollToLatest(proxy) }
            .onChange(of: fontSize) { _ in if compact { scrollToLatest(proxy) } }
            .onChange(of: showOriginal) { _ in scrollToLatest(proxy) }
            .onChange(of: draft) { _ in scrollToLatest(proxy) }
            .onChange(of: partial) { _ in scrollToLatest(proxy) }
        }
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        guard followLatest else { return }
        DispatchQueue.main.async {
            guard followLatest else { return }
            withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
}

private struct TranscriptScrollTracking: ViewModifier {
    @Binding var followLatest: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollPhaseChange { previous, phase, context in
                // Suspend auto-scroll while reading history, including trackpad gestures. / 触控板等手动滚动查看历史时暂停自动跟随。
                if phase == .interacting {
                    followLatest = false
                } else if phase == .idle, previous == .interacting || previous == .decelerating {
                    followLatest = context.geometry.contentSize.height - context.geometry.visibleRect.maxY < 8
                }
            }
        } else {
            content.simultaneousGesture(DragGesture().onChanged { _ in followLatest = false })
        }
    }
}

struct CaptionEntryView: View {
    let entry: CaptionEntry
    let compact: Bool
    var highlighted = false
    @AppStorage("captionShowOriginal") private var showOriginal = true
    @AppStorage("floatingCaptionFontSize") private var fontSize = 21.0

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 6) {
            if !compact {
                HStack(spacing: 8) {
                    Text(entry.direction.sourceLanguage.shortName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(entry.direction.sourceLanguage == CaptionWindowController.shared.session.activeLanguages.target ? Color.ftBlue : .captionAccent)
                        .frame(width: 26, height: 20)
                        .background((entry.direction.sourceLanguage == CaptionWindowController.shared.session.activeLanguages.target ? Color.ftBlue : .captionAccent).opacity(0.11),
                                    in: RoundedRectangle(cornerRadius: 6))
                    Text(entry.languageLabel)
                    Spacer()
                    Text(entry.createdAt.formatted(date: .omitted, time: .standard)).monospacedDigit()
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if showOriginal || entry.translationFailed || entry.unconfirmed == true { original }
            translation
            if entry.translationFailed {
                Button("翻译失败，点击重试") { CaptionWindowController.shared.session.retryTranslation(entry.id) }
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, compact ? 9 : 20)
        .padding(.vertical, compact ? 4 : 13)
        .background(highlighted ? Color.ftSurface : .clear)
        .overlay(alignment: .leading) {
            if highlighted { Color.ftBlue.frame(width: 4) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .shadow(color: highlighted ? .black.opacity(0.035) : .clear, radius: 6, y: 2)
    }

    @ViewBuilder private var original: some View {
        if entry.rawRecognition != nil {
            Text("已折叠连续重复内容").font(.caption).foregroundStyle(.secondary)
        }
        Text(entry.original)
            .font(.system(size: compact ? fontSize * 0.78 : 16))
            .foregroundColor(compact ? .primary.opacity(0.8) : .secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var translation: some View {
        Group {
            if entry.unconfirmed == true {
                Label("识别中断 · 未定稿", systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundColor(.orange)
            } else if entry.translation.isEmpty && !entry.translationFailed {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在翻译").font(.caption)
                }
                .foregroundColor(.secondary)
            } else {
                Text(entry.translation)
                    .font(.system(size: compact ? fontSize : 20, weight: .semibold))
                    .foregroundColor(highlighted ? Color.ftBlue : .primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
