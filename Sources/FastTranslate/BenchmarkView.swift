import SwiftUI

struct BenchmarkView: View {
    @ObservedObject var benchmark: BenchmarkSession
    @State private var pending: TranslationDestination?

    @State private var sample = 0

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("比较翻译速度和结果", systemImage: "chart.bar.xaxis").font(.title3.bold())
                    Spacer()
                    Button("管理服务") { SettingsNavigation.shared.open(benchmark.service == .compatible ? .text : .bailian) }
                        .buttonStyle(.link).disabled(benchmark.running)
                }
                Text("每轮使用相同的 \(benchmark.samples.count) 条中英例句，检查语种、数字、术语和表情。换一个模型再跑一轮，就能逐句核对译文。")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Picker("本轮模型", selection: $benchmark.service) {
                        ForEach(TranslationService.allCases) { service in
                            Text(service == .compatible ? "通用 API · \(Config.compatibleRoute.model)" : service.title).tag(service)
                        }
                    }.disabled(benchmark.running)
                    if benchmark.running {
                        Button("停止") { benchmark.stop() }
                    } else {
                        Button("开始测试…") { pending = benchmark.route }
                            .buttonStyle(.borderedProminent).disabled(benchmark.samples.isEmpty)
                        Button("导出本轮…", action: export).disabled(benchmark.rows.isEmpty)
                    }
                }
                if benchmark.running {
                    HStack {
                        ProgressView(value: Double(benchmark.rows.count), total: Double(benchmark.samples.count))
                        Text("\(benchmark.rows.count) / \(benchmark.samples.count)").monospacedDigit()
                    }
                }
                Text("只发送内置例句和样例词表，不读取个人内容或改变日常配置。接口按量计费。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if benchmark.samples.isEmpty { Text("未找到内置测试例句，请检查安装包。").foregroundStyle(.orange) }
                if let note = benchmark.note { Text(note).foregroundStyle(.orange) }
            }.modelCard()
            if !benchmark.completed.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("最近三轮 · 仅保留到退出").font(.headline)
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
                    Text("耗时统计成功返回完整译文的请求。含义和措辞需要人工核对。")
                        .font(.callout).foregroundStyle(.secondary)
                }.modelCard()
            }
            if benchmark.samples.indices.contains(sample) {
                let example = benchmark.samples[sample]
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(benchmark.rows.isEmpty ? "例句预览" : "逐句对照").font(.headline)
                        Spacer()
                        Button("上一条") { sample -= 1 }.disabled(sample == 0)
                        Text("\(sample + 1) / \(benchmark.samples.count)").monospacedDigit()
                        Button("下一条") { sample += 1 }.disabled(sample + 1 == benchmark.samples.count)
                    }
                    Text(example.source).font(.title3.weight(.medium)).textSelection(.enabled)
                    Text("参考译文 · " + example.reference).foregroundStyle(.secondary).textSelection(.enabled)
                    if let row = benchmark.rows.first(where: { $0.id == example.id }) {
                        Divider()
                        result(row)
                    }
                    ForEach(benchmark.completed.indices, id: \.self) { i in
                        if (i != 0 || benchmark.rows.count < benchmark.samples.count),
                           let previous = benchmark.completed[i].first(where: { $0.id == example.id }) {
                            Divider()
                            result(previous)
                        }
                    }
                }.modelCard()
            }
        }
        .alert("运行在线翻译测试？", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { route in
            Button("运行测试") { benchmark.start(route) }
            Button("取消", role: .cancel) {}
        } message: { route in
            let host = route.service == .compatible ? URL(string: route.baseURL)?.host : try? QwenTranslation.host(workspace: route.workspace)
            let model = route.service == .compatible ? route.model : route.service.rawValue
            Text("将 \(benchmark.samples.count) 条合成例句发送至 \(host ?? "所选接口")（\(model)）。表情保护可能额外请求。按服务用量计费，可随时停止。")
        }
    }

    private func result(_ row: BenchmarkResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(row.model).fontWeight(.medium)
                Spacer()
                if !row.review.isEmpty { Text("请核对 " + row.review.joined(separator: "、")).foregroundStyle(.orange) }
                Text("\(row.latency_ms) ms").foregroundStyle(.secondary)
            }.font(.callout)
            Text(row.successful ? row.output : "未获得完整译文")
                .foregroundStyle(row.successful ? Color.ftBlue : .orange).textSelection(.enabled)
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "FastTranslate-results.jsonl"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try benchmark.export(to: url) } catch { benchmark.note = error.localizedDescription }
    }
}
