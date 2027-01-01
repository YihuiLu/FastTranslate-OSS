import AVFoundation
import ScreenCaptureKit
import CoreAudio
import IOKit
import IOKit.pwr_mgt
import OSLog

struct MicrophoneDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let transport: UInt32

    static func lidClosed() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, kAppleClamshellStateKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }

    static func lidWarning(mode: CaptionAudioMode, selected: Self?, rawDBFS: Float? = nil,
                           readLid: () -> Bool? = MicrophoneDevice.lidClosed) -> String? {
        guard mode.usesMicrophone, selected?.transport == kAudioDeviceTransportTypeBuiltIn,
              rawDBFS.map({ $0 <= -90 }) ?? true, readLid() == true else { return nil }
        return "合盖时内置麦克风可能无声。打开屏幕、选外接麦克风或改用视频与媒体"
    }

    static func preferredUID(in devices: [Self], configured: String) -> String {
        if devices.contains(where: { $0.id == configured }) { return configured }
        if let builtIn = devices.first(where: { $0.transport == kAudioDeviceTransportTypeBuiltIn }) {
            return builtIn.id
        }
        return devices.first {
            $0.transport != kAudioDeviceTransportTypeContinuityCaptureWired &&
            $0.transport != kAudioDeviceTransportTypeContinuityCaptureWireless
        }?.id ?? ""
    }
}

enum CaptionAudioMode: String, CaseIterable, Identifiable, Codable {
    case faceToFace = "面对面交流"
    case onlineMeeting = "在线会议"
    case systemAudio = "视频与媒体"

    var usesMicrophone: Bool { self != .systemAudio }
    var usesSystemAudio: Bool { self != .faceToFace }

    var symbol: String {
        switch self {
        case .faceToFace: return "person.2"
        case .onlineMeeting: return "video"
        case .systemAudio: return "speaker.wave.2"
        }
    }

    var sources: String {
        switch self {
        case .faceToFace: return "只听麦克风"
        case .onlineMeeting: return "麦克风和电脑声音"
        case .systemAudio: return "只听电脑声音"
        }
    }

    var id: String { rawValue }
}

enum AudioCaptureError: LocalizedError {
    case microphoneDenied
    case microphoneSelectionFailed
    case noDisplay
    case systemAudioUnavailable

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: return "没有麦克风权限，请在系统设置 › 隐私与安全性 › 麦克风中允许 FastTranslate"
        case .microphoneSelectionFailed: return "无法使用所选麦克风，请重新选择输入设备"
        case .noDisplay: return "没有找到可采集系统声音的设备"
        case .systemAudioUnavailable: return "无法采集系统声音，请在系统设置中允许屏幕与系统音频录制"
        }
    }
}

final class AudioRingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float]
    private var writeIndex = 0
    private var count = 0

    init(capacity: Int = 16000 * 45) {
        samples = Array(repeating: 0, count: capacity)
    }

    func append(_ source: UnsafePointer<Float>, count sourceCount: Int) {
        guard sourceCount > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        for index in 0..<sourceCount {
            samples[writeIndex] = source[index]
            writeIndex = (writeIndex + 1) % samples.count
        }
        count = min(count + sourceCount, samples.count)
    }

    func snapshot(lastSeconds: Double = 8) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return lockedSnapshot(lastSeconds: lastSeconds)
    }

    func drain(maxSeconds: Double, overlapSeconds: Double = 0) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        let length = min(count, Int(maxSeconds * 16_000))
        let result = lockedSamples(start: (writeIndex - count + samples.count) % samples.count, length: length)
        let overlap = min(result.count, Int(overlapSeconds * 16_000))
        count -= result.count - overlap
        return result
    }

    func trim(lastSeconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        count = min(count, Int(lastSeconds * 16_000))
    }

    private func lockedSnapshot(lastSeconds: Double) -> [Float] {
        let length = min(count, Int(lastSeconds * 16_000))
        return lockedSamples(start: (writeIndex - length + samples.count) % samples.count, length: length)
    }

    private func lockedSamples(start: Int, length: Int) -> [Float] {
        guard length > 0 else { return [] }
        if start + length <= samples.count {
            return Array(samples[start..<(start + length)])
        }
        return Array(samples[start..<samples.count]) + Array(samples[0..<(start + length - samples.count)])
    }

    func clear() {
        lock.lock()
        writeIndex = 0
        count = 0
        lock.unlock()
    }
}

