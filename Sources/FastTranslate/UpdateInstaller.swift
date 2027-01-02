import AppKit
import CryptoKit
import Security

enum UpdateInstallError: Error {
    case missingLocal, destination, signature, launch, rollback
}

struct UpdateInstaller {
    private static let files = FileManager.default
    static let helperMode = "--finish-verified-update"

    static func localPackage(for release: UpdateManifest) -> URL {
        files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FastTranslate/Updates/\(release.tag)/FastTranslate.app", isDirectory: true)
    }

    static func canReplace(_ app: URL) -> Bool {
        guard app.lastPathComponent == "FastTranslate.app", app.pathExtension == "app",
              !app.path.contains("/AppTranslocation/"), !app.path.hasPrefix("/Volumes/"),
              app.standardizedFileURL.path == app.resolvingSymlinksInPath().path else { return false }
        return files.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    private static func run(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateInstallError.signature }
    }

    private struct Identity {
        let digest: Data
        let certificate: Data?
        let qwen: Bool
        let version: String
        let tag: String?

        init(_ app: URL) throws {
            guard !UpdateInstaller.isLink(app) else { throw UpdateInstallError.signature }
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
            var code: SecStaticCode?
            var metadata: CFDictionary?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
                  SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &metadata) == errSecSuccess,
                  let info = metadata as? [String: Any],
                  let hash = info[kSecCodeInfoUnique as String] as? Data,
                  let flags = info[kSecCodeInfoFlags as String] as? NSNumber,
                  let plist = info[kSecCodeInfoPList as String] as? [String: Any],
                  plist["CFBundleIdentifier"] as? String == "com.local.fasttranslate",
                  plist["CFBundleExecutable"] as? String == "FastTranslate",
                  let version = plist["CFBundleShortVersionString"] as? String else {
                throw UpdateInstallError.signature
            }
            self.digest = hash
            self.version = version
            self.tag = plist["FTReleaseTag"] as? String
            let runtime = app.appendingPathComponent("Contents/Resources/QwenRuntime")
            qwen = files.fileExists(atPath: runtime.path)
            if qwen {
                guard !UpdateInstaller.isLink(runtime),
                      files.isExecutableFile(atPath: runtime.appendingPathComponent("bin/python3.13").path),
                      files.fileExists(atPath: runtime.appendingPathComponent("worker.py").path) else {
                    throw UpdateInstallError.signature
                }
            }
            if SecCodeSignatureFlags(rawValue: flags.uint32Value).contains(.adhoc) {
                certificate = nil
            } else {
                guard let leaf = (info[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first else {
                    throw UpdateInstallError.signature
                }
                certificate = SecCertificateCopyData(leaf) as Data
            }
        }
    }

