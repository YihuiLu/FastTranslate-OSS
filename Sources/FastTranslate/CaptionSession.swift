import Foundation
import OSLog
import Combine

struct CaptionEntry: Identifiable, Codable, Equatable {
    struct Direction: Codable, Equatable {
        let sourceLanguage: TargetLanguage
        let targetLanguage: TargetLanguage
        static let incoming = Direction(source: .en, target: .zh)
        static let outgoing = Direction(source: .zh, target: .en)

        init(source: TargetLanguage, target: TargetLanguage) {
            sourceLanguage = source
            targetLanguage = target
        }

        var reversed: Direction { Direction(source: targetLanguage, target: sourceLanguage) }
        var label: String { "\(sourceLanguage.selectionTitle) → \(targetLanguage.selectionTitle)" }

        static func detect(from text: String) -> Direction {
            TranslationDirection(text: text, target: .auto).target == .en ? .outgoing : .incoming
        }

        // Keep reading legacy records and interrupted journals, including both English directions.
        // 兼容旧版已完成记录和中断日志中的中英方向标记。
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let legacy = try? value.decode(String.self) {
                switch legacy {
                case "incoming": self = .incoming
                case "outgoing": self = .outgoing
                default: throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown direction / 未知方向")
                }
            } else {
                let pair = try value.decode([TargetLanguage].self)
                guard pair.count == 2, pair[1] != .auto else {
                    throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid pair / 无效语种组合")
                }
                self.init(source: pair[0], target: pair[1])
            }
        }

        func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            if self == .incoming { try value.encode("incoming") }
            else if self == .outgoing { try value.encode("outgoing") }
            else { try value.encode([sourceLanguage, targetLanguage]) }
        }
    }

    let id: UUID
    let createdAt: Date
    let original: String
    var translation: String
    let direction: Direction
    var translationFailed: Bool
    var unconfirmed: Bool?
    var rawRecognition: String?
    var translationMilliseconds: Int?

    var languageLabel: String {
        direction.label
    }
}

@MainActor
final class CaptionSession: ObservableObject {
    @Published private(set) var entries: [CaptionEntry] = []
    @Published private(set) var partialOriginal = ""
    @Published private(set) var partialTranslation = ""
    @Published private(set) var partialDirection: CaptionEntry.Direction?
    @Published private(set) var networkStatus: String?
    @Published private(set) var quality = CaptionQuality(online: false)
    @Published private(set) var microphoneHealth = MicrophoneHealth()
    @Published private(set) var microphoneWarning: String?
    private var preview = CaptionPreview()
    private var previewTask: Task<Void, Never>?
    private var previewToken = 0
    private var displayedPrefix = ""
    private var translationDestinations: [UUID: String] = [:]
    @Published private(set) var isRunning = false
    @Published private(set) var isPreparing = false
    @Published private(set) var isStopping = false
    @Published private(set) var idleWarning: Int?
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var backend: CaptionBackend?
    @Published var languages = CaptionLanguages.load() {
        didSet { languages.save() }
    }
    private(set) var activeLanguages = CaptionLanguages()
    @Published var recognitionSource = Config.captionRecognitionSource {
        didSet { Config.captionRecognitionSource = recognitionSource }
    }
    @Published private(set) var inputLevel: Float = 0
    @Published var mode = Config.captionAudioMode {
        didSet { Config.captionAudioMode = mode }
    }
    @Published var errorMessage: String?
    @Published var notice: String?