@MainActor
final class LiveAudioCapture {
    private lazy var engine = AVAudioEngine()
    private var microphoneBuffer = AudioRingBuffer()
    private var microphoneProcessor: MicrophoneDenoiser?
    private(set) var inputDevice: MicrophoneDevice?
    var microphoneHealth: MicrophoneHealth { microphoneProcessor?.health ?? MicrophoneHealth() }

    private var systemBuffer = AudioRingBuffer()
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var stream: SCStream?
    private var streamOutput: SystemAudioOutput?
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "AudioCapture")
    private var mode: CaptionAudioMode = .faceToFace
    private(set) var isRunning = false
    var onSystemAudioInterrupted: (() -> Void)?

    static func availableMicrophones() -> [MicrophoneDevice] {
        devices().map { MicrophoneDevice(id: $0.uniqueID, name: $0.localizedName, transport: UInt32(bitPattern: $0.transportType)) }
    }

    private static func devices() -> [AVCaptureDevice] {
        if #available(macOS 14.0, *) {
            return AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .external],
                mediaType: .audio,
                position: .unspecified
            ).devices
        }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInMicrophone, .externalUnknown],
            mediaType: .audio,
            position: .unspecified
        ).devices
    }

    func start(mode: CaptionAudioMode) async throws {
        guard !isRunning else { return }
        self.mode = mode
        if mode.usesMicrophone {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw AudioCaptureError.microphoneDenied }
        }
        if mode.usesSystemAudio {
            // Delayed callbacks from an older stream must not enter a new session.
            // 上次采集延迟抵达的回调不能进入新会话。
            systemBuffer = AudioRingBuffer()
            do {
                try await startSystemAudio()
            } catch {
                logger.error("System audio start failed: \(error.localizedDescription)")
                throw AudioCaptureError.systemAudioUnavailable
            }
        }
        do {
            if mode.usesMicrophone { try startMicrophone() }
            isRunning = true
        } catch {
            await stopSystemAudio()
            throw error
        }
    }

    func stop(clearBuffers: Bool = true) async {
        if microphoneProcessor != nil {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            microphoneProcessor = nil
            inputDevice = nil
        }
        await stopSystemAudio()
        isRunning = false
        if clearBuffers { resetBuffers() }
    }

    func resetBuffers() {
        microphoneBuffer.clear()
        systemBuffer.clear()
    }

    func snapshot(lastSeconds: Double = 8) -> (samples: [Float], level: Float) {
        let microphone = mode.usesMicrophone ? microphoneBuffer.snapshot(lastSeconds: lastSeconds) : []
        let system = mode.usesSystemAudio ? systemBuffer.snapshot(lastSeconds: lastSeconds) : []
        return mix(microphone: microphone, system: system)
    }

    func drain(maxSeconds: Double, overlapSeconds: Double = 0) -> (samples: [Float], level: Float) {
        let microphone = mode.usesMicrophone ? microphoneBuffer.drain(maxSeconds: maxSeconds, overlapSeconds: overlapSeconds) : []
        let system = mode.usesSystemAudio
            ? systemBuffer.drain(maxSeconds: maxSeconds, overlapSeconds: overlapSeconds)
            : []
        return mix(microphone: microphone, system: system)
    }

    func trim(lastSeconds: Double) {
        microphoneBuffer.trim(lastSeconds: lastSeconds)
        if mode.usesSystemAudio {
            systemBuffer.trim(lastSeconds: lastSeconds)
        }
    }

    func sourceLevels(lastSeconds: Double = 0.8) -> (microphone: Float, system: Float) {
        let microphone = mode.usesMicrophone ? Self.rms(microphoneBuffer.snapshot(lastSeconds: lastSeconds)) : 0
        let system = mode.usesSystemAudio ? Self.rms(systemBuffer.snapshot(lastSeconds: lastSeconds)) : 0
        return (microphone, system)
    }

    private func mix(microphone: [Float], system: [Float]) -> (samples: [Float], level: Float) {
        guard !microphone.isEmpty else { return (system, Self.rms(system)) }
        guard !system.isEmpty else { return (microphone, Self.rms(microphone)) }
        let length = max(microphone.count, system.count)
        var mixed = Array(repeating: Float(0), count: length)
        let microphoneOffset = length - microphone.count
        let systemOffset = length - system.count
        for index in 0..<length {
            let mic = index >= microphoneOffset ? microphone[index - microphoneOffset] : 0
            let remote = index >= systemOffset ? system[index - systemOffset] : 0
            mixed[index] = (mic + remote) * 0.5
        }
        return (mixed, Self.rms(mixed))
    }

    private func startMicrophone() throws {
        let input = engine.inputNode
        let devices = Self.availableMicrophones()
        let uid = MicrophoneDevice.preferredUID(in: devices, configured: Config.captionMicrophoneUID)
        let requestedID = try selectMicrophone(for: input, uid: uid)
        let inputFormat = input.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw AudioCaptureError.microphoneDenied
        }
        microphoneBuffer = AudioRingBuffer()
        let buffer = microphoneBuffer
        let target = outputFormat
        let processor = MicrophoneDenoiser(
            noiseReduction: Config.captionNoiseReduction,
            autoGain: UserDefaults.standard.object(forKey: "captionAutoGain") as? Bool ?? true
        )
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { pcmBuffer, _ in
            Self.convert(pcmBuffer, using: converter, targetFormat: target) { pointer, count in
                processor.process(pointer, count: count)
                buffer.append(pointer, count: count)
            }
        }
        do {
            engine.prepare()
            try engine.start()
            // Confirm the hardware route after startup before accepting microphone samples.
            // 音频引擎启动后核对硬件输入，避免错误设备的声音进入会话。
            var actualID = AudioDeviceID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            guard let unit = input.audioUnit,
                  AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                       kAudioUnitScope_Global, 0, &actualID, &size) == noErr,
                  actualID == requestedID else { throw AudioCaptureError.microphoneSelectionFailed }
            microphoneProcessor = processor
            inputDevice = devices.first { $0.id == uid }
            logger.info("Confirmed microphone device ID: \(actualID, privacy: .public)")
        } catch {
            input.removeTap(onBus: 0)
            engine.stop()
            buffer.clear()
            throw error
        }
    }

    private func selectMicrophone(for input: AVAudioInputNode, uid: String) throws -> AudioDeviceID {
        guard !uid.isEmpty else { throw AudioCaptureError.microphoneSelectionFailed }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        let systemObject = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &dataSize) == noErr else {
            throw AudioCaptureError.microphoneSelectionFailed
        }
        var deviceIDs = [AudioDeviceID](repeating: 0, count: Int(dataSize) / MemoryLayout<AudioDeviceID>.stride)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
            throw AudioCaptureError.microphoneSelectionFailed
        }
        var selectedID: AudioDeviceID?
        for deviceID in deviceIDs {
            var uidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var value: Unmanaged<CFString>?
            var valueSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let status = withUnsafeMutablePointer(to: &value) { pointer in
                AudioObjectGetPropertyData(deviceID, &uidAddress, 0, nil, &valueSize, pointer)
            }
            if status == noErr, let deviceUID = value?.takeRetainedValue(), deviceUID as String == uid {
                selectedID = deviceID
                break
            }
        }
        guard var deviceID = selectedID, let audioUnit = input.audioUnit else {
            throw AudioCaptureError.microphoneSelectionFailed
        }
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &deviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        guard status == noErr else { throw AudioCaptureError.microphoneSelectionFailed }
        return deviceID
    }

    private func startSystemAudio() async throws {
        if !CGPreflightScreenCaptureAccess() {
            logger.warning("Screen and system audio permission is not granted; requesting access")
            guard CGRequestScreenCaptureAccess() else { throw AudioCaptureError.systemAudioUnavailable }
        }
        logger.info("Screen and system audio permission preflight passed")
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw AudioCaptureError.noDisplay }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = 16000
        configuration.channelCount = 1
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        configuration.showsCursor = false

        let output = SystemAudioOutput(format: outputFormat, buffer: systemBuffer) { [weak self, weak systemBuffer] in
            guard let self, self.systemBuffer === systemBuffer, self.stream != nil else { return }
            self.onSystemAudioInterrupted?()
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
        try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: DispatchQueue(label: "FastTranslate.SystemAudio"))
        try await stream.startCapture()
        streamOutput = output
        self.stream = stream
    }

    private func stopSystemAudio() async {
        let active = stream
        stream = nil
        try? await active?.stopCapture()
        streamOutput = nil
    }

    private static func convert(_ input: AVAudioPCMBuffer, using converter: AVAudioConverter, targetFormat: AVAudioFormat, append: (UnsafeMutablePointer<Float>, Int) -> Void) {
        let ratio = targetFormat.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 64
        guard capacity > 0,
              let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
        var consumed = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        guard conversionError == nil, output.frameLength > 0,
              let channel = output.floatChannelData?[0] else { return }
        append(channel, Int(output.frameLength))
    }

    private static func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let stride = max(1, samples.count / 16000)
        var total: Float = 0
        var count = 0
        for index in Swift.stride(from: 0, to: samples.count, by: stride) {
            total += samples[index] * samples[index]
            count += 1
        }
        return sqrt(total / Float(max(1, count)))
    }
}

