import AVFoundation
import Foundation

@main
struct FilterSpeech {
    enum Failure: Error {
        case arguments, invalidManifest, invalidClip
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4, ["denoised", "denoised-only"].contains(args[3]) else { throw Failure.arguments }
        let autoGain = args[3] == "denoised"
        let manifest = URL(fileURLWithPath: args[1])
        let input = manifest.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        let output = URL(fileURLWithPath: args[2], isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        guard input.path != output.path,
              var clips = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as? [[String: Any]]
        else { throw Failure.invalidManifest }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for index in clips.indices {
            guard let name = clips[index]["file"] as? String, name.hasSuffix(".wav"),
                  !name.contains("/"), !name.contains("\\") else { throw Failure.invalidManifest }
            let file = input.appendingPathComponent(name).resolvingSymlinksInPath()
            guard file.deletingLastPathComponent().path == input.path else { throw Failure.invalidManifest }
            let target = output.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: target.path) { throw Failure.invalidClip }
            try filter(file, target, autoGain: autoGain)
            clips[index]["noiseReduction"] = true
            clips[index]["autoGain"] = autoGain
        }
        let data = try JSONSerialization.data(withJSONObject: clips, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("manifest.json"), options: .withoutOverwriting)
        print("Processed \(clips.count) clips, autoGain=\(autoGain)")
    }

    private static func filter(_ input: URL, _ output: URL, autoGain: Bool) throws {
        let file = try AVAudioFile(forReading: input)
        let format = file.processingFormat
        guard format.channelCount == 1, format.sampleRate == 16_000,
              file.length > 0, file.length <= 480_000,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
        else { throw Failure.invalidClip }
        try file.read(into: buffer)
        guard let samples = buffer.floatChannelData?[0] else { throw Failure.invalidClip }

        // Approximate a 4096-frame, 48 kHz tap after conversion to 16 kHz. Reset the filter for every clip.
        // 近似 48 kHz 的 4096 帧采样转换为 16 kHz 后的块长，每段独立初始化。
        let processor = MicrophoneDenoiser(noiseReduction: true, autoGain: autoGain)
        let count = Int(buffer.frameLength)
        for start in stride(from: 0, to: count, by: 1365) {
            processor.process(samples + start, count: min(1365, count - start))
        }

        let destination = try AVAudioFile(forWriting: output, settings: file.fileFormat.settings)
        try destination.write(from: buffer)
    }
}
