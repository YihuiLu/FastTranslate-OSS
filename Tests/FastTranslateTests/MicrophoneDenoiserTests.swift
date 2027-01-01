import XCTest
@testable import FastTranslate

final class MicrophoneDenoiserTests: XCTestCase {
    private func filtered(_ samples: [Float], chunkSize: Int = 1365) -> [Float] {
        let filter = MicrophoneDenoiser()
        var output = samples
        output.withUnsafeMutableBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: chunkSize) {
                filter.process(buffer.baseAddress! + start, count: min(chunkSize, buffer.count - start))
            }
        }
        return output
    }

    private func rms(_ samples: ArraySlice<Float>) -> Float {
        sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count))
    }

    func testSteadyHumAndNoiseFallWithoutMutingOnset() {
        var seed: UInt32 = 131
        let samples: [Float] = (0..<36_000).map { index in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let phase = Float(index) * 2 * Float.pi / 16_000
            let hum = 0.02 * sin(60 * phase) + 0.008 * sin(120 * phase)
            let hiss = (Float(seed) / Float(UInt32.max) - 0.5) * 0.035
            let onset: Float = index < 32_000 ? 0 : 0.06 * sin(700 * phase)
            return hum + hiss + onset
        }
        let output = filtered(samples)
        let pause = 16_000..<32_000
        XCTAssertLessThan(rms(output[pause]), rms(samples[pause]) * 0.3)
        XCTAssertGreaterThan(rms(output[32_000..<32_800]), 0.03)
    }

    func testSilenceAndMalformedInputDoNotPoisonFollowingSamples() {
        let silence = [Float](repeating: 0, count: 8_001)
        XCTAssertEqual(filtered(silence), silence)
        let output = filtered([.nan, .infinity, -.infinity, 2, -2] + silence + [0.25], chunkSize: 161)
        XCTAssertTrue(output.allSatisfy { $0.isFinite && abs($0) <= 1 })
        XCTAssertGreaterThan(output.last ?? 0, 0.1)
    }
}
