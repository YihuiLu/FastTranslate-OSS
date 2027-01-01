import SwiftUI

struct CaptionTranslationOptions: View {
    @AppStorage("captionPreview") private var preview = true
    @AppStorage("captionContext") private var context = true

    var body: some View {
        HStack(spacing: 22) {
            Toggle("长句预译", isOn: $preview)
                .help("说话时先翻译稳定片段，定稿后重新校正。预译会增加翻译请求。")
            Toggle("上下文翻译", isOn: $context)
                .help("同一会话中，最多附带 90 秒内最近 3 条已译句对，供当前翻译服务参考。")
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

struct CaptionQualityDetails: View {
    let quality: CaptionQuality
    let entries: [CaptionEntry]

    var body: some View {
        let metrics = CaptionSummaryMetrics(entries)
        VStack(alignment: .leading, spacing: 12) {
            Label(quality.online ? "线上识别" : "本地识别", systemImage: "waveform")
                .font(.headline)
            HStack(spacing: 8) {
                statistic("定稿", count: metrics.completed, color: .ftBlue)
                statistic("已翻译", count: metrics.translated, color: .captionAccent)
                statistic("未定稿", count: entries.count - metrics.completed, color: .secondary)
            }
            Text("识别异常 \(quality.recognitionFailures) 次 · 短句 \(metrics.short) 条 · 空定稿 \(quality.emptyFinals) 次")
            if quality.online {
                Text("重连尝试 \(quality.reconnects) 次")
            }
            if metrics.compacted > 0 {
                Text("折叠重复内容 \(metrics.compacted) 条，可在记录里查看原文")
            }
            Divider()
            Text("翻译失败 \(metrics.failed) 条 · 预译 \(quality.previews) 次")
            if let ms = metrics.meanMilliseconds {
                Text("定稿到译文平均耗时 \(ms) 毫秒")
            }
            Divider()
            if quality.sampledSeconds > 0 {
                Text("麦克风采样 \(quality.sampledSeconds) 次").fontWeight(.medium)
                Text("偏轻 \(quality.quietSeconds) · 底噪高 \(quality.noisySeconds) · 削波 \(quality.clippingSeconds)")
            }
            Text("麦克风启用时每秒采样一次。短句按 3 个字母、数字或汉字以内统计，包含正常应答。未定稿片段可能包含底噪，不计入翻译失败。以上统计不代表识别准确率。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .monospacedDigit()
    }

    private func statistic(_ title: String, count: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count.formatted())
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
            Text(title).foregroundStyle(.secondary).font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct CaptionQualityBar: View {
    @ObservedObject var session: CaptionSession
    @State private var showDetails = false
    @AppStorage("captionShowUnconfirmed") private var showUnconfirmed = false

    var body: some View {
        let health = session.microphoneHealth
        let unconfirmed = session.entries.lazy.filter { $0.unconfirmed == true }.count
        HStack(spacing: 12) {
            if session.isRunning {
                AudioLevelMeter(level: session.inputLevel)
                    .frame(width: 28, height: 16)
                    .accessibilityLabel("音频电平")
                if session.mode.usesMicrophone {
                    Text(String(format: "输入 %.0f dBFS    增益 %+.1f dB", health.rawDBFS, health.gainDB))
                        .monospacedDigit()
                        .fixedSize()
                        .help(String(format: "处理后 %.0f dBFS，估计底噪 %.0f dBFS", health.outputDBFS, health.noiseDBFS))
                } else {
                    Text("电脑声音 · 麦克风关闭")
                }
                if let hint = session.networkStatus ?? session.microphoneWarning ?? (session.mode.usesMicrophone ? health.hint : nil) {
                    Text(hint).foregroundColor(.orange).lineLimit(3).fixedSize(horizontal: false, vertical: true).help(hint)
                }
            } else {
                Label(session.hasUnsavedTranscript ? "未保存 · 退出后将丢失" : "本次同传已结束",
                      systemImage: session.hasUnsavedTranscript ? "exclamationmark.circle" : "checkmark.circle")
                    .foregroundStyle(session.hasUnsavedTranscript ? Color.orange : .secondary)
            }
            Spacer(minLength: 0)
            if unconfirmed > 0 {
                Toggle("显示未定稿（\(unconfirmed)）", isOn: $showUnconfirmed)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .fixedSize()
                    .help("显示或隐藏识别中断、未能定稿的片段。保存记录时会保留这些片段。")
                Divider().frame(height: 16)
            }
            Button { showDetails.toggle() } label: {
                Label("质量统计", systemImage: "chart.bar")
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .popover(isPresented: $showDetails, arrowEdge: .bottom) {
                CaptionQualityDetails(quality: session.quality, entries: session.entries)
                    .frame(width: 300)
                    .padding(18)
            }
            Divider().frame(height: 16)
            CaptionCostButton()
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Color.ftSurface)
    }
}
