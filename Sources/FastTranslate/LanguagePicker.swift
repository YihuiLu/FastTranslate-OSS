import SwiftUI

struct LanguagePicker: View {
    let title: String
    let value: TargetLanguage
    var languages = TargetLanguage.textLanguages
    var automatic: String?
    var excluding: TargetLanguage?
    let select: (TargetLanguage) -> Void
    @State private var shown = false
    @State private var query = ""
    @FocusState private var focused: Bool

    private var label: String { value == .auto ? automatic ?? value.selectionTitle : value.displayName }

    private var results: [TargetLanguage] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return languages.filter {
            $0 != excluding && (term.isEmpty || $0.zhAndEnglish.localizedCaseInsensitiveContains(term)
                || $0.code.localizedCaseInsensitiveContains(term) || $0.asr?.localizedCaseInsensitiveContains(term) == true)
        }
    }

    var body: some View {
        Button {
            query = ""
            shown = true
        } label: {
            HStack(spacing: 6) {
                Text(label).fontWeight(.semibold).lineLimit(1)
                if value != .auto {
                    Text(value.tier.title).font(.caption2).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(label)
        .help(title + " · " + label)
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                TextField("搜索语言或代码", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { if let first = results.first { choose(first) } }
                if let automatic, query.isEmpty {
                    row(.auto, label: automatic)
                    Divider()
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { language in
                            row(language, label: language.displayName)
                        }
                        if results.isEmpty { Text("没有匹配的语种").foregroundStyle(.secondary) }
                    }
                }
                Divider()
                Text("核心为重点验证语种，扩展和实验语种请先试译。不同服务和语言组合的效果会有差异。")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 314, height: 362)
            .onAppear { focused = true }
            .onExitCommand { shown = false }
        }
    }

    private func row(_ language: TargetLanguage, label: String) -> some View {
        Button { choose(language) } label: {
            HStack(spacing: 7) {
                Image(systemName: "checkmark").foregroundStyle(Color.ftBlue).opacity(value == language ? 1 : 0)
                Text(label)
                if language != .auto {
                    Text(language.code.uppercased()).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if language != .auto { Text(language.tier.title).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(language.qwenName)
    }

    private func choose(_ language: TargetLanguage) {
        shown = false
        select(language)
    }
}

private extension TargetLanguage {
    var zhAndEnglish: String { displayName + " " + qwenName }
}

struct TextLanguageControls<Middle: View>: View {
    @Binding var source: TargetLanguage
    @Binding var target: TargetLanguage
    @ViewBuilder var middle: () -> Middle

    var body: some View {
        HStack(spacing: 10) {
            LanguagePicker(title: "原文语言", value: source, automatic: "自动检测", excluding: target == .auto ? nil : target) { next in
                source = next
                if target == .auto && next != .auto {
                    target = next == .zh || next == .zhTW ? .en : .zh
                }
            }.frame(maxWidth: .infinity)
            middle()
            LanguagePicker(title: "目标语言", value: target, automatic: "自动（中⇄英）", excluding: source) { next in
                if next == .auto { source = .auto }
                target = next
            }.frame(maxWidth: .infinity)
        }
    }
}

struct CaptionLanguageControls: View {
    @Binding var plan: CaptionLanguages

    var body: some View {
        VStack(spacing: 10) {
            Picker("翻译方式", selection: Binding(get: { plan.mode }, set: { plan.chooseMode($0) })) {
                ForEach(CaptionLanguages.Mode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 350)
            HStack(spacing: 12) {
                Group {
                    if plan.mode == .meeting {
                        Text("自动识别发言语言").foregroundStyle(.secondary)
                    } else {
                        LanguagePicker(title: "发言语言", value: plan.source, languages: TargetLanguage.spoken, excluding: plan.target) {
                            plan.source = $0
                        }
                    }
                }.frame(maxWidth: .infinity)
                if plan.mode == .meeting {
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                } else {
                    FTIconButton("交换语言", plan.mode == .twoWay ? "arrow.left.arrow.right" : "arrow.right") {
                        plan = CaptionLanguages(mode: plan.mode, source: plan.target, target: plan.source)
                    }.disabled(plan.target.asr == nil)
                }
                LanguagePicker(title: "译文语言", value: plan.target, languages: plan.targets,
                               excluding: plan.mode == .meeting ? nil : plan.source) { plan.target = $0 }
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.ftCanvas, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