    private static func isLink(_ file: URL) -> Bool {
        (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != false
    }

    // The verified image is mounted read-only. Preserve web quarantine on the copy.
    // 已验签的磁盘映像只读挂载，副本保留网络下载隔离属性。
    private static func copyPublicImage(_ image: URL, to candidate: URL, release: UpdateManifest) throws {
        let attributes = try image.resourceValues(forKeys: [.fileSizeKey, .quarantinePropertiesKey])
        guard attributes.fileSize == release.packages.mac.size else { throw UpdateFailure.mismatch }
        let bytes = try Data(contentsOf: image, options: .mappedIfSafe)
        guard release.packages.mac.matches(bytes: bytes.count, hash: SHA256.hash(data: bytes)) else {
            throw UpdateFailure.mismatch
        }
        let mount = candidate.deletingLastPathComponent().appendingPathComponent("image", isDirectory: true)
        try files.createDirectory(at: mount, withIntermediateDirectories: false)
        try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        defer { try? run("/usr/bin/hdiutil", ["detach", mount.path]) }
        var destination = candidate
        let source = mount.appendingPathComponent("FastTranslate.app", isDirectory: true)
        guard !isLink(source) else { throw UpdateInstallError.signature }
        try files.copyItem(at: source, to: candidate)
        if let quarantine = attributes.quarantineProperties {
            var attributes = URLResourceValues()
            attributes.quarantineProperties = quarantine
            try destination.setResourceValues(attributes)
        }
    }

    static func prepare(app: URL, release: UpdateManifest, publicImage: URL?, local: URL? = nil) throws -> Transaction {
        guard release.isValid, canReplace(app) else { throw UpdateInstallError.destination }
        let old = try Identity(app)
        guard let current = UpdateVersion(old.version, tag: old.tag),
              let next = UpdateVersion(release.version, tag: release.tag), next > current else { throw UpdateFailure.invalid }
        let id = UUID()
        let folder = Transaction.folder(id, app: app)
        try files.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let staged = Transaction.candidate(id, app: app)
        var keep = false
        defer { if !keep { try? files.removeItem(at: folder) } }
        if let publicImage {
            guard old.certificate == nil, !old.qwen else { throw UpdateInstallError.signature }
            try copyPublicImage(publicImage, to: staged, release: release)
        } else {
            guard old.certificate != nil else { throw UpdateInstallError.signature }
            let package = local ?? localPackage(for: release)
            guard files.fileExists(atPath: package.path) else { throw UpdateInstallError.missingLocal }
            guard !isLink(package) else { throw UpdateInstallError.signature }
            try files.copyItem(at: package, to: staged)
        }
        let candidate = try Identity(staged)
        guard candidate.certificate == old.certificate, candidate.qwen == old.qwen,
              candidate.version == release.version, candidate.tag == release.tag else {
            throw UpdateInstallError.signature
        }
        keep = true
        return Transaction(id: id, previous: old.digest, replacement: candidate.digest)
    }

    struct Transaction: Codable {
        let id: UUID
        let previous: Data
        let replacement: Data

        static func folder(_ id: UUID, app: URL) -> URL {
            app.deletingLastPathComponent().appendingPathComponent(".ft-update-\(id.uuidString)", isDirectory: true)
        }

        static func candidate(_ id: UUID, app: URL) -> URL {
            folder(id, app: app).appendingPathComponent("FastTranslate.app", isDirectory: true)
        }

        func discard(app: URL) {
            try? files.removeItem(at: Self.folder(id, app: app))
        }

        // A single filesystem exchange retains the complete original bundle until startup succeeds.
        // 同卷原子交换，确认新版启动完成前始终保留完整原包。
        func activate(app: URL, open: (URL) throws -> Void) throws {
            let staged = Self.candidate(id, app: app)
            guard canReplace(app), !isLink(Self.folder(id, app: app)),
                  try Identity(app).digest == previous, try Identity(staged).digest == replacement else {
                throw UpdateInstallError.signature
            }
            guard renamex_np(app.path, staged.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateInstallError.destination }
            do {
                try open(app)
            } catch {
                guard renamex_np(app.path, staged.path, UInt32(RENAME_SWAP)) == 0 else {
                    throw UpdateInstallError.rollback
                }
                throw UpdateInstallError.launch
            }
            discard(app: app)
        }
    }
}

extension UpdateInstaller {
    // No target path is accepted on the command line. Only the running application can hand off a verified pair.
    // 命令行不接受安装路径，仅允许正在运行的应用交接已验证的新旧应用。
    static func handoff(_ transaction: Transaction) throws {
        guard let executable = Bundle.main.executableURL else { throw UpdateInstallError.destination }
        let task = Process()
        let input = Pipe(), output = Pipe()
        task.executableURL = executable
        task.arguments = [helperMode]
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        try task.run()
        do {
            try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(transaction))
            try input.fileHandleForWriting.close()
            var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 4000) > 0, try output.fileHandleForReading.read(upToCount: 1) == Data([1]) else {
                throw UpdateInstallError.launch
            }
        } catch {
            if task.isRunning { task.terminate() }
            throw error
        }
    }

    static func finishInHelper() -> Int32 {
        let pid = getppid()
        var path = [CChar](repeating: 0, count: 4096)
        guard pid > 1, getuid() == geteuid(), geteuid() != 0,
              proc_pidpath(pid, &path, 4096) > 0,
              String(cString: path) == Bundle.main.executableURL?.path,
              let encoded = try? FileHandle.standardInput.readToEnd(), encoded.count < 1024,
              let pair = try? JSONDecoder().decode(Transaction.self, from: encoded) else { return EXIT_FAILURE }
        let app = Bundle.main.bundleURL
        FileHandle.standardOutput.write(Data([1]))
        for _ in 0..<300 where getppid() == pid { usleep(100_000) }
        guard getppid() != pid else { return EXIT_FAILURE }
        do {
            try pair.activate(app: app) { try reopen($0, result: "installed") }
            return EXIT_SUCCESS
        } catch UpdateInstallError.rollback {
            NSWorkspace.shared.activateFileViewerSelecting([Transaction.candidate(pair.id, app: app)])
        } catch {
            if let old = try? Identity(app), old.digest == pair.previous {
                pair.discard(app: app)
                try? reopen(app, result: "restored")
            }
        }
        return EXIT_FAILURE
    }

    private static func reopen(_ app: URL, result: String) throws {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.environment = ["FASTTRANSLATE_UPDATE_RESULT": result]
        var launched: NSRunningApplication?
        var completed = false
        NSWorkspace.shared.openApplication(at: app, configuration: config) { instance, _ in
            launched = instance
            completed = true
        }
        // Allow macOS to finish any interactive security prompts. Never replace a live application on timeout.
        // 允许 macOS 完成安全确认，等待超时也不替换仍在运行的应用。
        while !completed { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
        guard let launched else { throw UpdateInstallError.launch }
        for _ in 0..<100 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            guard !launched.isTerminated else { throw UpdateInstallError.launch }
            if launched.isFinishedLaunching { break }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        guard !launched.isTerminated else { throw UpdateInstallError.launch }
    }
}
