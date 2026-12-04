import CryptoKit
import Foundation

/// What the release server says is the newest version (`appcast.json`).
public struct Appcast: Codable, Equatable, Sendable {
    public var version: String
    public var build: String?
    /// The disk image: absolute, or relative to the appcast's own address.
    public var url: String
    public var size: Int?
    public var sha256: String?
    /// Ed25519 signature of the disk image's bytes, base64.
    public var signature: String
    public var notes: String?
    public var minimumSystemVersion: String?
    public var published: String?

    public init(
        version: String,
        build: String? = nil,
        url: String,
        size: Int? = nil,
        sha256: String? = nil,
        signature: String,
        notes: String? = nil,
        minimumSystemVersion: String? = nil,
        published: String? = nil
    ) {
        self.version = version
        self.build = build
        self.url = url
        self.size = size
        self.sha256 = sha256
        self.signature = signature
        self.notes = notes
        self.minimumSystemVersion = minimumSystemVersion
        self.published = published
    }

    /// Signs `image` and describes it. The image is referenced by `fileName`,
    /// which the app resolves against the appcast's own address.
    public static func make(
        image: Data,
        fileName: String,
        version: String,
        build: String,
        notes: String,
        minimumSystemVersion: String,
        privateKey: String,
        now: Date = Date()
    ) -> Appcast? {
        guard let signature = ReleaseSignature.sign(image, privateKey: privateKey) else { return nil }
        return Appcast(
            version: version,
            build: build,
            url: fileName,
            size: image.count,
            sha256: SHA256.hash(data: image).map { String(format: "%02x", $0) }.joined(),
            signature: signature,
            notes: notes,
            minimumSystemVersion: minimumSystemVersion,
            published: ISO8601DateFormatter().string(from: now)
        )
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> Appcast {
        try JSONDecoder().decode(Appcast.self, from: data)
    }
}

public enum ReleaseVersion {
    /// "0.1.10" is newer than "0.1.9"; anything unparsable is not newer.
    /// A current version that cannot be parsed (a "dev" build) takes any release.
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let new = parts(candidate) else { return false }
        guard let old = parts(current) else { return true }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0
            let b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func parts(_ text: String) -> [Int]? {
        let numbers = text.split(separator: ".").map { Int($0) }
        return numbers.isEmpty || numbers.contains(nil) ? nil : numbers.compactMap { $0 }
    }
}

/// Ed25519 keys and signatures, all as base64 text.
public enum ReleaseSignature {
    public static func makeKeyPair() -> (privateKey: String, publicKey: String) {
        let key = Curve25519.Signing.PrivateKey()
        return (key.rawRepresentation.base64EncodedString(), key.publicKey.rawRepresentation.base64EncodedString())
    }

    public static func publicKey(forPrivateKey privateKey: String) -> String? {
        signingKey(privateKey)?.publicKey.rawRepresentation.base64EncodedString()
    }

    public static func sign(_ data: Data, privateKey: String) -> String? {
        guard let key = signingKey(privateKey), let signature = try? key.signature(for: data) else { return nil }
        return signature.base64EncodedString()
    }

    public static func verify(_ data: Data, signature: String, publicKey: String) -> Bool {
        guard let keyData = Data(base64Encoded: publicKey),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let signatureData = Data(base64Encoded: signature)
        else { return false }
        return key.isValidSignature(signatureData, for: data)
    }

    private static func signingKey(_ privateKey: String) -> Curve25519.Signing.PrivateKey? {
        guard let raw = Data(base64Encoded: privateKey.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    }
}
