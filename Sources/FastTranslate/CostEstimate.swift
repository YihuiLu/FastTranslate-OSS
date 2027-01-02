import SwiftUI

struct CostEstimate: Equatable {
    enum Model: String, CaseIterable {
        case flash = "MT Flash", plus = "MT Plus"

        var rate: (input: Double, output: Double) {
            self == .flash ? (0.70, 1.95) : (1.80, 5.40)
        }
    }

    static let asrRate = 0.00033
    static let tokensPerMinute = 200
    static let maxTokens = 100_000_000
    var minutes = 60
    var model = Model.flash
    var input = 12_000
    var output = 12_000
    var localRecognition = false

    var seconds: Int { min(240, max(1, minutes)) * 60 }
    var recognition: Double { localRecognition ? 0 : Double(seconds) * Self.asrRate }
    var translation: Double {
        let tokens = (min(max(0, input), Self.maxTokens), min(max(0, output), Self.maxTokens))
        return (Double(tokens.0) * model.rate.input + Double(tokens.1) * model.rate.output) / 1_000_000
    }
    var total: Double { recognition + translation }

    // Sum in 10⁻⁸ yuan before rounding half-up to cents on every platform. / 各端先按亿分之一元求和，再四舍五入到分。
    var displayTotal: String {
        let audio = localRecognition ? 0 : Int64(seconds) * 33_000
        let inputUnits = Int64(min(max(0, input), Self.maxTokens)) * (model == .flash ? 70 : 180)
        let outputUnits = Int64(min(max(0, output), Self.maxTokens)) * (model == .flash ? 195 : 540)
        let cents = (audio + inputUnits + outputUnits + 500_000) / 1_000_000
        return String(format: "%lld.%02lld", cents / 100, cents % 100)
    }

    mutating func setDuration(_ minutes: Int) {
        self.minutes = min(240, max(1, minutes))
        input = self.minutes * Self.tokensPerMinute
        output = input
    }
}

struct EstimateScope: Equatable {
    let local: Bool
    let model: CostEstimate.Model
    let referenceOnly: Bool

    init(source: CaptionRecognitionSource, asr: OnlineRecognitionProvider, text: TranslationService) {
        local = source == .local
        model = text == .qwenPlus ? .plus : .flash
        referenceOnly = !local && asr == .custom || text == .compatible
    }
}

struct CostEstimateView: View {
    @State private var bill = CostEstimate()
    @State private var rawInput = "12000"
    @State private var rawOutput = "12000"
    @AppStorage("translationService") private var translationService = TranslationService.compatible

    @ObservedObject private var session = CaptionWindowController.shared.session
    @ObservedObject private var online = CaptionWindowController.shared.onlinePreferences
    @State private var details = false

    private var scope: EstimateScope {
        EstimateScope(source: session.recognitionSource, asr: online.provider, text: translationService)
    }

    private func followPlan() {
        bill.localRecognition = scope.local
        bill.model = scope.model
        duration(60)
    }

    private func duration(_ value: Int) {
        bill.setDuration(value)
        rawInput = String(bill.input)
        rawOutput = String(bill.output)
    }

    private func tokens(_ title: String, value: Binding<String>, amount: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            TextField("0", text: Binding(
                get: { value.wrappedValue },
                set: { text in
                    guard text.isEmpty || (text.count <= 9 && text.allSatisfy({ $0.isASCII && $0.isNumber })) else { return }
                    let parsed = Int(text) ?? 0
                    amount.wrappedValue = min(CostEstimate.maxTokens, parsed)
                    value.wrappedValue = parsed > CostEstimate.maxTokens ? String(CostEstimate.maxTokens) : text
                }
            )).textFieldStyle(.roundedBorder).accessibilityLabel(title)
        }
    }

    var body: some View {
        SettingsPage {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    let changed = scope.model != bill.model || scope.local != bill.localRecognition
                    Text(scope.referenceOnly || changed ? "百炼北京地域 · 参考方案" : "当前同传方案 · 百炼北京地域")
                        .foregroundStyle(.white.opacity(0.80))
                    Spacer()
                    Label("FastTranslate 加价 ¥0", systemImage: "checkmark.shield").foregroundStyle(.mint)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("约 ¥" + bill.displayTotal).font(.system(size: 32, weight: .bold))
                    Text("/ \(bill.minutes) 分钟")
                    Spacer()
                    Text(bill.localRecognition ? "混合模式" : "云端模式").font(.headline)
                }
                Divider().overlay(.white.opacity(0.2))
                HStack {
                    Label(bill.localRecognition ? "本地识别" : "语音识别", systemImage: "waveform")
                    Text(String(format: "¥%.4f", bill.recognition)).fontWeight(.semibold)
                    Spacer()
                    Label("\(bill.model.rawValue) 翻译", systemImage: "character.book.closed")
                    Text(String(format: "¥%.4f", bill.translation)).fontWeight(.semibold)
                }
            }.monospacedDigit().modelHero()
            if scope.referenceOnly {
                Label("当前有第三方接口，费用请查对应服务商。这里仅比较百炼方案。", systemImage: "info.circle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("模拟使用场景").font(.headline)
                    Spacer()
                    Button("重置为一小时") { followPlan() }.buttonStyle(.link)
                }
                HStack(spacing: 16) {
                    Picker("识别", selection: $bill.localRecognition) {
                        Text("百炼识别").tag(false)
                        Text("本地识别").tag(true)
                    }.pickerStyle(.segmented).labelsHidden()
                    Picker("翻译模型", selection: $bill.model) {
                        ForEach(CostEstimate.Model.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                }
                HStack {
                    ForEach([10, 30, 60, 120, 240], id: \.self) { minute in
                        Button("\(minute) 分钟") { duration(minute) }
                    }
                    Spacer()
                    Text("\(bill.minutes) 分钟").foregroundStyle(Color.ftBlue).fontWeight(.semibold)
                }
                Slider(value: Binding(get: { Double(bill.minutes) }, set: { duration(Int($0.rounded())) }), in: 1...240, step: 1)
                    .accessibilityLabel("收音时长")
                Divider()
                Label(String(format: "相同时长和文字量，混合模式可省约 ¥%.2f 语音识别费。", Double(bill.seconds) * CostEstimate.asrRate),
                      systemImage: "desktopcomputer").foregroundStyle(Color.captionAccent)
                DisclosureGroup("调整文字用量与查看单价", isExpanded: $details) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            tokens("输入 Token", value: $rawInput, amount: $bill.input)
                            tokens("输出 Token", value: $rawOutput, amount: $bill.output)
                        }
                        Text("百炼实时识别每秒 ¥0.00033，本地识别不计设备开销。")
                        Text(String(format: "%@ 每百万 Token 输入 ¥%.2f，输出 ¥%.2f。", bill.model.rawValue, bill.model.rate.input, bill.model.rate.output))
                        HStack(spacing: 18) {
                            Text("核对单价")
                            Link("实时识别 ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime")!)
                            Link("MT Flash ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen-mt-flash")!)
                            Link("MT Plus ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen-mt-plus")!)
                        }
                    }.padding(.top, 8).font(.callout)
                }
            }.modelCard()
            Text("仅供试算，不联网、不改变服务。调整时长会将输入和输出重置为每分钟各 200 Token。按 2027-01-02 单价估算，不含免费额度、会议总结等。预译、上下文和重试会增加用量，实际以服务商账单为准。")
                .font(.callout).lineSpacing(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
        }
        .onAppear { followPlan() }
        .onChange(of: scope) { _ in followPlan() }
    }
}
