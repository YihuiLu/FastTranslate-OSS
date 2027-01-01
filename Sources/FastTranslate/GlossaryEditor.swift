import SwiftUI
import UniformTypeIdentifiers

struct GlossaryTools: View {
    @ObservedObject var profiles: TranslationProfiles
    @State private var preview: Import?
    @State private var issue: String?
    @State private var sample = ""

    private struct Import: Identifiable {
        let id = UUID()
        let file: Glossary.File
        let profile: TranslationProfile
    }

    var body: some View {
        let glossary = Glossary(profiles.current)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("导入…") { load() }
                Button("导出…") { export(glossary) }
                Button("撤销导入") { profiles.undoImport() }.disabled(!profiles.canUndoImport)
                Spacer()
                Text("\(glossary.file.terms.count) 组术语 · \(glossary.file.preserved.count) 个保留词")
                    .foregroundStyle(.secondary).font(.callout)
            }
            if let problem = glossary.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            TextField("本机试匹配", text: $sample, prompt: Text("输入例句，检查双向术语")).textFieldStyle(.roundedBorder)
            if !sample.isEmpty {
                let matches = glossary.matches(in: sample, target: .en) + glossary.matches(in: sample, target: .zh)
                Text(matches.isEmpty ? "未匹配到术语" : matches.prefix(12).map { "\($0.source) → \($0.target)" }.joined(separator: "   ·   "))
                    .font(.callout).foregroundStyle(Color.ftBlue).textSelection(.enabled)
            }
            Text("导出仅包含术语与保留词，分享前请检查人名和内部型号。").font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: profiles.activeID) { _ in sample = "" }
        .sheet(item: $preview) { item in
            GlossaryPreview(profiles: profiles, original: item.profile, imported: item.file)
        }
        .alert("无法处理词表", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button("好") { issue = nil }
        } message: { Text(issue ?? "") }
    }

    private func load() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json, .plainText, .tabSeparatedText]
        picker.message = "选择 FastTranslate JSON 词表、UTF-8 文本或制表符分隔的词对。"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: 1_048_577) ?? Data()
            let file = try Glossary.File.decode(data, json: url.pathExtension.lowercased() == "json")
            preview = Import(file: file, profile: profiles.current)
        } catch { issue = error.localizedDescription }
    }

    private func export(_ glossary: Glossary) {
        do {
            guard glossary.problem == nil else { throw Glossary.Failure.conflict }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(glossary.file.checked())
            guard data.count <= 1_048_576 else { throw Glossary.Failure.tooLarge }
            let picker = NSSavePanel()
            picker.allowedContentTypes = [.json]
            picker.nameFieldStringValue = "FastTranslate-术语.json"
            guard picker.runModal() == .OK, let url = picker.url else { return }
            try data.write(to: url, options: .atomic)
        } catch { issue = error.localizedDescription }
    }
}

private struct GlossaryPreview: View {
    @ObservedObject var profiles: TranslationProfiles
    let original: TranslationProfile
    let imported: Glossary.File
    @State private var replace = false
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = Glossary(original)
        let result = current.applying(imported, replace: replace)
        let problem = !replace && !current.invalidLines.isEmpty ? current.problem : result.problem
        VStack(alignment: .leading, spacing: 14) {
            Text("导入到「\(original.displayName)」").font(.title2.bold())
            Picker("导入方式", selection: $replace) {
                Text("合并并去重").tag(false)
                Text("替换原词表").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            Text("导入后 · \(result.file.terms.count) 组术语，\(result.file.preserved.count) 个保留词")
                .font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !result.file.terms.isEmpty { Text(result.file.terms.map(\.line).joined(separator: "\n")) }
                    if !result.file.preserved.isEmpty {
                        Text("保留原文").fontWeight(.semibold)
                        Text(result.file.preserved.joined(separator: "\n"))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).textSelection(.enabled)
            }.background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 10))
            if let message = problem ?? failure {
                Text(message).foregroundStyle(.orange)
            } else if replace {
                Text("原术语和保留词会被替换，其他配置保持不变。").foregroundStyle(.orange)
            } else {
                Text("确认后生效，修改本配置前可以撤销这次导入。").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(replace ? "确认替换" : "确认合并") {
                    do { try profiles.applyGlossary(result, to: original); dismiss() }
                    catch { failure = error.localizedDescription }
                }.buttonStyle(.borderedProminent).disabled(problem != nil || result.file == current.file)
            }
        }.onChange(of: replace) { _ in failure = nil }
        .padding(22).frame(width: 480, height: 430).background(Color.ftCanvas)
    }
}
