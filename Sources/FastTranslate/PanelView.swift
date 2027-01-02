import SwiftUI

var translationPanelWidth: CGFloat { 420 * Config.uiScale.factor }

extension PanelState {
    var windowWidth: CGFloat {
        if case .toolbar = self { return ceil(SelectionTool.width(of: SelectionTool.visible()) * Config.uiScale.factor) }
        return translationPanelWidth
    }

    var windowHeight: CGFloat {
        let s = Config.uiScale.factor
        let width = translationPanelWidth - 40 * s
        func height(_ text: String, _ size: CGFloat) -> CGFloat {
            let rect = (text as NSString).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: size * s)]
            )
            return ceil(rect.height)
        }
        func sourceHeight(_ source: String) -> CGFloat { min(54 * s, height(source, 13)) }

        switch self {
        case .hidden, .toolbar:
            return max(36, ceil(42 * s))
        case .loading(_, let source):
            return ceil(113 * s + sourceHeight(source))
        case .error(_, let source, let message):
            return ceil(125 * s + sourceHeight(source) + min(160 * s, height(message, 13)))
        case .result(_, let source, let output, let followups):
            var contentHeight = height(output, 16)
            for followup in followups {
                contentHeight += 34 * s + height(followup.question, 13) + max(20 * s, height(followup.answer, 15))
            }
            let total = 170 * s + sourceHeight(source) + contentHeight
            return min(610, max(213 * s, ceil(total / 12) * 12))
        }
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @State private var followUpInput = ""
    private var controller: FloatingPanelController { .shared }
    private var s: CGFloat { Config.uiScale.factor }

    var body: some View {
        Group {
            switch model.state {
            case .hidden:
                EmptyView()
            case .toolbar:
                toolbar
            case .loading(let action, let source):
                card(action, source) {
                    HStack(spacing: 9 * s) {
                        ProgressView().controlSize(.small)
                        Text("正在\(action.title)…").foregroundStyle(.secondary)
                    }.frame(maxHeight: .infinity)
                }
            case .result(let action, let source, let output, let followups):
                card(action, source) {
                    transcript(output, followups)
                    actions(action, source, output)
                    notice
                    followUpField(busy: model.isStreaming || followups.last?.answer == "")
                }
            case .error(let action, let source, let message):
                card(action, source) {
                    ScrollView {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button("重试", action: controller.retry).buttonStyle(.bordered)
                }
            }
        }
        .tint(Color.ftBlue)
        .onChange(of: model.state == .hidden) { hidden in
            if hidden { followUpInput = "" }
        }
    }

    private var toolbar: some View {
        let tools = SelectionTool.visible()
        let firstLocal = tools.first(where: \.local)
        return VStack(spacing: 0) {
            if model.copied {
                Label("已复制", systemImage: "checkmark").foregroundStyle(Color.ftBlue)
                    .font(.system(size: 12 * s, weight: .medium))
            } else {
                HStack(spacing: 2 * s) {
                    ForEach(tools, id: \.rawValue) { tool in
                        if tool == firstLocal {
                            Capsule().fill(.primary.opacity(0.14))
                                .frame(width: s, height: 16 * s)
                                .padding(.horizontal, 3 * s)
                                .accessibilityHidden(true)
                        }
                        SelectionToolButton(tool: tool, scale: s)
                    }
                }
                .disabled(model.isStreaming)
                .frame(maxHeight: .infinity)
            }
            notice
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 14 * s, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14 * s, style: .continuous)
                .strokeBorder(.primary.opacity(0.1), lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func card<Content: View>(_ action: PanelAction, _ source: String,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9 * s) {
            header(action)
            Text(source)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .help(String(source.prefix(500)))
            Divider()
            content()
        }
        .font(.system(size: 13 * s))
        .padding(.horizontal, 16 * s)
        .padding(.vertical, 13 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.ftSurface.opacity(0.94))
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 17 * s, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17 * s, style: .continuous)
                .strokeBorder(.primary.opacity(0.11), lineWidth: 1).allowsHitTesting(false)
        }
    }

    private func languageMenu(_ options: SelectionTranslation, source: Bool) -> some View {
        let value = source ? options.source : options.target
        return Menu {
            if source {
                Button("自动检测") { controller.changeLanguage(.auto, source: true) }
                Divider()
            }
            ForEach(LanguageTier.allCases, id: \.self) { tier in
                Menu(tier.title) {
                    ForEach(TargetLanguage.textLanguages.filter { $0.tier == tier }) { language in
                        Button(language.displayName) {
                            controller.changeLanguage(language, source: source)
                        }.disabled(language == options.target || language == options.source)
                    }
                }
            }
        } label: {
            Text(value.selectionTitle).lineLimit(1).fontWeight(source ? .regular : .semibold)
        }
        .menuStyle(.borderlessButton)
        .frame(maxWidth: 95 * s)
        .help((source ? "本次原文语言 · " : "本次目标语言 · ") + value.selectionTitle)
    }

    private func header(_ action: PanelAction) -> some View {
        HStack(spacing: 8 * s) {
            TranslationMark().fill(Color.ftBlue).frame(width: 17 * s, height: 17 * s)
            if action == .translate, let options = model.translation {
                languageMenu(options, source: true)
                Button(action: controller.reverseTranslation) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 12 * s, weight: .semibold))
                        .foregroundStyle(Color.ftBlue)
                        .frame(width: 27 * s, height: 23 * s)
                        .background(Color.ftBlue.opacity(0.09), in: RoundedRectangle(cornerRadius: 7 * s))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("反向翻译")
                .help("仅本次改译为\(options.opposite.selectionTitle)")
                languageMenu(options, source: false)
                Spacer(minLength: 0)
                Menu {
                    ForEach(TranslationTone.allCases) { tone in
                        Button { controller.applyTone(tone) } label: {
                            if options.profile.tone == tone { Label(tone.rawValue, systemImage: "checkmark") }
                            else { Text(tone.rawValue) }
                        }
                    }
                } label: {
                    Text(options.profile.tone.rawValue).font(.system(size: 12 * s))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("仅本次切换翻译语气")
            } else {
                Text(action.title).fontWeight(.semibold)
                Spacer()
            }
            Button { controller.hide() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11 * s, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24 * s, height: 24 * s).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .help("关闭")
        }
        .lineLimit(1)
        .frame(height: 26 * s)
        .background(WindowDragView())
    }

    private func transcript(_ output: String, _ followups: [FollowUp]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10 * s) {
                    if model.isStreaming {
                        Text(output).font(.system(size: 16 * s))
                    } else {
                        Text(output).font(.system(size: 16 * s)).textSelection(.enabled)
                    }
                    ForEach(Array(followups.enumerated()), id: \.offset) { _, follow in
                        Divider()
                        Text(follow.question).foregroundStyle(Color.ftBlue).fontWeight(.medium)
                        if follow.answer.isEmpty {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("正在回答…").foregroundStyle(.secondary)
                            }
                        } else {
                            Text(follow.answer).font(.system(size: 15 * s)).textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .onChange(of: followups.last) { _ in
                if !followups.isEmpty { proxy.scrollTo(followups.count - 1, anchor: .top) }
            }
        }
    }

    private func actions(_ action: PanelAction, _ source: String, _ output: String) -> some View {
        HStack(spacing: 8 * s) {
            if model.isStreaming {
                HStack(spacing: 6 * s) {
                    ProgressView().controlSize(.small)
                    Text("正在\(action.title)…").foregroundStyle(.secondary)
                }
            } else {
                Button(action: controller.copyOutput) {
                    Label(model.copied ? "已复制" : action == .translate ? "复制译文" : "复制结果",
                          systemImage: model.copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12 * s, weight: .semibold))
                        .frame(width: 94 * s, height: 29 * s)
                        .foregroundStyle(Color.white)
                        .background(Color(red: 0.20, green: 0.36, blue: 0.86),
                                    in: RoundedRectangle(cornerRadius: 8 * s, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.completedOutput == nil)
                if model.canReplace {
                    Button("替换原文") { controller.replaceSelection(source: source, output: output) }
                        .buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
            FTIconButton("朗读", "speaker.wave.2", action: controller.readOutput)
                .disabled(model.completedOutput == nil)
            FTIconButton("重试", "arrow.clockwise", action: controller.retry)
                .disabled(model.isStreaming)
            Menu {
                ForEach([PanelAction.translate, .summarize, .explain].filter { $0 != action }, id: \.rawValue) { option in
                    Button(option.title) { controller.run(option, text: source, near: nil) }
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 24 * s, height: 25 * s)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("更多操作")
            .help("更多操作")
        }
        .lineLimit(1)
        .frame(height: 30 * s)
    }

    @ViewBuilder private var notice: some View {
        if let text = model.notice {
            Text(text).font(.system(size: 11 * s)).foregroundColor(.orange)
                .lineLimit(1).help(text)
                .padding(.bottom, 4 * s)
        }
    }

    private func followUpField(busy: Bool) -> some View {
        HStack(spacing: 6 * s) {
            TextField("继续提问…", text: $followUpInput)
                .textFieldStyle(.plain)
                .onSubmit(sendFollowUp)
                .disabled(busy)
            Button(action: sendFollowUp) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 18 * s))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("发送追问")
            .disabled(busy || followUpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 10 * s)
        .frame(height: 32 * s)
        .background(Color.ftCanvas, in: RoundedRectangle(cornerRadius: 9 * s, style: .continuous))
    }

    private func sendFollowUp() {
        let question = followUpInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        followUpInput = ""
        controller.askFollowUp(question)
    }
}

private struct SelectionToolButton: View {
    let tool: SelectionTool
    let scale: CGFloat
    @State private var hovered = false

    var body: some View {
        let primary = tool == .translate
        let accent = Color(red: 0.20, green: 0.36, blue: 0.86)
        Button { FloatingPanelController.shared.performToolbarAction(tool.action) } label: {
            HStack(spacing: 5 * scale) {
                Image(systemName: tool.symbol)
                Text(tool.title).lineLimit(1)
            }
            .font(.system(size: 13 * scale, weight: primary ? .semibold : .medium))
            .foregroundStyle(primary ? Color.white : hovered ? Color.ftBlue : Color.primary.opacity(0.8))
            .frame(width: tool.width * scale, height: 32 * scale)
            .background(primary ? accent.opacity(hovered ? 0.84 : 1) : Color.ftBlue.opacity(hovered ? 0.1 : 0),
                        in: RoundedRectangle(cornerRadius: 10 * scale, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(tool.title)
        .help(tool.title)
    }
}
