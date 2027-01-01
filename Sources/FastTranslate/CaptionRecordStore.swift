import Foundation

struct CaptionRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let startedAt: Date
    var endedAt: Date?
    var mode: CaptionAudioMode
    var entries: [CaptionEntry]
    var summary: String?
    var quality: CaptionQuality?

    func matches(_ query: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || title.localizedCaseInsensitiveContains(text)
            || summary?.localizedCaseInsensitiveContains(text) == true
            || entries.contains { $0.original.localizedCaseInsensitiveContains(text) || $0.translation.localizedCaseInsensitiveContains(text) }
    }

    static func copyText(_ entries: [CaptionEntry]) -> String {
        entries.map { entry in
            let text = (entry.unconfirmed == true ? "〔未定稿〕" : "") + entry.original
            return entry.translation.isEmpty ? text : text + "\n" + entry.translation
        }.joined(separator: "\n\n")
    }

    var title: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: startedAt) + " · " + mode.rawValue
    }
}

@MainActor
final class CaptionRecordStore: ObservableObject {
    static let shared = CaptionRecordStore()
    @Published private(set) var records: [CaptionRecord] = []
    @Published private(set) var currentRecordID: UUID?
    @Published var requestedRecordID: UUID?
    @Published private(set) var storageErrors = [UUID: String]()

    struct TranslationRequest: Equatable {
        fileprivate struct Row: Hashable {
            let recordID: UUID
            let entryID: UUID
        }
        fileprivate let row: Row
        fileprivate let token = UUID()
        var recordID: UUID { row.recordID }
    }

    // Live and history retries share a single in-flight request per row. Never persist pending flags.
    // 实时翻译与记录补译共用每行的请求状态。进程重启后允许重新补译。
    @Published private var pending: [TranslationRequest.Row: UUID] = [:]
    var hasUnfinishedTranslations: Bool { !pending.isEmpty }

    func isTranslating(_ entryID: UUID, in recordID: UUID) -> Bool {
        pending[.init(recordID: recordID, entryID: entryID)] != nil
    }

    func beginTranslation(_ entry: CaptionEntry, in recordID: UUID, fromHistory: Bool) -> TranslationRequest? {
        let row = TranslationRequest.Row(recordID: recordID, entryID: entry.id)
        guard pending[row] == nil, entry.unconfirmed != true else { return nil }
        if fromHistory {
            guard recordID != currentRecordID,
                  let saved = records.first(where: { $0.id == recordID })?.entries.first(where: { $0.id == entry.id }),
                  saved == entry, RecordFilter.missing.matches(saved, active: false) else { return nil }
        }
        let request = TranslationRequest(row: row)
        pending[row] = request.token
        return request
    }

    func cancelTranslation(_ request: TranslationRequest) {
        if pending[request.row] == request.token { pending[request.row] = nil }
    }

    func finishTranslation(_ request: TranslationRequest, with entry: CaptionEntry) -> Bool {
        guard pending[request.row] == request.token, entry.id == request.row.entryID else { return false }
        pending[request.row] = nil
        updateEntry(entry, recordID: request.recordID)
        return true
    }

