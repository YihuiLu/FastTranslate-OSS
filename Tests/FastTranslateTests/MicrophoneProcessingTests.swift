import XCTest
@testable import FastTranslate

final class MicrophoneProcessingTests: XCTestCase {
    private func process(_ signal: [Float], with processor: MicrophoneDenoiser) -> [Float] {
        var result = signal
        result.withUnsafeMutableBufferPointer { buffer in
            for index in stride(from: 0, to: buffer.count, by: 1_365) {
                processor.process(buffer.baseAddress! + index, count: min(1_365, buffer.count - index))
            }
        }
        return result
    }

    private func rms(_ samples: ArraySlice<Float>) -> Float {
        sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
    }

    private var quietSyllables: [Float] {
        (0..<32_000).map { i in
            let phase = Float(i) * 2 * Float.pi / 16_000
            return 0.007 * sin(700 * phase) * (0.55 + 0.45 * sin(5 * phase))
        }
    }

    func testGainLiftsQuietSyllablesAndLimitsSuddenPeaks() {
        let processor = MicrophoneDenoiser(autoGain: true)
        let signal = [Float](repeating: 0, count: 16_000) + quietSyllables
        let amplified = process(signal, with: processor)
        let unamplified = process(signal, with: MicrophoneDenoiser(autoGain: false))
        XCTAssertGreaterThan(rms(amplified.suffix(16_000)), 0.01)
        XCTAssertGreaterThan(rms(amplified.suffix(16_000)), rms(unamplified.suffix(16_000)) * 2)
        XCTAssertTrue(processor.health.isQuiet)
        XCTAssertGreaterThan(processor.health.gainDB, 6)
        XCTAssertLessThan(processor.health.gainDB, 12.1)
        let peaks = process([1, -1, 0.95, -0.95], with: processor)
        XCTAssertLessThanOrEqual(peaks.map(abs).max() ?? 1, 0.951)
        XCTAssertTrue(processor.health.isClipping)
        XCTAssertNotNil(processor.health.hint)
        _ = process([Float](repeating: 0, count: 48_000), with: processor)
        XCTAssertFalse(processor.health.isClipping)
        XCTAssertFalse(processor.health.isQuiet)
        XCTAssertNil(processor.health.hint)
        XCTAssertEqual(processor.health.gainDB, 0, accuracy: 0.01)
    }

    func testShortSpeechBetweenQuietSectionsSurvivesPendingAudioCheck() {
        let quiet = [Float](repeating: 0, count: 12_000)
        let syllable = [Float](repeating: 0.012, count: 8_800)
        let audio = quiet + syllable + quiet
        XCTAssertLessThan(rms(audio[...]), 0.01)
        XCTAssertTrue(CaptionSpeech.isAudible(audio, threshold: 0.01))
        XCTAssertFalse(CaptionSpeech.isAudible(quiet, threshold: 0.01))
        XCTAssertFalse(CaptionSpeech.isAudible([1], threshold: 0.01))
    }

    func testSteadyNoiseIsDetectedButNotBoosted() {
        let signal: [Float] = (0..<48_000).map { i in
            let phase = Float(i) * 2 * Float.pi / 16_000
            return 0.025 * sin(60 * phase) + 0.01 * sin(120 * phase)
        }
        let processor = MicrophoneDenoiser(autoGain: true)
        let output = process(signal, with: processor)
        XCTAssertTrue(processor.health.isNoisy)
        XCTAssertEqual(processor.health.gainDB, 0, accuracy: 0.01)
        XCTAssertGreaterThan(processor.health.noiseDBFS, -40)
        XCTAssertLessThan(processor.health.outputDBFS, processor.health.rawDBFS - 10)
        XCTAssertLessThan(rms(output.prefix(6_400)), rms(signal.prefix(6_400)))
    }

    func testDenoisingPreservesWeakTailWithoutGain() {
        var seed: UInt32 = 131
        let signal: [Float] = (0..<38_400).map { index in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let phase = Float(index) * 2 * Float.pi / 16_000
            let hum = 0.01 * sin(60 * phase) + 0.004 * sin(120 * phase)
            let hiss = (Float(seed) / Float(UInt32.max) - 0.5) * 0.0175
            let level: Float = index < 32_000 ? 0 : index < 36_000 ? 0.05 : 0.003
            return hum + hiss + level * sin(1_200 * phase)
        }
        // Measure only the weak tone, so extra background noise cannot make the test pass.
        // 仅测量微弱尾音所在频率的幅度，避免额外背景噪声干扰判断。
        func amplitude(_ samples: [Float]) -> Float {
            var sine: Float = 0
            var cosine: Float = 0
            let region = 36_300..<38_200
            for index in region {
                let phase = Float(index) * 2 * Float.pi / 16_000
                sine += samples[index] * sin(1_200 * phase)
                cosine += samples[index] * cos(1_200 * phase)
            }
            return 2 * hypot(sine, cosine) / Float(region.count)
        }
        let result = process(signal, with: MicrophoneDenoiser(autoGain: false))
        XCTAssertGreaterThan(amplitude(result), 0.65 * amplitude(signal))
    }

    func testDisablingBothEffectsLeavesLevelAndSamplesIntact() {
        let processor = MicrophoneDenoiser(noiseReduction: false, autoGain: false)
        let signal = quietSyllables
        XCTAssertEqual(process(signal, with: processor), signal)
        XCTAssertEqual(processor.health.rawDBFS, processor.health.outputDBFS)
        XCTAssertEqual(processor.health.gainDB, 0)
    }
}
