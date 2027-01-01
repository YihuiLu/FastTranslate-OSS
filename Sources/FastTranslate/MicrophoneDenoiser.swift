import Foundation

struct MicrophoneHealth: Equatable, Sendable {
    var rawDBFS: Float = -100
    var outputDBFS: Float = -100
    var gainDB: Float = 0
    var noiseDBFS: Float = -100
    var isClipping = false
    var isQuiet = false
    var isNoisy = false

    var hint: String? {
        if isClipping { return "麦克风输入过大，请稍微远离麦克风" }
        if isNoisy { return "环境底噪较高，请靠近麦克风或远离噪声源" }
        if isQuiet { return "说话声音偏小，请靠近麦克风" }
        return nil
    }
}

// One instance per 16 kHz microphone tap. / 每次启动 16 kHz 麦克风采集时创建独立的降噪器。
final class MicrophoneDenoiser {
    private typealias Bands = SIMD4<Float>
    private static let blockSize = 160
    private let noiseReduction: Bool
    private let autoGain: Bool
    private let healthLock = NSLock()
    private var lastHealth = MicrophoneHealth()
    private var frames = [Bands](repeating: .zero, count: blockSize)
    private var lowPass = SIMD3<Float>.zero
    private var highPassState1: Float = 0
    private var highPassState2: Float = 0
    private var gain = Bands(repeating: 1)
    private var noise = Bands(repeating: 0.000001)
    private var smoothedPower = Bands.zero
    private var minimumPower = Bands(repeating: .greatestFiniteMagnitude)
    private var precedingMinimum = Bands(repeating: .greatestFiniteMagnitude)
    private var precedingRawMinimum: Float = .greatestFiniteMagnitude
    private var voiceFloor: Float?
    private var minimumRawPower: Float = .greatestFiniteMagnitude
    private var rawPower: Float = 0
    private var outputPower: Float = 0
    private var noisePower: Float = 0
    private var observed = 0
    private var speechHold = 0
    private var clipHold = 0
    private var quietHold = 0
    private var noisyWindows = 0
    private var volume: Float = 1
    private var speechEnvelope: Float = 0

    init(noiseReduction: Bool = true, autoGain: Bool = false) {
        self.noiseReduction = noiseReduction
        self.autoGain = autoGain
    }

    // Only the snapshot crosses from the audio tap to the UI. / 音频回调与界面之间只共享快照。
    var health: MicrophoneHealth {
        healthLock.lock()
        defer { healthLock.unlock() }
        return lastHealth
    }

    func process(_ samples: UnsafeMutablePointer<Float>, count: Int) {
        for offset in stride(from: 0, to: count, by: Self.blockSize) {
            let length = min(Self.blockSize, count - offset)
            processBlock(samples + offset, length: length)
        }
        let snapshot = MicrophoneHealth(
            rawDBFS: Self.decibels(rawPower), outputDBFS: Self.decibels(outputPower),
            gainDB: Self.decibels(volume * volume), noiseDBFS: Self.decibels(noisePower),
            isClipping: clipHold > 0, isQuiet: quietHold > 0, isNoisy: noisyWindows >= 3
        )
        healthLock.lock()
        lastHealth = snapshot
        healthLock.unlock()
    }

    private static func decibels(_ power: Float) -> Float {
        10 * log10(max(1e-10, power))
    }

    private func processBlock(_ samples: UnsafeMutablePointer<Float>, length: Int) {
        let fraction = Float(length) / Float(Self.blockSize)
        var bandsPower = Bands.zero
        var rawSum: Float = 0
        clipHold = max(0, clipHold - length)
        for i in 0..<length {
            let sample = samples[i].isFinite ? min(1, max(-1, samples[i])) : 0
            samples[i] = sample
            if abs(sample) >= 0.999 { clipHold = 24_000 }
            rawSum += sample * sample
            let bands = split(sample)
            frames[i] = bands
            bandsPower += bands * bands
        }
        rawPower += (rawSum / Float(length) - rawPower) * (0.10 * fraction)
        let next = nextGain(power: bandsPower / Float(length), length: length)
        let step = (next - gain) / Float(length)
        var peak: Float = 0
        var sum: Float = 0
        for i in 0..<length {
            gain += step
            if noiseReduction { samples[i] = (frames[i] * gain).sum() }
            sum += samples[i] * samples[i]
            peak = max(peak, abs(samples[i]))
        }
        gain = next

        let rms = sqrt(sum / Float(length))
        let nextVolume = autoGain ? adjustedVolume(rms: rms, peak: peak, fraction: fraction) : 1
        let volumeStep = (nextVolume - volume) / Float(length)
        var outputSum: Float = 0
        for i in 0..<length {
            volume += volumeStep
            let sample = min(1, max(-1, samples[i] * volume))
            samples[i] = sample
            outputSum += sample * sample
        }
        volume = nextVolume
        outputPower += (outputSum / Float(length) - outputPower) * (0.10 * fraction)
    }

