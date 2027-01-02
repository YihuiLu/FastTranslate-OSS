import AppKit
import whisper

if CommandLine.arguments.dropFirst().elementsEqual([UpdateInstaller.helperMode]) {
    exit(UpdateInstaller.finishInHelper())
}

// Exercise the linked framework without opening windows, preferences or the Keychain.
// 通过已链接框架检查运行环境，不打开窗口、偏好设置或钥匙串。
if CommandLine.arguments.dropFirst().elementsEqual(["--version"]) {
    guard let library = whisper_version() else { exit(EXIT_FAILURE) }
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
    print("FastTranslate \(version) (whisper.cpp \(String(cString: library)))")
    exit(EXIT_SUCCESS)
}

if CommandLine.arguments.count == 2, CommandLine.arguments[1] == "--store-bailian-key" {
    guard isatty(STDIN_FILENO) == 0 else { exit(EXIT_FAILURE) }
    do {
        try BailianCredential.save(readLine() ?? "")
        exit(EXIT_SUCCESS)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(EXIT_FAILURE)
    }
}

if (3...4).contains(CommandLine.arguments.count), CommandLine.arguments[1] == "--whisper-metal-worker" {
    let language = CommandLine.arguments.count == 4 ? CommandLine.arguments[3] : "auto"
    guard language == "auto" || whisper_lang_id(language) >= 0 else { exit(EXIT_FAILURE) }
    exit(MetalWhisperWorker.run(modelPath: CommandLine.arguments[2], language: language))
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
