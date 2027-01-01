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

struct CostEstimateView: View {
    @State private var bill = CostEstimate()
    @State private var rawInput = "12000"
    @State private var rawOutput = "12000"
    @AppStorage("translationService") private var translationService = TranslationService.compatible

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
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("百炼北京区 · 参考单价", systemImage: "chart.bar")
                    Spacer()
                    Button("恢复一小时示例") { bill = CostEstimate(); duration(60) }
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("收音时长").font(.headline)
                        Spacer()
                        Text("\(bill.minutes) 分钟").font(.title3.bold()).foregroundStyle(Color.ftBlue)
                    }
                    Slider(value: Binding(get: { Double(bill.minutes) }, set: { duration(Int($0.rounded())) }), in: 1...240, step: 1)
                        .accessibilityLabel("收音时长")
                    HStack {
                        ForEach([10, 30, 60, 120, 240], id: \.self) { minute in
                            Button("\(minute) 分钟") { duration(minute) }
                        }
                        Spacer()
                        Toggle("本地识别", isOn: $bill.localRecognition)
                    }
                    Divider()
                    HStack {
                        Picker("翻译模型", selection: $bill.model) {
                            ForEach(CostEstimate.Model.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        tokens("输入 Token", value: $rawInput, amount: $bill.input)
                        tokens("输出 Token", value: $rawOutput, amount: $bill.output)
                    }
                    Text("时长变化后，输入和输出会重置为每分钟各 200 Token。可分别修改，不会更改实际同传配置。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(20).background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("约 ¥" + bill.displayTotal).font(.system(size: 32, weight: .bold))
                            .accessibilityLabel("预计 " + bill.displayTotal + " 元")
                        Text("/ \(bill.minutes) 分钟")
                        Spacer()
                        Label("FastTranslate 加价 ¥0.00", systemImage: "checkmark.shield").foregroundStyle(.mint)
                    }
                    Divider().overlay(.white.opacity(0.2))
                    LabeledContent(bill.localRecognition ? "本地识别 · 不含设备开销" : "Qwen3-ASR · \(bill.seconds) 秒 × ¥0.00033",
                                   value: String(format: "¥%.4f", bill.recognition))
                    LabeledContent(String(format: "%@ · 每百万 Token 输入 ¥%.2f，输出 ¥%.2f", bill.model.rawValue, bill.model.rate.input, bill.model.rate.output),
                                   value: String(format: "¥%.4f", bill.translation))
                }.monospacedDigit().padding(22).foregroundStyle(.white).environment(\.colorScheme, .dark)
                    .background(Color(red: 0.065, green: 0.13, blue: 0.25), in: RoundedRectangle(cornerRadius: 16))
                if translationService == .compatible {
                    Label("当前使用通用 API，此处仅供比较百炼价格。", systemImage: "info.circle")
                }
                Text("费用按 2027-01-02 的公开单价估算，不含免费额度、会议总结等。预译、上下文和重试会增加用量。实际以服务商账单为准。")
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Text("核对单价")
                    Link("实时识别 ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen3-asr-flash-realtime")!)
                    Link("MT Flash ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen-mt-flash")!)
                    Link("MT Plus ↗", destination: URL(string: "https://help.aliyun.com/zh/model-studio/qwen-mt-plus")!)
                }
            }.padding(24).frame(maxWidth: 840, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
}
