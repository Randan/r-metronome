import XCTest
@testable import RMetronomeUpdates

final class ReleaseFeedTests: XCTestCase {
    func testNumericVersionComparison() {
        XCTAssertTrue(ReleaseVersion.isVersion("0.1.28", newerThan: "0.1.27"))
        XCTAssertTrue(ReleaseVersion.isVersion("0.1.10", newerThan: "0.1.9"))
        XCTAssertTrue(ReleaseVersion.isVersion("1.0.0", newerThan: "0.9.99"))
        XCTAssertFalse(ReleaseVersion.isVersion("0.1.27", newerThan: "0.1.27"))
        XCTAssertFalse(ReleaseVersion.isVersion("0.1.26", newerThan: "0.1.27"))
    }

    func testMissingPartsCountAsZero() {
        XCTAssertFalse(ReleaseVersion.isVersion("1.0", newerThan: "1.0.0"))
        XCTAssertFalse(ReleaseVersion.isVersion("1.0.0", newerThan: "1.0"))
        XCTAssertTrue(ReleaseVersion.isVersion("1.0.1", newerThan: "1.0"))
    }

    func testUnparsableVersions() {
        XCTAssertFalse(ReleaseVersion.isVersion("latest", newerThan: "0.1.27"))
        XCTAssertFalse(ReleaseVersion.isVersion("", newerThan: "0.1.27"))
        XCTAssertTrue(ReleaseVersion.isVersion("0.1.1", newerThan: "dev"))
    }

    func testSignatureRoundTrip() throws {
        let pair = ReleaseSignature.makeKeyPair()
        let image = Data("a disk image".utf8)
        let signature = try XCTUnwrap(ReleaseSignature.sign(image, privateKey: pair.privateKey))

        XCTAssertEqual(ReleaseSignature.publicKey(forPrivateKey: pair.privateKey), pair.publicKey)
        XCTAssertTrue(ReleaseSignature.verify(image, signature: signature, publicKey: pair.publicKey))
    }

    func testTamperedImageIsRejected() throws {
        let pair = ReleaseSignature.makeKeyPair()
        let signature = try XCTUnwrap(ReleaseSignature.sign(Data("original".utf8), privateKey: pair.privateKey))

        XCTAssertFalse(ReleaseSignature.verify(Data("tampered".utf8), signature: signature, publicKey: pair.publicKey))
    }

    func testOtherKeyIsRejected() throws {
        let author = ReleaseSignature.makeKeyPair()
        let stranger = ReleaseSignature.makeKeyPair()
        let image = Data("a disk image".utf8)
        let signature = try XCTUnwrap(ReleaseSignature.sign(image, privateKey: stranger.privateKey))

        XCTAssertFalse(ReleaseSignature.verify(image, signature: signature, publicKey: author.publicKey))
    }

    func testGarbageIsRejectedWithoutCrashing() {
        let pair = ReleaseSignature.makeKeyPair()
        let image = Data("a disk image".utf8)

        XCTAssertFalse(ReleaseSignature.verify(image, signature: "not base64!", publicKey: pair.publicKey))
        XCTAssertFalse(ReleaseSignature.verify(image, signature: "AAAA", publicKey: pair.publicKey))
        XCTAssertFalse(ReleaseSignature.verify(image, signature: "AAAA", publicKey: "garbage"))
        XCTAssertNil(ReleaseSignature.sign(image, privateKey: "garbage"))
        XCTAssertNil(ReleaseSignature.publicKey(forPrivateKey: "garbage"))
    }

    func testAppcastIsSignedAndSurvivesJSON() throws {
        let pair = ReleaseSignature.makeKeyPair()
        let image = Data("a disk image".utf8)
        let appcast = try XCTUnwrap(Appcast.make(
            image: image,
            fileName: "RMetronome-0.1.28.dmg",
            version: "0.1.28",
            build: "28",
            notes: "Playlists",
            minimumSystemVersion: "14.0",
            privateKey: pair.privateKey,
            now: Date(timeIntervalSince1970: 0)
        ))

        XCTAssertEqual(appcast.url, "RMetronome-0.1.28.dmg")
        XCTAssertEqual(appcast.size, image.count)
        XCTAssertEqual(appcast.published, "1970-01-01T00:00:00Z")
        XCTAssertTrue(ReleaseSignature.verify(image, signature: appcast.signature, publicKey: pair.publicKey))

        let decoded = try Appcast.decode(from: appcast.jsonData())
        XCTAssertEqual(decoded, appcast)
    }

    func testAppcastJSONUsesThePrettyFormatThePublishScriptGreps() throws {
        let pair = ReleaseSignature.makeKeyPair()
        let appcast = try XCTUnwrap(Appcast.make(
            image: Data("x".utf8), fileName: "RMetronome-0.1.28.dmg", version: "0.1.28", build: "28",
            notes: "n", minimumSystemVersion: "14.0", privateKey: pair.privateKey
        ))
        let json = String(decoding: try appcast.jsonData(), as: UTF8.self)

        XCTAssertTrue(json.contains("\"version\" : \"0.1.28\""))
    }

    func testAppcastWithoutOptionalFieldsStillDecodes() throws {
        let json = #"{"version":"0.1.28","url":"a.dmg","signature":"AAAA"}"#
        let appcast = try Appcast.decode(from: Data(json.utf8))

        XCTAssertEqual(appcast.version, "0.1.28")
        XCTAssertNil(appcast.minimumSystemVersion)
    }
}
