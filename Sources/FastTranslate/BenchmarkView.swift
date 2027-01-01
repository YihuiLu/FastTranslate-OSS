import SwiftUI

struct BenchmarkView: View {
    @ObservedObject var benchmark: BenchmarkSession
    @State private var pending: TranslationDestination?

    var body: some View {
        Section("用同一组例句比较模型") {
            Picker("本次测试", selection: $benchmark.service) {
                ForEach(TranslationService.allCases) { Text($0.title).tag($0) }
            }.disabled(benchmark.running)
            Text("使用 \(benchmark.samples.count) 条固定的中英例句和样例词表，覆盖混排、数字、术语、否定句和表情。不会读取聊天、会议或个人词表，也不会改变日常使用的模型。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                if benchmark.running {
                    ProgressView(value: Double(benchmark.rows.count), total: Double(benchmark.samples.count))
                    Text("\(benchmark.rows.count) / \(benchmark.samples.count)").monospacedDigit()
                    Button("停止") { benchmark.stop() }
                } else {
                    Button("开始测试…") { pending = benchmark.route }.buttonStyle(.borderedProminent).disabled(benchmark.samples.isEmpty)
                    Button("导出本轮结果…", action: export).disabled(benchmark.rows.isEmpty)
                }
            }
            if benchmark.samples.isEmpty { Text("未找到内置测试例句，请检查安装包。").foregroundStyle(.orange) }
            if let note = benchmark.note { Text(note).foregroundStyle(.orange) }
        }
        .alert("运行在线翻译测试？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { route in
            Button("运行测试") { benchmark.start(route) }
            Button("取消", role: .cancel) {}
        } message: { route in
            let host = route.service == .compatible ? URL(string: route.baseURL)?.host : try? QwenTranslation.host(workspace: route.workspace)
            let model = route.service == .compatible ? route.model : route.service.rawValue
            Text("将 \(benchmark.samples.count) 条合成例句发送至 \(host ?? "所选接口")（\(model)）。表情保护可能额外请求。按服务用量计费，可随时停止。")
        }
        if !benchmark.completed.isEmpty {
            Section("最近三轮 · 本次应用运行期间") {
                ForEach(benchmark.completed.indices, id: \.self) { i in
                    let items = benchmark.completed[i]
                    HStack {
                        Text(items.first?.model ?? "").fontWeight(.medium)
                        Spacer()
                        Text("成功 \(items.filter(\.successful).count)/\(items.count)")
                        Text("待核对 \(items.filter { !$0.review.isEmpty }.count)").foregroundStyle(.secondary)
                        Text(BenchmarkResult.median(items).map { "中位 \($0) ms" } ?? "无耗时").monospacedDigit()
                    }
                }
                Text("自动核对语种、术语、保留词、表情和数字。耗时按成功返回完整译文计算。措辞、否定和语义仍需对照参考译文人工判断。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section(benchmark.rows.isEmpty ? "例句预览" : "逐句对照") {
            ForEach(benchmark.samples) { example in
                VStack(alignment: .leading, spacing: 6) {
                    Text(example.source).fontWeight(.medium)
                    if let row = benchmark.rows.first(where: { $0.id == example.id }) {
                        Text(row.successful ? row.output : "未获得完整译文").foregroundStyle(row.successful ? Color.ftBlue : .orange)
                        HStack {
                            if !row.review.isEmpty { Text("请核对 " + row.review.joined(separator: "、")).foregroundStyle(.orange) }
                            Text("\(row.latency_ms) ms").foregroundStyle(.secondary)
                        }.font(.caption)
                    }
                    Text("参考 · " + example.reference).font(.callout).foregroundStyle(.secondary)
                }.textSelection(.enabled).padding(.vertical, 3)
            }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "FastTranslate-results.jsonl"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try benchmark.export(to: url) } catch { benchmark.note = error.localizedDescription }
    }
}
