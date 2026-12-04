import Foundation
import RMetronomeUpdates

// Release signing for RMetronome's updates (Ed25519). The private key is never an
// argument and never printed except by `generate`: it comes in on stdin, so the
// scripts can pipe it straight from the Keychain.
//
//   r-metronome-sign generate                              -> line 1: private key, line 2: public key
//   r-metronome-sign public   < private-key                -> public key
//   r-metronome-sign appcast <dmg> <version> <build> <notes> < private-key   -> appcast.json
//   r-metronome-sign verify <dmg> <signature> <public-key> -> exit 0 when the signature is good

let minimumSystemVersion = "14.0"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("r-metronome-sign: \(message)\n".utf8))
    exit(1)
}

func privateKeyFromStdin() -> String {
    let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard ReleaseSignature.publicKey(forPrivateKey: input) != nil else { fail("no valid private key on stdin") }
    return input
}

func read(_ path: String) -> Data {
    guard let data = FileManager.default.contents(atPath: path) else { fail("cannot read \(path)") }
    return data
}

let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case "generate":
    let pair = ReleaseSignature.makeKeyPair()
    print(pair.privateKey)
    print(pair.publicKey)

case "public":
    guard let key = ReleaseSignature.publicKey(forPrivateKey: privateKeyFromStdin()) else { fail("no valid private key on stdin") }
    print(key)

case "appcast":
    guard arguments.count == 5 else { fail("usage: appcast <dmg> <version> <build> <notes>") }
    let privateKey = privateKeyFromStdin()
    let path = arguments[1]
    guard let appcast = Appcast.make(
        image: read(path),
        fileName: URL(fileURLWithPath: path).lastPathComponent,
        version: arguments[2],
        build: arguments[3],
        notes: arguments[4],
        minimumSystemVersion: minimumSystemVersion,
        privateKey: privateKey
    ), let json = try? appcast.jsonData() else { fail("signing failed") }
    print(String(decoding: json, as: UTF8.self))

case "verify":
    guard arguments.count == 4 else { fail("usage: verify <dmg> <signature> <public-key>") }
    exit(ReleaseSignature.verify(read(arguments[1]), signature: arguments[2], publicKey: arguments[3]) ? 0 : 1)

default:
    fail("usage: generate | public | appcast <dmg> <version> <build> <notes> | verify <dmg> <signature> <public-key>")
}
