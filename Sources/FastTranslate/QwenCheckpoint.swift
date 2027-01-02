import CryptoKit
import Foundation

enum QwenCheckpoint {
    struct File: Sendable {
        let name: String
        let size: Int64
        let sha256: String

        var url: URL { QwenCheckpoint.source.appendingPathComponent(name) }

        func verify(_ url: URL) throws {
            guard QwenCheckpoint.fileSize(at: url) == size else { throw LocalModelError.incompleteDownload }
            let stream = try FileHandle(forReadingFrom: url)
            defer { try? stream.close() }
            var hash = SHA256()
            while let chunk = try stream.read(upToCount: 1_048_576), !chunk.isEmpty {
                try Task.checkCancellation()
                hash.update(data: chunk)
            }
            let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard actual == sha256 else { throw LocalModelError.incompleteDownload }
        }
    }

    static let name = "Qwen3-ASR-0.6B-4bit"
    private static let source = URL(string: "https://huggingface.co/mlx-community/Qwen3-ASR-0.6B-4bit/resolve/313d850181767edf09f00a9c289becca70e58cd0")!
    static let files = [
        File(name: "chat_template.json", size: 1_161, sha256: "75a8cfca24f00de72d796fbfed6858fc9614ef3dabd8696684cc3bc03a9c58ff"),
        File(name: "config.json", size: 7_187, sha256: "923618cf5ca452fda0253a6be5c1a17f94a2e4851d3b98beb45848565587bd72"),
        File(name: "generation_config.json", size: 142, sha256: "1da527824d81e07118facff437e03f2e24a23311e3bdeb2368973fe77e5f275c"),
        File(name: "merges.txt", size: 1_671_853, sha256: "8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5"),
        File(name: "model.safetensors", size: 708_236_945, sha256: "70c7e67e588062adce4f10796e47ad42ead51c6671eda61a0987eae38ca95ddf"),
        File(name: "model.safetensors.index.json", size: 71_814, sha256: "e3bb80ef0fd42a5be07b04e90c97d60460bbde8af3531e0bfe9100a61404d81a"),
        File(name: "preprocessor_config.json", size: 330, sha256: "45e120a4eda2c20c5d7f2ea9354e63536bf35e27aa573fb7cdf78017b378770d"),
        File(name: "tokenizer_config.json", size: 12_487, sha256: "4942d005604266809309cabc9f4e9cb89ce855d59b14681fdc0e1cc62ea26c4c"),
        File(name: "vocab.json", size: 2_776_833, sha256: "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910"),
    ]

    static var isSupported: Bool {
        #if arch(arm64)
        if #available(macOS 26.2, *) {
            return runtime != nil
        }
        #endif
        return false
    }

    static func isInstalled(at url: URL) -> Bool {
        files.allSatisfy { fileSize(at: url.appendingPathComponent($0.name)) == $0.size }
    }

    static func launch(at checkpoint: URL, language: String?) throws -> LocalRecognitionWorkerClient {
        guard isSupported, let runtime else { throw LocalModelError.runtimeUnavailable }
        guard isInstalled(at: checkpoint) else { throw LocalModelError.incompleteDownload }
        return try LocalRecognitionWorkerClient(
            executable: runtime.executable,
            arguments: ["-I", "-B", "-u", runtime.worker.path, checkpoint.path] + (language.map { [$0] } ?? []),
            environment: [
                "PATH": "/usr/bin:/bin",
                "HF_HUB_OFFLINE": "1",
                "TRANSFORMERS_OFFLINE": "1",
                "TOKENIZERS_PARALLELISM": "false"
            ]
        )
    }

    private static var runtime: (executable: URL, worker: URL)? {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("QwenRuntime") else { return nil }
        let executable = directory.appendingPathComponent("bin/python3.13")
        let worker = directory.appendingPathComponent("worker.py")
        guard FileManager.default.isExecutableFile(atPath: executable.path),
              FileManager.default.fileExists(atPath: worker.path) else { return nil }
        return (executable, worker)
    }

    private static func fileSize(at url: URL) -> Int64? {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return Int64(size)
    }
}
