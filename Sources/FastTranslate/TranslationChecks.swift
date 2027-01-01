import Foundation

enum TranslationChecks {
    static func numbers(_ text: String) -> [String] {
        let value = text.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: "−", with: "-")
        return value.matches(of: #/[±+\-]?[0-9]+(?:\.[0-9]+)?/#).map { String($0.output) }.sorted()
    }

    static func changedNumbers(_ source: String, _ output: String) -> Bool {
        numbers(source) != numbers(output)
    }
}

struct BenchmarkCorpus: Decodable {
    let version: Int
    let text: [Example]

    struct Example: Decodable, Identifiable {
        struct Pair: Decodable { let en, zh: String }
        let id, source, reference, target: String
        let smoke: Bool
        let glossary: [Pair]
        let protected: [String]
        let emoji: [String]

        var profile: TranslationProfile {
            TranslationProfile(id: "benchmark", name: "标准测试", tone: .natural,
                               glossary: glossary.map { "\($0.en) → \($0.zh)" }.joined(separator: "\n"),
                               preservedTerms: protected.joined(separator: "\n"))
        }

        func review(_ result: String) -> [String] {
            var issues = [String]()
            if TranslationChecks.changedNumbers(source, result) { issues.append("数字") }
            if protected.contains(where: { result.components(separatedBy: $0).count != source.components(separatedBy: $0).count }) {
                issues.append("保留词")
            }
            if glossary.contains(where: { pair in
                let expected = target == "zh" ? pair.zh : pair.en
                return Glossary.matcher([expected])?.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)) == nil
            }) { issues.append("术语") }
            let returned = TranslationEmoji.ranges(in: result).map { String(result[$0]) }
            if emoji != returned { issues.append("表情") }
            let body = protected.reduce(EmojiProtection(result)?.languageText ?? result) { $0.replacingOccurrences(of: $1, with: "") }
            let han = body.matches(of: #/\p{Han}/#).count
            let latin = body.matches(of: #/[a-zA-Z]+/#).count
            if target == "zh" ? han == 0 || han < latin : latin == 0 || latin <= han { issues.append("语种") }
            return issues
        }
    }

    static func load(_ url: URL?) throws -> [Example] {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let corpus = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard corpus.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return corpus.text.filter(\.smoke)
    }
}

struct BenchmarkResult: Encodable, Identifiable {
    let id, model, output: String
    let latency_ms: Int
    let error: String?
    let review: [String]

    var successful: Bool { error == nil && !output.isEmpty }

    static func median(_ rows: [Self]) -> Int? {
        let times = rows.filter(\.successful).map(\.latency_ms).sorted()
        guard !times.isEmpty else { return nil }
        return (times[(times.count - 1) / 2] + times[times.count / 2]) / 2
    }
}

@MainActor
final class BenchmarkSession: ObservableObject {
    @Published var service = Config.translationService
    @Published private(set) var rows = [BenchmarkResult]()
    @Published private(set) var completed = [[BenchmarkResult]]()
    @Published private(set) var running = false
    @Published var note: String?
    private var job: Task<Void, Never>?

    let samples: [BenchmarkCorpus.Example]
    init(samples: [BenchmarkCorpus.Example]? = nil) {
        self.samples = samples ?? (try? BenchmarkCorpus.load(Bundle.main.url(forResource: "TranslationCases", withExtension: "json"))) ?? []
    }

    var route: TranslationDestination {
        let current = TranslationDestination.current
        return TranslationDestination(service: service, workspace: current.workspace, baseURL: current.baseURL, model: current.model)
    }

    func stop() {
        guard let current = job else { return }
        job = nil
        running = false
        note = rows.isEmpty ? "测试已取消。" : "测试已取消，已返回的结果仍可查看。"
        current.cancel()
    }

    @discardableResult
    func start(_ destination: TranslationDestination,
               readKey: @escaping () async throws -> String = BailianCredential.readForBenchmark,
               translate: @escaping (BenchmarkCorpus.Example, TranslationDestination, String?) async throws -> String = { sample, route, key in
                   try await TranslatorService.run(action: .translate, text: sample.source, targetLanguage: .auto,
                                                   profile: sample.profile, route: route, benchmarkKey: key)
               }) -> Task<Void, Never>? {
        guard !running, !samples.isEmpty else { return nil }
        note = nil
        rows = []
        running = true
        job = Task {
            // A cancelled task can finish after its replacement. / 取消的任务可能晚于新一轮测试结束。
            defer { if !Task.isCancelled { running = false; job = nil } }
            guard !Task.isCancelled else { return }
            let key: String?
            if destination.service != .compatible {
                note = "正在读取百炼密钥，如系统提示，请确认钥匙串访问。"
                do {
                    key = try await readKey()
                    guard !Task.isCancelled else { return }
                    note = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    note = "测试未开始。" + error.localizedDescription
                    return
                }
            } else {
                key = nil
            }
            for example in samples {
                if Task.isCancelled { return }
                guard route.id == destination.id else { note = "服务配置已变更，测试已停止。"; return }
                let model = destination.service == .compatible ? destination.model : destination.service.rawValue
                let start = ProcessInfo.processInfo.systemUptime
                func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
                do {
                    let value = try await translate(example, destination, key)
                    try Task.checkCancellation()
                    rows.append(BenchmarkResult(id: example.id, model: model, output: value, latency_ms: elapsed(),
                                                error: nil, review: example.review(value)))
                } catch {
                    if Task.isCancelled { return }
                    rows.append(BenchmarkResult(id: example.id, model: model, output: "", latency_ms: elapsed(),
                                                error: "request_failed", review: []))
                    switch error {
                    case TranslatorError.emojiMismatch, TranslatorError.protectedTermsMissing, TranslatorError.incompleteResponse,
                         TranslatorError.unexpectedLanguage, TranslatorError.emptyResponse:
                        continue
                    default:
                        note = "测试已停止。\(error.localizedDescription)"
                        return
                    }
                }
            }
            completed.insert(rows, at: 0)
            completed = Array(completed.prefix(3))
        }
        return job
    }

    func export(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        for row in rows {
            data.append(try encoder.encode(row))
            data.append(10)
        }
        try data.write(to: url, options: .atomic)
    }
}
