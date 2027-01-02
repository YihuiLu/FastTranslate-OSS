import Foundation
import Security
import CryptoKit

struct UpdateVersion: Comparable {
    private let parts: [Int]

    private let beta: Int?

    init?(_ value: String, tag: String? = nil) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == value else { return nil }
        parts = numbers
        if let tag, tag != "v\(value)" {
            let prefix = "v\(value)-beta."
            guard tag.hasPrefix(prefix),
                  let number = Int(tag.dropFirst(prefix.count)), (1...999_999_999).contains(number),
                  tag == prefix + String(number) else { return nil }
            beta = number
        } else {
            beta = nil
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.parts != rhs.parts { return lhs.parts.lexicographicallyPrecedes(rhs.parts) }
        return (lhs.beta ?? .max) < (rhs.beta ?? .max)
    }
}

enum UpdateFailure: Error { case invalid, transfer, mismatch }

struct UpdateManifest: Decodable {
    private struct Envelope: Decodable {
        let payload: String
        let signature: String
    }

    struct Package: Decodable {
        let size: Int
        let sha256: String

        func matches(bytes: Int, hash: SHA256.Digest) -> Bool {
            bytes == size && hash.map { String(format: "%02x", $0) }.joined() == sha256.lowercased()
        }
    }

    struct Packages: Decodable { let mac: Package }
    let schema: Int
    let version: String
    let tag: String
    let packages: Packages
    var notes: String? = nil

    static let maxEnvelope = 64 * 1024
    static let maxPackage = 200 * 1024 * 1024
    private static let publicKey = "MIIBigKCAYEA+VpKqlQ+1p1M4gRfNWmHrtBUBERsLaPoISY7j6R+3xluZ3OgOeOBkNYJNyYH9rQ6mP4b9robCs6ei6Ta1xE81CGBEy+i1qmrXjVMhl9v88MVb8AsX+1DqQuoI+47RProjE3BkIQnP4Zb2IzAJHrfJ6+fDX9iokFa5PAuRXCt4EdS9cS62jI7ejMyYWkYTP5X25cZTdYfBTSoT21SwkCRCUBZ8yTMtqJScRZ4cF0+Xm3662xZl7/IDMVOtfTABEK6DLHbBmGqr8TKq6JxomnLEvEfJt8VXGbR47OAavPbdC5OYgOGPBIKVPZh1i2G4LgxBA9aTRpToXJwvzVoqodZeshisqlTFMPKdSBSXi+obP2ZWAZ23D/2OOZFIx5Jp9aiCnnsEtQgbXe9bXriVUwHFZCcj45/jzQ8Ysu3/ZmCsZJZ9Jc2k5ei3mLpxw/4OB65/zcFJgrKaY3h/aGxnCC2ip9CbPX59kXIzFv9IuU9DSsJTSbEHcH/umO2VTIm7I65AgMBAAE="

    // Verify the exact decoded bytes before parsing, including all whitespace.
    // 验签覆盖解码后的全部原始字节（含空白），通过后才解析清单。
    static func newer(_ data: Data, than installed: String, installedTag: String? = nil) throws -> Self? {
        guard data.count <= maxEnvelope, let current = UpdateVersion(installed, tag: installedTag) else { throw UpdateFailure.invalid }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        guard let der = Data(base64Encoded: publicKey),
              let key = SecKeyCreateWithData(der as CFData, attributes, nil),
              let payload = Data(base64Encoded: envelope.payload), payload.base64EncodedString() == envelope.payload,
              let signature = Data(base64Encoded: envelope.signature), signature.base64EncodedString() == envelope.signature,
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, payload as CFData, signature as CFData, nil),
              String(data: payload, encoding: .utf8) != nil else { throw UpdateFailure.invalid }
        let manifest = try JSONDecoder().decode(Self.self, from: payload)
        guard manifest.isValid, let next = UpdateVersion(manifest.version, tag: manifest.tag) else { throw UpdateFailure.invalid }
        return next > current ? manifest : nil
    }

    var isValid: Bool {
        guard schema == 1, UpdateVersion(version, tag: tag) != nil, (notes?.count ?? 0) <= 800,
              (1...Self.maxPackage).contains(packages.mac.size),
              packages.mac.sha256.wholeMatch(of: #/[A-Fa-f0-9]{64}/#) != nil else { return false }
        return true
    }

    var fileName: String { "FastTranslate-macOS-\(version)-arm64.dmg" }
    var releasePage: URL { URL(string: "https://github.com/YihuiLu/FastTranslate-OSS/releases/tag/\(tag)")! }
    var downloads: [URL] {
        ["github.com/YihuiLu", "gitee.com/yifeilu"].map {
            URL(string: "https://\($0)/FastTranslate-OSS/releases/download/\(tag)/\(fileName)")!
        }
    }

    // Public images are ad hoc signed. Preserve a locally signed build and its optional Qwen runtime.
    // 公开磁盘映像使用临时签名，保留本机签名版及可选的 Qwen 运行时。
    static var acceptsPublicDMG: Bool {
        #if arch(arm64)
        if Bundle.main.url(forResource: "QwenRuntime", withExtension: nil) != nil { return false }
        var code: SecStaticCode?
        var metadata: CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &metadata) == errSecSuccess,
              let flags = (metadata as? [String: Any])?[kSecCodeInfoFlags as String] as? NSNumber else { return false }
        return SecCodeSignatureFlags(rawValue: flags.uint32Value).contains(.adhoc)
        #else
        return false
        #endif
    }
}