private final class SystemAudioOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    let format: AVAudioFormat
    let buffer: AudioRingBuffer
    private let logger = Logger(subsystem: "com.local.fasttranslate", category: "SystemAudio")
    private var receivedBuffers = 0

    private let onInterrupted: @MainActor () -> Void

    init(format: AVAudioFormat, buffer: AudioRingBuffer, onInterrupted: @escaping @MainActor () -> Void) {
        self.onInterrupted = onInterrupted
        self.format = format
        self.buffer = buffer
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        logger.error("System audio stream stopped: \(error.localizedDescription)")
        Task { @MainActor [onInterrupted] in onInterrupted() }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        if receivedBuffers == 0 { logger.info("Received first system audio sample buffer") }
        receivedBuffers += 1
        guard sampleBuffer.isValid,
              let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let sourceFormat = AVAudioFormat(streamDescription: streamDescription) else {
            logger.error("Invalid system audio format")
            return
        }
        let frameCount = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frameCount > 0, let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount) else {
            logger.error("Cannot allocate system audio input buffer")
            return
        }
        input.frameLength = frameCount
        var blockBuffer: CMBlockBuffer?
        let bufferCount = sourceFormat.isInterleaved ? 1 : Int(sourceFormat.channelCount)
        let bufferListSize = MemoryLayout<AudioBufferList>.size + max(0, bufferCount - 1) * MemoryLayout<AudioBuffer>.size
        let rawBufferList = UnsafeMutableRawPointer.allocate(byteCount: bufferListSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawBufferList.deallocate() }
        rawBufferList.initializeMemory(as: UInt8.self, repeating: 0, count: bufferListSize)
        let audioBufferList = rawBufferList.assumingMemoryBound(to: AudioBufferList.self)
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: audioBufferList,
            bufferListSize: bufferListSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else {
            logger.error("System audio copy failed with status \(status)")
            return
        }
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        let destinationBuffers = UnsafeMutableAudioBufferListPointer(input.mutableAudioBufferList)
        for index in 0..<min(sourceBuffers.count, destinationBuffers.count) {
            guard let source = sourceBuffers[index].mData, let destination = destinationBuffers[index].mData else { continue }
            let byteCount = min(Int(sourceBuffers[index].mDataByteSize), Int(destinationBuffers[index].mDataByteSize))
            memcpy(destination, source, byteCount)
            destinationBuffers[index].mDataByteSize = UInt32(byteCount)
        }
        guard let converter = AVAudioConverter(from: sourceFormat, to: format) else {
            logger.error("Cannot create system audio converter")
            return
        }
        convert(input, converter: converter)
    }

    private func convert(_ input: AVAudioPCMBuffer, converter: AVAudioConverter) {
        let ratio = format.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return input
        }
        if let error {
            logger.error("System audio conversion failed: \(error.localizedDescription)")
            return
        }
        guard output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }
        if receivedBuffers == 1 { logger.info("Converted first system audio buffer: \(output.frameLength) frames") }
        buffer.append(channel, count: Int(output.frameLength))
    }
}
