import Foundation
import CoreServices
import CryptoKit

enum UpdateTransport {
    static let manifestURL = URL(string: "https://translate.maker3dtech.com/updates/v1.json")!
    static let counterURL = URL(string: "https://translate.maker3dtech.com/api/v1/count")!

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let package: Bool
        init(package: Bool) { self.package = package }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard package, let url = request.url, UpdateTransport.allowedAsset(url) else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    static func allowedAsset(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return false }
        return ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
                "gitee.com"].contains(host) || host.hasSuffix(".gitee.com")
    }

    static func configuration(package: Bool) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.httpAdditionalHeaders = ["User-Agent": "FastTranslate", "Accept-Encoding": "identity"]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = package ? 25 : 7
        config.timeoutIntervalForResource = package ? 240 : 10
        return config
    }

    // Stop consuming the response at the signed length even if the server omits Content-Length.
    // 即使服务端不声明长度，也按签名清单中的大小限制返回数据。
    private static func fetch(_ request: URLRequest, max: Int, status: Int,
                              package: Bool = false, consume: (Data) throws -> Void) async throws {
        let session = URLSession(configuration: configuration(package: package), delegate: Redirects(package: package),
                                 delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (body, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == status,
              http.expectedContentLength <= Int64(max) else { throw UpdateFailure.transfer }
        var block = Data()
        var length = 0
        for try await byte in body {
            guard length < max else { throw UpdateFailure.mismatch }
            block.append(byte)
            length += 1
            if block.count == 64 * 1024 {
                try Task.checkCancellation()
                try consume(block)
                block.removeAll(keepingCapacity: true)
            }
        }
        if !block.isEmpty { try consume(block) }
        try Task.checkCancellation()
    }

    static func check() async throws -> Data {
        var data = Data()
        try await fetch(URLRequest(url: manifestURL), max: UpdateManifest.maxEnvelope, status: 200) { data.append($0) }
        return data
    }

    static func countRequest(_ event: UpdateEvent, version: String) throws -> URLRequest {
        var request = URLRequest(url: counterURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["platform": "mac", "event": event.rawValue, "version": version])
        return request
    }

    static func count(_ event: UpdateEvent, version: String) async throws {
        try await fetch(countRequest(event, version: version), max: 0, status: 204) { _ in }
    }

    static func download(_ release: UpdateManifest) async throws -> URL {
        guard release.isValid else { throw UpdateFailure.invalid }
        for url in release.downloads {
            try Task.checkCancellation()
            do { return try await diskImage(url, release) }
            catch UpdateFailure.transfer { continue }
            catch is URLError { continue }
        }
        throw UpdateFailure.transfer
    }

    private static func diskImage(_ origin: URL, _ release: UpdateManifest) async throws -> URL {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var keep = false
        defer { if !keep { try? files.removeItem(at: directory) } }
        var file = directory.appendingPathComponent(release.fileName)
        guard files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw UpdateFailure.transfer
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        let expected = release.packages.mac
        var hash = SHA256()
        var length = 0
        try await fetch(URLRequest(url: origin), max: expected.size, status: 200, package: true) { chunk in
            try handle.write(contentsOf: chunk)
            length += chunk.count
            hash.update(data: chunk)
        }
        try handle.synchronize()
        guard expected.matches(bytes: length, hash: hash.finalize()) else { throw UpdateFailure.mismatch }
        var metadata = URLResourceValues()
        metadata.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
            kLSQuarantineDataURLKey as String: origin,
            kLSQuarantineOriginURLKey as String: release.releasePage
        ]
        try file.setResourceValues(metadata)
        keep = true
        return file
    }
}