    private func adjustedVolume(rms: Float, peak: Float, fraction: Float) -> Float {
        // Follow speech, never drive silence towards a target level. Limit peaks before the gain ramp.
        // 只根据语音调节增益，不放大静音。增益渐变前先限制突发峰值。
        let ceiling = 0.95 / max(peak, 0.0001)
        volume = min(volume, ceiling)
        let speed: Float = rms > speechEnvelope ? 0.4 : 0.035
        speechEnvelope += (rms - speechEnvelope) * (speed * fraction)
        let target: Float
        if speechHold > 0 {
            target = min(4, max(0.5, 0.045 / max(0.001, speechEnvelope)))
        } else {
            target = 1
        }
        let rate: Float = target < volume ? 0.25 : 0.10
        return min(ceiling, volume + (target - volume) * (rate * fraction))
    }

    private func split(_ sample: Float) -> Bands {
        // 100 Hz Butterworth high-pass, then complementary bands at 300, 1000 and 3200 Hz.
        // 先用 100 Hz 巴特沃斯高通滤除低频轰鸣，再按 300、1000 和 3200 Hz 拆分互补频带。
        let filtered = 0.9726139 * sample + highPassState1
        highPassState1 = -1.9452278 * sample + 1.9444777 * filtered + highPassState2
        highPassState2 = 0.9726139 * sample - 0.9459779 * filtered
        lowPass += SIMD3<Float>(0.1111, 0.3248, 0.7154) * (filtered - lowPass)
        return Bands(lowPass.x, lowPass.y - lowPass.x, lowPass.z - lowPass.y, filtered - lowPass.z)
    }

    private func nextGain(power: Bands, length: Int) -> Bands {
        let fraction = Float(length) / Float(Self.blockSize)
        smoothedPower += (power - smoothedPower) * (0.24 * fraction)
        observed += length
        if observed > 800 {
            minimumPower = pointwiseMin(minimumPower, smoothedPower)
            minimumRawPower = min(minimumRawPower, rawPower)
        }
        if observed >= 6400 {
            // Keep the preceding 400 ms minimum to avoid treating an entire syllable as room noise.
            // 保留前一个 400 毫秒窗口的最低能量，避免把完整音节误当成环境底噪。
            let lower = pointwiseMin(minimumPower, precedingMinimum)
            let floor = pointwiseMin(lower, Bands(repeating: 0.00035))
            noise = pointwiseMin(noise * 0.3 + floor * 0.7, floor)
            voiceFloor = lower.y + lower.z
            noisePower = min(minimumRawPower, precedingRawMinimum)
            noisyWindows = noisePower > 0.0001 && speechHold == 0 ? noisyWindows + 1 : 0
            precedingMinimum = minimumPower
            precedingRawMinimum = minimumRawPower
            minimumRawPower = .greatestFiniteMagnitude
            minimumPower = Bands(repeating: .greatestFiniteMagnitude)
            observed = 0
        }

        // Preserve quiet syllables and tails for 180 ms when voice bands rise above the floor.
        // 人声频段高于底噪时保留 180 毫秒，减少轻声和尾音损失。
        let voice = smoothedPower.y + smoothedPower.z
        let background = voiceFloor ?? (observed > 800 ? minimumPower.y + minimumPower.z : 1)
        speechHold = max(0, speechHold - length)
        quietHold = max(0, quietHold - length)
        if voice > max(0.000002, background * 2.5) {
            speechHold = 2880
            quietHold = rawPower < 0.000064 ? 24_000 : 0
        }
        let ratio = noise / (power + 1e-10)
        let minimum: Float = speechHold > 0 ? 0.55 : 0.16
        let subtraction: Float = speechHold > 0 ? 0.8 : 1.65
        let target = pointwiseMax(Bands(repeating: minimum), 1 - subtraction * ratio)
        let speed = Bands(repeating: 0.13 * fraction).replacing(with: 1, where: target .> gain)
        return gain + (target - gain) * speed
    }
}