    private let directory: URL
    private var currentRows: [UUID: Int] = [:]
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
    private let writeError = "记录写入失败，请在退出前导出备份并检查磁盘空间和权限"

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FastTranslate/CaptionRecords", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        loadRecords()
    }

    @discardableResult
    func begin(mode: CaptionAudioMode, startedAt: Date = Date(), autoSave: Bool = true) -> UUID {
        // An unsaved session keeps a stable ID so late translations can follow a manual save.
        // 关闭自动保存时先保留会话标识，手动保存后仍可补回较晚抵达的译文。
        let sessionID = UUID()
        guard autoSave else { return sessionID }
        let record = CaptionRecord(id: sessionID, startedAt: startedAt, endedAt: nil, mode: mode, entries: [], summary: nil)
        records.insert(record, at: 0)
        currentRecordID = record.id
        currentRows.removeAll()
        checkpoint(record)
        return record.id
    }

    @discardableResult
    func saveOnce(_ record: CaptionRecord) -> Bool {
        guard record.endedAt != nil, !record.entries.isEmpty else { return false }
        if let existing = records.first(where: { $0.id == record.id }) {
            save(existing)
        } else {
            save(record)
            if storageErrors[record.id] == nil {
                let index = records.firstIndex { $0.startedAt < record.startedAt } ?? records.endIndex
                records.insert(record, at: index)
            }
        }
        return storageErrors[record.id] == nil
    }

    func finishCurrent(quality: CaptionQuality) {
        guard let id = currentRecordID, let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].endedAt = Date()
        records[index].quality = quality
        save(records[index])
        currentRecordID = nil
        currentRows.removeAll()
    }

    func updateEntry(_ entry: CaptionEntry, recordID: UUID) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        let active = recordID == currentRecordID
        let row = active ? currentRows[entry.id] : records[index].entries.firstIndex { $0.id == entry.id }
        if let row {
            records[index].entries[row] = entry
        } else {
            if active { currentRows[entry.id] = records[index].entries.count }
            records[index].entries.append(entry)
        }
        if active { append(entry, to: records[index]) }
        else { save(records[index]) }
    }

    func saveSummary(_ summary: String, recordID: UUID) {
        guard let index = records.firstIndex(where: { $0.id == recordID }) else { return }
        records[index].summary = summary
        save(records[index])
    }

    func delete(_ record: CaptionRecord) {
        guard currentRecordID != record.id else { return }
        do {
            for file in [journalURL(for: record.id), fileURL(for: record.id)] where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
            pending = pending.filter { $0.key.recordID != record.id }
            records.removeAll { $0.id == record.id }
            storageErrors[record.id] = nil
        } catch {
            storageErrors[record.id] = "删除失败，请检查本机文件权限"
        }
    }

    func markdown(for record: CaptionRecord) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var text = "# FastTranslate 会议记录\n\n"
        text += "- 时间：\(formatter.string(from: record.startedAt))\n"
        if record.endedAt == nil && currentRecordID != record.id {
            text += "- 已从中断的同传恢复，最后一段可能不完整\n"
        }
        text += "- 场景：\(record.mode.rawValue)\n"
        text += "- 发言：\(record.entries.count) 条\n\n"
        if let summary = record.summary, !summary.isEmpty {
            text += "## 会后总结\n\n\(summary)\n\n"
        }
        text += "## 双语记录\n\n"
        for entry in record.entries {
            text += "### \(formatter.string(from: entry.createdAt)) · \(entry.languageLabel)\n\n"
            text += entry.original + "\n\n"
            if entry.rawRecognition != nil { text += "> 连续重复内容已折叠，可在会议记录中查看识别原文\n\n" }
            if entry.unconfirmed == true { text += "> 识别中断，原文未定稿\n\n" }
            if !entry.translation.isEmpty {
                text += "> " + entry.translation.replacingOccurrences(of: "\n", with: "\n> ") + "\n\n"
            }
        }
        return text
    }

    private func loadRecords() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        records = urls.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(CaptionRecord.self, from: data)
        }
        // A crash between the atomic final write and cleanup must never replay stale translations.
        // 若最终文件落盘后、清理前中断，应以正式记录为准，不能用旧译文覆盖。
        let finished = Set(records.map(\.id))
        for url in urls where url.pathExtension == "jsonl" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !finished.contains(id),
                  let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
            let lines = data.split(separator: 0x0a)
            guard let header = lines.first, var record = try? decoder.decode(CaptionRecord.self, from: header),
                  record.id == id, record.endedAt == nil else { continue }
            var rows = [UUID: Int]()
            for index in record.entries.indices { rows[record.entries[index].id] = index }
            for line in lines.dropFirst() {
                guard let entry = try? decoder.decode(CaptionEntry.self, from: line) else {
                    storageErrors[id] = "中断时有部分字幕未写完，已恢复其余内容。"
                    continue
                }
                if let row = rows[entry.id] {
                    record.entries[row] = entry
                } else {
                    rows[entry.id] = record.entries.count
                    record.entries.append(entry)
                }
            }
            records.append(record)
        }
        records.sort { $0.startedAt > $1.startedAt }
    }

    // Start a journal or repair a failed append using the current in-memory transcript.
    // 启动自动保存，或在写入失败后用内存中的完整字幕重建增量文件。
    private func checkpoint(_ record: CaptionRecord) {
        do {
            var header = try encoder.encode(record)
            header.append(0x0a)
            try header.write(to: journalURL(for: record.id), options: .atomic)
            if storageErrors[record.id] != nil { storageErrors[record.id] = nil }
        } catch {
            storageErrors[record.id] = writeError
        }
    }

    private func append(_ entry: CaptionEntry, to record: CaptionRecord) {
        guard storageErrors[record.id] == nil else { checkpoint(record); return }
        do {
            var line = try encoder.encode(entry)
            line.append(0x0a)
            let file = try FileHandle(forWritingTo: journalURL(for: record.id))
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: line)
        } catch {
            checkpoint(record)
        }
    }

    private func save(_ record: CaptionRecord) {
        if record.id == currentRecordID && record.endedAt == nil { checkpoint(record); return }
        do {
            try encoder.encode(record).write(to: fileURL(for: record.id), options: .atomic)
            let journal = journalURL(for: record.id)
            if FileManager.default.fileExists(atPath: journal.path) { try FileManager.default.removeItem(at: journal) }
            if storageErrors[record.id] != nil { storageErrors[record.id] = nil }
        } catch {
            storageErrors[record.id] = writeError
        }
    }

    private func journalURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".jsonl")
    }

    private func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }
}
