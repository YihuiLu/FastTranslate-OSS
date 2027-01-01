import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct CaptionRecordsView: View {
    @ObservedObject var store = CaptionRecordStore.shared
    @State private var selectedID: UUID?
    @State private var filter = RecordFilter.all
    @State private var search = ""
    @State private var job: Task<Void, Never>?
    @State private var progress = ""
    @State private var errorMessage: String?
    @State private var confirmation: Confirmation?

    private enum Confirmation: Identifiable {
        case delete(CaptionRecord)
        case summary(CaptionRecord, [String], TranslationDestination)
        case retry(CaptionRecord, CaptionEntry, TranslationDestination)
        var id: UUID {
            switch self {
            case .delete(let record), .summary(let record, _, _), .retry(let record, _, _): return record.id
            }
        }
    }

    @State private var recordSearch = ""
    @State private var copied = false

    private var records: [CaptionRecord] {
        recordSearch.isEmpty ? store.records : store.records.filter { $0.matches(recordSearch) }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                if let record = records.first(where: { $0.id == selectedID }) {
                    ScrollViewReader { proxy in detail(record, proxy: proxy) }.id(record.id)
                } else {
                    VStack(spacing: 15) {
                        Image(systemName: "captions.bubble").font(.system(size: 38)).foregroundStyle(Color.ftBlue)
                        Text(store.records.isEmpty ? "还没有同传记录" : records.isEmpty ? "没有匹配的记录" : "选择一场同传")
                            .font(.title2.bold())
                        if store.records.isEmpty {
                            Text("开启自动保存，或在结束同传后保存本次记录。")
                                .foregroundStyle(.secondary)
                            Button("打开 AI 同传") { CaptionWindowController.shared.showMain() }
                                .controlSize(.large).buttonStyle(.borderedProminent)
                        } else if records.isEmpty {
                            Button("清空搜索") { recordSearch = "" }.buttonStyle(.link)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.ftSurface)
        }
        .onAppear {
            selectedID = store.requestedRecordID.flatMap { requested in
                store.records.first { $0.id == requested }?.id
            } ?? store.records.first?.id
            store.requestedRecordID = nil
        }
        .onChange(of: recordSearch) { _ in
            if !records.contains(where: { $0.id == selectedID }) { selectedID = records.first?.id }
        }
        .onChange(of: selectedID) { _ in filter = .all; search = ""; errorMessage = nil; copied = false }
        .onDisappear { job?.cancel() }
        .alert(item: $confirmation, content: prompt)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("记录").font(.system(size: 23, weight: .bold))
                Spacer()
                Text("\(records.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 22)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索时间或内容", text: $recordSearch)
                    .textFieldStyle(.plain)
                if !recordSearch.isEmpty {
                    Button { recordSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("清空搜索")
                }
            }
            .padding(10)
            .background(Color.ftSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.ftBorder))
            .padding(.horizontal, 16)
            .disabled(job != nil)
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(records) { record in
                        recordButton(record)
                    }
                }
                .padding(.horizontal, 12)
            }
            .disabled(job != nil)
        }
        .padding(.top, 28)
        .frame(width: 239)
        .background(Color.ftCanvas)
    }

    private func recordButton(_ record: CaptionRecord) -> some View {
        let selected = selectedID == record.id
        return Button {
            selectedID = record.id
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                Text(record.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.86)
                    .foregroundStyle(selected ? Color.ftBlue : .primary)
                HStack(spacing: 6) {
                    if record.id == store.currentRecordID {
                        Circle().fill(Color.captionAccent).frame(width: 6, height: 6)
                        Text("进行中 ·")
                    } else if record.endedAt == nil {
                        Text("已恢复 ·").foregroundStyle(.orange)
                    }
                    Text("\(record.entries.count) 条发言" + (record.summary == nil ? "" : " · 已总结"))
                    if store.storageErrors[record.id] != nil {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }.font(.caption).foregroundStyle(.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.ftTint : .clear, in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("删除记录…", role: .destructive) { confirmation = .delete(record) }
                .disabled(job != nil || record.id == store.currentRecordID)
        }
    }

    private func prompt(_ item: Confirmation) -> Alert {
        switch item {
        case .delete(let record):
            return Alert(title: Text("删除本次同传记录及总结？"), message: Text(record.title),
                         primaryButton: .destructive(Text("删除")) {
                store.delete(record)
                guard store.storageErrors[record.id] == nil, !store.records.contains(where: { $0.id == record.id }) else { return }
                let session = CaptionWindowController.shared.session
                if session.displayedRecordID == record.id { session.clearFinishedSession() }
                if selectedID == record.id { selectedID = records.first?.id }
            }, secondaryButton: .cancel(Text("取消")))
        case .summary(let record, let parts, let route):
            let host = URL(string: route.baseURL)?.host ?? "通用 API"
            let detail = "将整场定稿发言分为 \(parts.count) 段发送至 \(host)（\(route.model)）。未定稿不发送。多段会另行合并，可能产生多次费用。成功后才替换原总结。"
            return Alert(title: Text("生成会后总结？"), message: Text(detail), primaryButton: .default(Text("生成")) {
                runJob {
                    let result = try await MeetingSummary.generate(sections: parts, progress: { progress = $0 }) { system, text in
                        return try await TranslatorService.chat(messages: [
                            ["role": "system", "content": system], ["role": "user", "content": text]
                        ], route: route, requireComplete: true)
                    }
                    try Task.checkCancellation()
                    store.saveSummary(result, recordID: record.id)
                }
            }, secondaryButton: .cancel(Text("取消")))
        case .retry(let record, let entry, let route):
            let provider = route.service == .compatible ? URL(string: route.baseURL)?.host ?? route.service.title : route.service.title
            let profile = TranslationProfiles.shared.current
            return Alert(title: Text("补译这条发言？"), message: Text("仅发送本条原文，使用 \(provider) 和「\(profile.name)」配置。已有总结保持不变。"),
                         primaryButton: .default(Text("补译")) {
                runJob {
                    guard let request = store.beginTranslation(entry, in: record.id, fromHistory: true) else { return }
                    defer { store.cancelTranslation(request) }
                    progress = "正在补译…"
                    var updated = entry
                    updated.translation = try await CaptionTranslation.run(text: entry.original, direction: entry.direction, profile: profile, context: [], destinationID: route.id)
                    try Task.checkCancellation()
                    updated.translationFailed = false
                    updated.translationMilliseconds = nil
                    CaptionWindowController.shared.session.updateTranslation(updated, request: request)
                }
            }, secondaryButton: .cancel(Text("取消")))
        }
    }

    @MainActor private func runJob(_ operation: @escaping @MainActor () async throws -> Void) {
        guard job == nil else { return }
        errorMessage = nil
        job = Task {
            defer { progress = ""; job = nil }
            do { try await operation() } catch { if !Task.isCancelled { errorMessage = error.localizedDescription } }
        }
    }

    private func detail(_ record: CaptionRecord, proxy: ScrollViewProxy) -> some View {
        let active = record.id == store.currentRecordID
        let status = record.endedAt == nil ? "已从中断恢复，末句可能不完整" : "本机记录"
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = record.entries.filter {
            (filter != .missing || !store.isTranslating($0.id, in: record.id)) &&
            filter.matches($0, active: active) && (query.isEmpty || $0.original.localizedCaseInsensitiveContains(query) || $0.translation.localizedCaseInsensitiveContains(query))
        }
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(record.title).font(.system(size: 18, weight: .bold)).lineLimit(1).minimumScaleFactor(0.80)
                    Text(active ? "进行中 · 结束后可总结" : "\(status) · \(record.entries.count) 条发言").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                FTIconButton(copied ? "已复制双语内容" : "复制双语内容", copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(CaptionRecord.copyText(record.entries), forType: .string)
                }.disabled(record.entries.isEmpty)
                FTIconButton("删除记录", "trash") { confirmation = .delete(record) }.disabled(active || job != nil)
                FTIconButton("导出 Markdown", "square.and.arrow.up") { export(record) }.disabled(record.entries.isEmpty)
                if let job {
                    ProgressView().controlSize(.small)
                    Text(progress).font(.caption)
                    Button("取消") { job.cancel() }
                } else {
                    Button {
                        confirmation = .summary(record, MeetingSummary.sections(record.entries), .dialogue)
                    } label: {
                        Label(record.summary == nil ? "生成总结" : "重新总结", systemImage: "sparkles")
                    }.buttonStyle(.borderedProminent)
                        .disabled(active || !record.entries.contains { $0.unconfirmed != true })
                }
            }
            if let message = store.storageErrors[record.id] ?? errorMessage {
                Text(message).font(.caption).foregroundStyle(.orange).padding(.top, 8).textSelection(.enabled)
            }
            HStack(spacing: 14) {
                Picker("筛选", selection: $filter) {
                    ForEach(RecordFilter.allCases, id: \.self) { type in
                        Text("\(type.rawValue) \(record.entries.filter { type.matches($0, active: active) }.count)").tag(type)
                    }
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 310)
                Spacer()
                if entries.count > 30, let first = entries.first, let last = entries.last {
                    FTIconButton("跳到第一条发言", "arrow.up.to.line") {
                        proxy.scrollTo(first.id, anchor: .top)
                    }
                    FTIconButton("跳到最后一条发言", "arrow.down.to.line") {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                TextField("搜索原文或译文", text: $search).frame(maxWidth: 230)
                    .textFieldStyle(.roundedBorder)
            }.padding(.vertical, 16)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if filter == .all && query.isEmpty {
                        if let quality = record.quality {
                            DisclosureGroup("质量统计") {
                                CaptionQualityDetails(quality: quality, entries: record.entries).padding(.top, 10)
                            }.padding(14).background(Color.ftCanvas, in: RoundedRectangle(cornerRadius: 12))
                        }
                        if let summary = record.summary {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("会后总结", systemImage: "sparkles").font(.headline).foregroundStyle(Color.ftBlue)
                                Text(summary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            }.padding(18).background(Color.ftTint, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    if entries.isEmpty {
                        Text("没有符合条件的发言").foregroundStyle(.secondary).padding(.vertical, 25)
                            .frame(maxWidth: .infinity)
                    }
                    ForEach(entries) { entry in
                        row(entry, record: record, active: active).id(entry.id)
                    }
                }.padding(.vertical, 18)
            }.id(filter)
        }.padding(.horizontal, 27).padding(.top, 28)
    }

    private func row(_ entry: CaptionEntry, record: CaptionRecord, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.languageLabel).font(.caption.bold()).foregroundColor(entry.direction == .incoming ? Color.ftBlue : Color.captionAccent)
                Text(entry.createdAt.formatted(date: .omitted, time: .standard))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(entry.original)
                .font(.body)
                .foregroundColor(.secondary)
                .textSelection(.enabled)
            if let raw = entry.rawRecognition {
                DisclosureGroup("已折叠连续重复内容，查看识别原文") {
                    Text(raw).textSelection(.enabled)
                }
                .font(.caption)
            }
            if entry.unconfirmed == true {
                Text("识别中断 · 未定稿").font(.caption).foregroundColor(.orange)
            } else if store.isTranslating(entry.id, in: record.id) {
                Text("正在翻译…").font(.caption).foregroundColor(.secondary)
            } else if !active && RecordFilter.missing.matches(entry, active: false) {
                Button("补译这条发言") { confirmation = .retry(record, entry, .current) }.disabled(job != nil)
            } else if !entry.translation.isEmpty {
                Text(entry.translation)
                    .font(.system(size: 18, weight: .medium))
                    .textSelection(.enabled)
            } else if entry.translationFailed {
                Text("该条翻译失败").font(.caption).foregroundColor(.orange)
            } else {
                Text("等待翻译…").font(.caption).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
        .overlay(alignment: .bottom) { Divider() }
    }
    private func export(_ record: CaptionRecord) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "FastTranslate-同传记录.md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.markdown(for: record).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