    let modelManager = LocalModelManager.shared
    private let capture = LiveAudioCapture()
    private let engine = LocalCaptionEngine()
    private let store = CaptionRecordStore.shared
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "CaptionSession")
    private var speechThreshold: Float = 0.012
    private var maximumSegmentDuration: Double { backend == .qwenMLX ? 15 : 30 }
    private let segmentOverlapDuration: Double = 0.6
    private let speechProbeDuration = CaptionSpeech.probeSeconds
    private var activeLocalModel: LocalSpeechModel?
    private var onlineStream: CaptionConnection?
    private var authorizing: Task<CaptionServiceRoute.Authorization, Error>?
    private var translationAuthorization: CaptionTranslation.Authorization?
    private var keyObserver: AnyCancellable?
    private var onlinePartialID: Int?
    private var latestOnlineSentenceID = 0
    private var loopTask: Task<Void, Never>?
    private var elapsedTimer: Timer?
    private var idleTimer = CaptionIdleTimer(now: 0)
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    @Published var idleLimit = CaptionIdleLimit(rawValue: UserDefaults.standard.object(forKey: CaptionIdleLimit.key) as? Int ?? -1) ?? .defaultLimit {
        didSet {
            UserDefaults.standard.set(idleLimit.rawValue, forKey: CaptionIdleLimit.key)
            continueListening()
        }
    }
    private var translationTasks: [UUID: Task<Void, Never>] = [:]
    @Published private(set) var displayedRecordID: UUID?
    @Published private(set) var savingAutomatically = false
    private var endedAt: Date?
    private var recordingMode: CaptionAudioMode = .faceToFace
    private var storageWarning: String?

    var hasUnsavedTranscript: Bool {
        guard !isRunning, !isPreparing, !isStopping, !entries.isEmpty, let id = displayedRecordID else { return false }
        return store.storageErrors[id] != nil || (!savingAutomatically && !store.records.contains { $0.id == id })
    }

    @discardableResult
    func saveFinishedSession() -> Bool {
        guard !isRunning, !isPreparing, !isStopping, !entries.isEmpty,
              let id = displayedRecordID, let startedAt, let endedAt else { return false }
        let record = CaptionRecord(id: id, startedAt: startedAt, endedAt: endedAt,
                                   mode: recordingMode, entries: entries, summary: nil, quality: quality)
        if store.saveOnce(record) { return true }
        errorMessage = store.storageErrors[id] ?? "未能写入同传记录，请复制后备份。"
        return false
    }

    func selectRecord() {
        store.requestedRecordID = displayedRecordID
    }

    private var profile: TranslationProfile?
    private var startedAt: Date?
    private var lifecycleID = 0
    private var transcriptionToken = 0
    private var transcribing = false
    private var hasSpeech = false
    private var silentPasses = 0
    private var lastPartialAt = Date.distantPast
    private var lastCommittedOriginal = ""
    private var shouldRemoveOverlap = false
    private var retainedOverlap = false

    var localLanguageIssue: String? {
        recognitionSource == .local && modelManager.selectedModel == .qwen3ASR ? languages.qwenSpeechIssue : nil
    }

    var needsSetup: Bool {
        // Preflight is metadata-only. Start authorizes the chosen services once, off the UI thread.
        // 预检只看配置。真正开始后再在后台为所选服务进行一次授权。
        let route = CaptionServiceRoute.current(source: recognitionSource)
        if recognitionSource == .local && (!modelManager.isReady || localLanguageIssue != nil) { return true }
        if route.recognition == .custom && ((route.recognitionAddress ?? "").isEmpty || (route.recognitionModel ?? "").isEmpty) { return true }
        if route.translation.service == .compatible && (!CompatibleAPI.validAddress(route.translation.baseURL) || route.translation.model.isEmpty) { return true }
        return route.usesBailian && (try? QwenTranslation.host(workspace: route.translation.workspace)) == nil
    }

    private var earlyLocalPreview: Bool {
        backend == .qwenMLX || (backend == .metal && (activeLocalModel == .base || activeLocalModel == .small))
    }

    var controlAction: CaptionControlAction {
        if isStopping { return .finishing }
        if isPreparing { return .cancelStart }
        return isRunning ? .stop : .start
    }

    var formattedElapsed: String {
        let seconds = Int(elapsed)
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
    }

    func start() async {
        guard !isRunning, !isPreparing, !isStopping, !hasUnsavedTranscript else { return }
        errorMessage = nil
        notice = nil
        networkStatus = nil
        storageWarning = nil
        speechThreshold = mode == .faceToFace && Config.captionNoiseReduction ? 0.010 : 0.012
        activeLanguages = languages
        let source = recognitionSource
        let shouldSave = UserDefaults.standard.object(forKey: "captionAutoSave") as? Bool ?? true
        let selectedMode = mode
        if source == .local && !modelManager.isReady {
            errorMessage = "请先下载本地识别模型"
            return
        }
        if let localLanguageIssue {
            errorMessage = localLanguageIssue
            return
        }
        let route = CaptionServiceRoute.current(source: source)
        lifecycleID += 1
        let startID = lifecycleID
        isPreparing = true
        if route.usesBailian {
            keyObserver = NotificationCenter.default.publisher(for: BailianCredential.didChange).sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, startID == self.lifecycleID, !self.isStopping else { return }
                    self.errorMessage = "百炼密钥已变更，请重新开始同传。"
                    await self.stop()
                }
            }
        }
        capture.onSystemAudioInterrupted = { [weak self] in
            Task { @MainActor in
                guard let self, self.lifecycleID == startID, !self.isStopping, self.isRunning || self.isPreparing else { return }
                self.errorMessage = "电脑声音采集中断，同传已停止。请检查录制权限和声音输出后重试。"
                await self.stop()
            }
        }
        quality = CaptionQuality(online: source == .online)
        microphoneHealth = MicrophoneHealth()
        microphoneWarning = nil
        let selectedProfile = TranslationProfiles.shared.current
        networkStatus = "正在检查同传服务和授权…"
        let task = Task.detached(priority: .userInitiated) { try await route.authorize() }
        authorizing = task
        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        // Ignore an outdated authorization result before touching a newer session.
        // 忽略旧请求的授权结果，避免覆盖新会话。
        guard startID == lifecycleID else { return }
        authorizing = nil
        networkStatus = nil
        defer {
            isPreparing = false
            isStopping = false
        }
        do {
            let access = try result.get()
            try Task.checkCancellation()
            guard route.matches(.current(source: recognitionSource)), selectedMode == mode else {
                throw TranslatorError.destinationChanged
            }
            if let connection = access.connection {
                await releaseLocalModel()
                guard startID == lifecycleID else { throw CancellationError() }
                capture.resetBuffers()
                try await capture.start(mode: selectedMode)
                guard startID == lifecycleID else { throw CancellationError() }
                guard route.matches(.current(source: recognitionSource)) else { throw TranslatorError.destinationChanged }
                let fixedLanguage = activeLanguages.fixedSource?.asr
                let stream = CaptionConnection(makeSocket: {
                    OnlineCaptionStream(configuration: connection, language: fixedLanguage)
                })
                onlineStream = stream
                stream.onInterrupted = { [weak self] sentences in
                    guard let self, self.lifecycleID == startID, self.isRunning else { return }
                    self.preserveInterruptedSpeech(sentences)
                }
                stream.onRetry = { [weak self] attempt in
                    guard let self, self.lifecycleID == startID else { return }
                    self.quality.reconnects += 1
                    self.networkStatus = "正在重连（\(attempt)/3），保留最近 5 秒声音"
                }
                stream.onConnected = { [weak self] in
                    guard let self, self.lifecycleID == startID else { return }
                    self.capture.trim(lastSeconds: 5)
                    self.networkStatus = nil
                }
                try await stream.connect()
            } else {
                let selectedModel = modelManager.selectedModel
                activeLocalModel = selectedModel
                backend = try await engine.load(
                    model: selectedModel, at: modelManager.modelURL, preferGPU: Config.preferCaptionGPU,
                    fallback: modelManager.whisperFallbackURL, source: activeLanguages.fixedSource
                )
                if backend != .qwenMLX {
                    if selectedModel == .qwen3ASR {
                        notice = "Qwen3-ASR 暂时无法启动，本次会话使用 Whisper。" + (activeLanguages.whisperSpeechNotice ?? "")
                    } else {
                        notice = activeLanguages.whisperSpeechNotice
                    }
                }
                guard startID == lifecycleID else { throw CancellationError() }
                try await capture.start(mode: selectedMode)
            }
            guard startID == lifecycleID else { throw CancellationError() }
            guard route.matches(.current(source: recognitionSource)) else { throw TranslatorError.destinationChanged }
            translationAuthorization = access.translation
            if source == .local { capture.resetBuffers() }
            translationDestinations.removeAll()
            preview = CaptionPreview()
            entries = []
            resetRecognitionState()
            lastCommittedOriginal = ""
            elapsed = 0
            let startTime = Date()
            startedAt = startTime
            endedAt = nil
            inputLevel = 0
            profile = selectedProfile
            recordingMode = selectedMode
            savingAutomatically = shouldSave
            displayedRecordID = store.begin(mode: selectedMode, startedAt: startTime, autoSave: shouldSave)
            refreshStorageWarning()
            isRunning = true
            continueListening()
            startElapsedTimer()
            if let stream = onlineStream {
                startOnlineLoop(stream, sessionID: startID)
            } else {
                startLoop()
            }
        } catch {
            keyObserver = nil
            translationAuthorization = nil
            networkStatus = nil
            onlineStream?.close()
            onlineStream = nil
            await capture.stop()
            await releaseLocalModel()
            if startID == lifecycleID {
                errorMessage = error.localizedDescription
            }
        }
    }

    func stop() async {
        guard (isRunning || isPreparing), !isStopping else { return }
        if isPreparing {
            isStopping = true
            lifecycleID += 1
            if let authorizing {
                self.authorizing = nil
                keyObserver = nil
                networkStatus = nil
                isPreparing = false
                isStopping = false
                authorizing.cancel()
                return
            }
            onlineStream?.close()
            return
        }
        await finishSession(flushOnline: true)
    }

    private func finishSession(flushOnline: Bool) async {
        guard isRunning, !isStopping else { return }
        isStopping = true
        idleWarning = nil
        onlineStream?.prepareToStop()
        cancelPreview()
        let finishingLoop = loopTask
        loopTask = nil
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        await capture.stop(clearBuffers: false)
        await finishingLoop?.value

        if let stream = onlineStream {
            if flushOnline {
                do {
                    try await stream.finish { capture.drain(maxSeconds: 0.16).samples }
                } catch {
                    notice = "线上识别未能完成最后一段，已定稿的字幕已保留。\(error.localizedDescription)"
                }
            }
            stream.close()
            onlineStream = nil
            networkStatus = nil
        } else {
            await finishLocalAudio()
            await releaseLocalModel()
        }
        capture.resetBuffers()
        // Allow the last translation to settle without blocking stop on a slow provider.
        // 给最后一句译文留出保存时间，慢请求超时后仍可在后台补回。
        let deadline = uptime + 2
        while hasPendingTranslations && uptime < deadline && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
        resetRecognitionState()
        lifecycleID += 1
        isRunning = false
        isStopping = false
        keyObserver = nil
        translationAuthorization = nil
        endedAt = Date()
        microphoneWarning = nil
        inputLevel = 0
        if savingAutomatically {
            store.finishCurrent(quality: quality)
            refreshStorageWarning()
        }
    }

    private func releaseLocalModel() async {
        await engine.unload()
        activeLocalModel = nil
        backend = nil
    }

    private func finishLocalAudio() async {
        let pending = capture.snapshot(lastSeconds: 1.5)
        let newDuration = Double(pending.samples.count) / 16_000 - (retainedOverlap ? segmentOverlapDuration : 0)
        if !hasSpeech, newDuration > 0,
           CaptionSpeech.isAudible(capture.snapshot(lastSeconds: newDuration).samples, threshold: speechThreshold) {
            capture.trim(lastSeconds: 1.5)
            hasSpeech = true
        }
        while hasSpeech {
            let fullSegment = capture.snapshot(lastSeconds: maximumSegmentDuration).samples.count >= Int(maximumSegmentDuration * 16_000)
            await finalizeAudio(keepOverlap: fullSegment)
        }
        if !partialOriginal.isEmpty { commit(partialOriginal, unconfirmed: true) }
    }

    func clearFinishedSession() {
        guard !isRunning, !isPreparing, !isStopping else { return }
        displayedRecordID = nil
        startedAt = nil
        endedAt = nil
        entries = []
        partialOriginal = ""
        elapsed = 0
        errorMessage = nil
        notice = nil
    }

    private func resetRecognitionState() {
        clearPartial()
        latestOnlineSentenceID = 0
        hasSpeech = false
        silentPasses = 0
        lastPartialAt = .distantPast
        shouldRemoveOverlap = false
        retainedOverlap = false
        transcribing = false
    }

    func continueListening() {
        idleTimer = CaptionIdleTimer(now: uptime)
        idleWarning = nil
    }

    private func recognized(_ text: String) {
        idleTimer.recognize(text, now: uptime)
    }

    private func startElapsedTimer() {
        let sessionID = lifecycleID
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.lifecycleID == sessionID, self.isRunning, !self.isStopping else { return }
                self.elapsed = Date().timeIntervalSince(self.startedAt ?? Date())
                if self.recordingMode.usesMicrophone {
                    self.microphoneHealth = self.capture.microphoneHealth
                    self.quality.observe(self.microphoneHealth)
                    let warning = MicrophoneDevice.lidWarning(mode: self.recordingMode, selected: self.capture.inputDevice,
                                                              rawDBFS: self.microphoneHealth.rawDBFS)
                    if self.microphoneWarning != warning { self.microphoneWarning = warning }
                }
                let state = self.idleTimer.check(
                    now: self.uptime, limit: self.idleLimit,
                    pendingSpeech: self.transcribing || self.hasSpeech || self.inputLevel >= self.speechThreshold
                )
                switch state {
                case .active:
                    if self.idleWarning != nil { self.idleWarning = nil }
                case .warning(let seconds):
                    self.idleWarning = seconds
                case .stop:
                    self.notice = "连续\(self.idleLimit.title)未识别到说话，同传已自动停止。"
                    await self.stop()
                }
            }
        }
    }

    private func startOnlineLoop(_ stream: CaptionConnection, sessionID: Int) {
        stream.listen { [weak self] sentence in
            guard let self, self.isRunning, self.lifecycleID == sessionID else { return }
            self.receive(sentence)
        }

        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isRunning, !self.isStopping, self.lifecycleID == sessionID else { return }
                // Include transport time in pacing so a slow send does not accumulate an extra delay per frame.
                // 发送耗时计入采样周期，避免慢网下每帧再多等一个完整周期。
                let nextFrame = ContinuousClock.now.advanced(by: .milliseconds(85))
                let levels = self.capture.sourceLevels(lastSeconds: 0.16)
                self.inputLevel = max(levels.microphone, levels.system)
                do {
                    try await stream.pump { self.capture.drain(maxSeconds: 0.16).samples }
                } catch {
                    guard !self.isStopping, self.lifecycleID == sessionID else { return }
                    self.errorMessage = error.localizedDescription
                    self.loopTask = nil
                    await self.finishSession(flushOnline: false)
                    return
                }
                try? await Task.sleep(until: nextFrame, clock: .continuous)
            }
        }
    }

    private func receive(_ sentence: OnlineCaptionStream.Sentence) {
        for update in sentence.transcriptUpdates {
            commit(update.text, language: update.language, unconfirmed: update.unconfirmed, row: update.row)
        }
        latestOnlineSentenceID = max(latestOnlineSentenceID, sentence.id)
        let current = sentence.id == latestOnlineSentenceID
        if sentence.isFinal {
            if sentence.failed {
                quality.recognitionFailures += 1
                notice = "有一句未能完成识别，已继续收听。"
            } else if sentence.text.isEmpty {
                quality.emptyFinals += 1
            }
            if current { clearPartial() }
            return
        }
        guard current else { return }
        if onlinePartialID != sentence.id { clearPartial() }
        onlinePartialID = sentence.id
        updateDraft(sentence.text, prefix: sentence.stablePrefix, language: sentence.language)
    }

    // Several provider items may still be awaiting their finals. Keep every draft, without translating it.
    // 多句可能同时等待定稿。中断时按顺序保留全部草稿，不发起翻译。
    private func preserveInterruptedSpeech(_ pending: [OnlineCaptionStream.Sentence]) {
        latestOnlineSentenceID = 0
        for sentence in pending {
            quality.recognitionFailures += 1
            commit(sentence.text, language: sentence.language, unconfirmed: true, row: sentence.row)
        }
        if pending.isEmpty, !partialOriginal.isEmpty {
            quality.recognitionFailures += 1
            commit(partialOriginal, unconfirmed: true)
        }
        clearPartial()
    }

    // Quitting also cancels late translations belonging to earlier saved sessions.
    // 退出还会中止前一场已保存同传仍在等待的译文。
    var hasUnfinishedTranslations: Bool { store.hasUnfinishedTranslations }

    private var hasPendingTranslations: Bool {
        translationTasks.keys.contains { translationDestinations[$0] != nil }
    }

    private func cancelPreview() {
        previewToken += 1
        previewTask?.cancel()
        previewTask = nil
        preview.resetSource()
        displayedPrefix = ""
        partialTranslation = ""
    }

    private func clearPartial() {
        cancelPreview()
        onlinePartialID = nil
        partialDirection = nil
        partialOriginal = ""
    }

    private func context(before id: UUID?, destination: String) -> [CaptionEntry] {
        guard Config.captionContext else { return [] }
        let end = id.flatMap { id in entries.lastIndex { $0.id == id } } ?? entries.endIndex
        return entries[..<end].suffix(3).filter {
            $0.unconfirmed != true && !$0.translationFailed && !$0.translation.isEmpty &&
            translationDestinations[$0.id] == destination && Date().timeIntervalSince($0.createdAt) <= 90
        }
    }

    private func updateDraft(_ text: String, prefix: String, language: String? = nil) {
        guard let profile else { return }
        if CaptionRepetition.compact(text) != text {
            cancelPreview()
            return
        }
        if partialOriginal != text { recognized(text) }
        guard let direction = activeLanguages.direction(text: text, language: language, profile: profile) else {
            clearPartial()
            return
        }
        if !Config.captionPreview || direction != partialDirection || !text.hasPrefix(preview.source) || !text.hasPrefix(displayedPrefix) {
            cancelPreview()
        }
        partialDirection = direction
        partialOriginal = text
        guard !isStopping, Config.captionPreview, previewTask == nil, !hasPendingTranslations,
              !prefix.isEmpty, text.hasPrefix(prefix),
              preview.shouldRequest(prefix, direction: direction, now: uptime) else { return }
        let token = previewToken
        let destination = CaptionTranslation.destinationID
        let previous = context(before: nil, destination: destination)
        let authorization = translationAuthorization
        previewTask = Task { [weak self] in
            let result = try? await CaptionTranslation.run(
                text: prefix, direction: direction, profile: profile, context: previous, destinationID: destination, authorization: authorization
            )
            guard let self, token == self.previewToken else { return }
            self.previewTask = nil
            guard let result, !result.isEmpty, self.isRunning, !self.isStopping, Config.captionPreview,
                  destination == CaptionTranslation.destinationID,
                  self.partialOriginal.hasPrefix(prefix), self.partialDirection == direction else { return }
            self.partialTranslation = result
            self.displayedPrefix = prefix
            self.quality.previews += 1
        }
    }

    private func startLoop() {
        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isRunning, !self.isStopping else { return }
                await self.processAudio()
                guard !self.isStopping else { return }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func processAudio() async {
        guard !transcribing else { return }
        let recent = capture.snapshot(lastSeconds: speechProbeDuration)
        let levels = capture.sourceLevels()
        inputLevel = max(levels.microphone, levels.system)
        let audible = recent.level >= speechThreshold

        if audible {
            if !hasSpeech {
                capture.trim(lastSeconds: 0.75)
                lastPartialAt = .distantPast
            }
            hasSpeech = true
            silentPasses = 0
        } else if hasSpeech {
            silentPasses += 1
        } else {
            silentPasses = 0
            return
        }

        let buffered = capture.snapshot(lastSeconds: maximumSegmentDuration)
        let bufferedDuration = Double(buffered.samples.count) / 16000
        let endedBySilence = !audible && silentPasses >= 2
        let reachedMaximumLength = bufferedDuration >= maximumSegmentDuration
        if endedBySilence || reachedMaximumLength {
            await finalizeAudio(keepOverlap: reachedMaximumLength && audible)
            return
        }

        let previewInterval = earlyLocalPreview ? 1.4 : 2.0
        guard audible,
              bufferedDuration >= previewInterval,
              Date().timeIntervalSince(lastPartialAt) >= previewInterval else { return }
        await updatePartial(audio: buffered)
    }

    private func updatePartial(audio: (samples: [Float], level: Float)) async {
        lastPartialAt = Date()
        let recognitionID = lifecycleID
        let token = beginTranscription()
        logger.info("Partial recognition started: \(audio.samples.count) samples")
        do {
            let transcript = try await engine.transcribe(
                samples: audio.samples, recognitionHints: profile?.speechPrompt ?? ""
            )
            let text = transcript.text
            let activeBackend = await engine.backend
            guard token == transcriptionToken else { return }
            transcribing = false
            guard isRunning, recognitionID == lifecycleID else { return }
            if backend == .qwenMLX, activeBackend != .qwenMLX {
                notice = "Qwen3-ASR 识别中断，已用 Whisper 重试当前片段。" + (activeLanguages.whisperSpeechNotice ?? "")
            }
            backend = activeBackend
            let reconciled = removingOverlapIfNeeded(text)
            if !reconciled.isEmpty {
                updateDraft(reconciled, prefix: reconciled, language: transcript.language)
            }
            logger.info("Partial recognition completed with \(reconciled.count) characters")
        } catch {
            if token == transcriptionToken { transcribing = false }
            if isRunning, recognitionID == lifecycleID { quality.recognitionFailures += 1 }
            logger.error("Partial recognition failed: \(error.localizedDescription)")
            if isRunning, recognitionID == lifecycleID { errorMessage = error.localizedDescription }
        }
    }

    private func finalizeAudio(keepOverlap: Bool) async {
        let previousPartial = partialOriginal
        retainedOverlap = keepOverlap
        let audio = capture.drain(
            maxSeconds: maximumSegmentDuration,
            overlapSeconds: keepOverlap ? segmentOverlapDuration : 0
        )
        hasSpeech = false
        silentPasses = 0
        lastPartialAt = .distantPast
        // The short speech probe already passed. Trailing silence dilutes whole-segment RMS.
        // 短窗已触发人声，避免句末静音拉低整段均方根电平而丢句。
        guard audio.samples.count >= 1600 else {
            clearPartial()
            shouldRemoveOverlap = false
            return
        }

        let recognitionID = lifecycleID
        let token = beginTranscription()
        logger.info("Final recognition started: \(audio.samples.count) samples")
        do {
            let transcript = try await engine.transcribe(
                samples: audio.samples, recognitionHints: profile?.speechPrompt ?? ""
            )
            let text = transcript.text
            let activeBackend = await engine.backend
            guard token == transcriptionToken else { return }
            transcribing = false
            guard isRunning, recognitionID == lifecycleID else { return }
            if backend == .qwenMLX, activeBackend != .qwenMLX {
                notice = "Qwen3-ASR 识别中断，已用 Whisper 重试当前片段。" + (activeLanguages.whisperSpeechNotice ?? "")
            }
            backend = activeBackend
            let finalText = removingOverlapIfNeeded(text)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                quality.emptyFinals += 1
                commit(previousPartial, unconfirmed: true)
            } else if let committed = commit(finalText, language: transcript.language) {
                lastCommittedOriginal = committed
            }
            clearPartial()
            logger.info("Final recognition completed with \(finalText.count) characters")
        } catch {
            if token == transcriptionToken { transcribing = false }
            if isRunning, recognitionID == lifecycleID { quality.recognitionFailures += 1 }
            logger.error("Final recognition failed: \(error.localizedDescription)")
            if isRunning, recognitionID == lifecycleID {
                errorMessage = error.localizedDescription
                commit(previousPartial, unconfirmed: true)
                clearPartial()
            }
        }

        guard isRunning, recognitionID == lifecycleID else { return }
        let pending = capture.snapshot(lastSeconds: maximumSegmentDuration)
        let retainedOverlapSamples = keepOverlap ? Int(segmentOverlapDuration * 16000) : 0
        let newSampleCount = max(0, pending.samples.count - retainedOverlapSamples)
        let newAudio = newSampleCount > 0
            ? capture.snapshot(lastSeconds: Double(newSampleCount) / 16000)
            : (samples: [Float](), level: Float(0))
        let current = capture.snapshot(lastSeconds: speechProbeDuration)
        hasSpeech = CaptionSpeech.isAudible(newAudio.samples, threshold: speechThreshold)
        silentPasses = hasSpeech && current.level < speechThreshold ? 1 : 0
        shouldRemoveOverlap = keepOverlap && hasSpeech
    }

    private func beginTranscription() -> Int {
        transcriptionToken += 1
        transcribing = true
        return transcriptionToken
    }

    private func removingOverlapIfNeeded(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shouldRemoveOverlap, !text.isEmpty, !lastCommittedOriginal.isEmpty else { return text }
        let current = Array(text)
        let previous = Array(lastCommittedOriginal.lowercased())
        let lowercased = Array(text.lowercased())
        let maximum = min(48, previous.count, current.count)
        guard maximum >= 2 else { return text }
        for length in stride(from: maximum, through: 2, by: -1) {
            if Array(previous.suffix(length)) == Array(lowercased.prefix(length)) {
                return String(current.dropFirst(length)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let firstWordRange = text.range(of: #"^[\p{L}\p{N}]{4,}(?:['’-][\p{L}\p{N}]+)*"#, options: .regularExpression) {
            let firstWord = text[firstWordRange].lowercased()
            let previousWords = lastCommittedOriginal.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if previousWords.suffix(6).contains(firstWord) {
                return text[firstWordRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    @discardableResult
    private func commit(_ original: String, language: String? = nil, unconfirmed: Bool = false,
                        row: OnlineCaptionStream.Row = .init()) -> String? {
        let raw = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let text = CaptionRepetition.compact(raw)
        guard let direction = activeLanguages.direction(
            text: text, language: language, profile: profile ?? TranslationProfiles.shared.current
        ) else {
            notice = "已跳过所选语言之外的发言。需要翻译多种语言时请选择「多语会议」。"
            return nil
        }
        let entry = CaptionEntry(
            id: row.id,
            createdAt: row.createdAt,
            original: text,
            translation: "",
            direction: direction,
            translationFailed: false, unconfirmed: unconfirmed ? true : nil,
            rawRecognition: raw == text ? nil : raw
        )
        guard row.write(entry, to: &entries) else { return nil }
        if !unconfirmed { recognized(text) }
        if let displayedRecordID {
            store.updateEntry(entry, recordID: displayedRecordID)
            refreshStorageWarning()
        }
        if !unconfirmed { translate(entry, recordID: displayedRecordID) }
        return text
    }

    private func translate(_ entry: CaptionEntry, recordID: UUID?) {
        guard let recordID, let request = store.beginTranslation(entry, in: recordID, fromHistory: false) else { return }
        let profile = self.profile ?? TranslationProfiles.shared.current
        let destination = CaptionTranslation.destinationID
        let previous = context(before: entry.id, destination: destination)
        translationDestinations[entry.id] = destination
        let began = uptime
        let authorization = translationAuthorization
        translationTasks[entry.id] = Task { @MainActor [weak self, store] in
            defer {
                store.cancelTranslation(request)
                self?.translationTasks.removeValue(forKey: entry.id)
            }
            var translated = entry
            do {
                translated.translation = try await CaptionTranslation.run(
                    text: entry.original, direction: entry.direction, profile: profile,
                    context: previous, destinationID: destination, authorization: authorization
                )
                try Task.checkCancellation()
                translated.translationMilliseconds = Int((ProcessInfo.processInfo.systemUptime - began) * 1000)
                translated.translationFailed = false
            } catch {
                guard !Task.isCancelled else { return }
                translated.translationFailed = true
                if self?.displayedRecordID == recordID {
                    self?.notice = "部分译文未生成，原文已保留：\(error.localizedDescription)"
                }
            }
            self?.updateTranslation(translated, request: request)
        }
    }

    func retryTranslation(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].translationFailed else { return }
        guard let displayedRecordID, !store.isTranslating(id, in: displayedRecordID) else { return }
        entries[index].translationFailed = false
        translate(entries[index], recordID: displayedRecordID)
    }

    private func refreshStorageWarning() {
        guard savingAutomatically, let displayedRecordID else { return }
        let error = store.storageErrors[displayedRecordID]
        guard error != storageWarning else { return }
        if let error { errorMessage = error }
        else if errorMessage == storageWarning { errorMessage = nil }
        storageWarning = error
    }

    func updateTranslation(_ entry: CaptionEntry, request: CaptionRecordStore.TranslationRequest) {
        guard store.finishTranslation(request, with: entry), request.recordID == displayedRecordID else { return }
        if let index = entries.lastIndex(where: { $0.id == entry.id }) { entries[index] = entry }
        refreshStorageWarning()
    }
}
