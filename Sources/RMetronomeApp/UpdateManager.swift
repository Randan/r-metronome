import AppKit
import Foundation
import Observation
import os
import RMetronomeUpdates

enum UpdateFrequency: String, CaseIterable {
    case never
    case daily
    case weekly
    case monthly

    var interval: TimeInterval? {
        switch self {
        case .never:
            nil
        case .daily:
            24 * 3600
        case .weekly:
            7 * 24 * 3600
        case .monthly:
            30 * 24 * 3600
        }
    }

    @MainActor
    var title: String {
        switch self {
        case .never:
            L.updateNever
        case .daily:
            L.updateDaily
        case .weekly:
            L.updateWeekly
        case .monthly:
            L.updateMonthly
        }
    }
}

enum UpdateError: Error, Equatable {
    case notBundled
    case unreachable(String)
    case badFeed(String)
    case needsNewerSystem(String)
    case badSignature
    case badImage(String)
    case cannotInstall(String)

    @MainActor
    var message: String {
        switch self {
        case .notBundled:
            L.updateNotBundled
        case let .unreachable(why):
            L.updateUnreachable(why)
        case let .badFeed(why):
            L.updateBadFeed(why)
        case let .needsNewerSystem(version):
            L.updateNeedsNewerSystem(version)
        case .badSignature:
            L.updateBadSignature
        case let .badImage(why):
            L.updateBadImage(why)
        case let .cannotInstall(why):
            L.updateCannotInstall(why)
        }
    }
}

/// Finds a newer version on the release server and installs it.
///
/// The server is just a folder of files and is not trusted: every disk image
/// carries an Ed25519 signature made with a key that never leaves the author's
/// Mac, and only an image that verifies against the public key below, and
/// really contains the promised newer version, is ever installed.
@MainActor
@Observable
final class UpdateManager {
    enum Status: Equatable {
        case idle
        case checking
        case upToDate
        case available(Appcast)
        case installing
        case failed(UpdateError)
    }

    static let defaultFeed = "https://r5orr.taildb852b.ts.net/metronome/appcast.json"
    /// Ed25519 public key of the release signing key (see scripts/update_key.sh).
    static let publicKey = "bJ6IEFEZyBMJMw4vSRwzs3L/kN8fYGbtZ4NdSLipsl4="

    private static let frequencyKey = "updateFrequency"
    private static let lastCheckKey = "lastUpdateCheck"
    private static let feedKey = "updateFeedURL"
    private static let logger = Logger(subsystem: "com.randan.r-metronome", category: "updates")

    private(set) var status: Status = .idle
    private(set) var lastCheck: Date?
    var frequency: UpdateFrequency {
        didSet { defaults.set(frequency.rawValue, forKey: Self.frequencyKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var automaticTask: Task<Void, Never>?
    @ObservationIgnored private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 300
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        frequency = defaults.string(forKey: Self.frequencyKey).flatMap(UpdateFrequency.init(rawValue:)) ?? .daily
        lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date
    }

    /// Only a real .app bundle can replace itself; `swift run` cannot.
    static var isBundled: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    var availableUpdate: Appcast? {
        if case let .available(cast) = status { return cast }
        return nil
    }

    var isBusy: Bool {
        status == .checking || status == .installing
    }

    /// `defaults write com.randan.r-metronome updateFeedURL <url>` points the app
    /// at another server (for testing). The signature check applies all the same.
    var feedURL: URL? {
        URL(string: defaults.string(forKey: Self.feedKey) ?? Self.defaultFeed)
    }

    // MARK: Checking

    /// Automatic checks follow the user's choice (never / daily / weekly / monthly).
    /// A check is due when the last successful one is older than the interval;
    /// the loop only wakes up every few hours to ask, and the first look is
    /// shortly after launch. A quiet check only records what it finds: the
    /// settings screen offers the update.
    /// `--update-now` checks and installs at once, without asking (to test updates).
    func startAutomaticChecks(arguments: [String] = CommandLine.arguments) {
        guard Self.isBundled, automaticTask == nil else { return }
        Self.cleanUp()

        if arguments.contains("--update-now") {
            automaticTask = Task { [weak self] in
                await self?.check()
                await self?.install()
            }
            return
        }

        automaticTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            while !Task.isCancelled {
                await self?.checkIfDue()
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
    }

    /// Whether an automatic check is due now.
    func isCheckDue(now: Date = Date()) -> Bool {
        guard let interval = frequency.interval else { return false }
        guard let lastCheck else { return true }
        // A clock set back must not postpone checks for months.
        return lastCheck > now || now.timeIntervalSince(lastCheck) >= interval
    }

    private func checkIfDue() async {
        guard !isBusy, isCheckDue() else { return }
        await check()
    }

    /// Ask the server for the newest version; the outcome lands in `status`.
    func check() async {
        guard !isBusy else { return }
        guard let feed = feedURL else {
            status = .failed(.badFeed("no feed address"))
            return
        }
        status = .checking

        do {
            let (data, response) = try await session.data(from: feed)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.unreachable("HTTP \(http.statusCode)")
            }
            guard let cast = try? Appcast.decode(from: data) else {
                throw UpdateError.badFeed("appcast.json is not readable")
            }
            let now = Date()
            lastCheck = now
            defaults.set(now, forKey: Self.lastCheckKey)
            if ReleaseVersion.isVersion(cast.version, newerThan: AppVersion.marketingVersion) {
                status = .available(cast)
                log("\(cast.version) available (running \(AppVersion.marketingVersion))")
            } else {
                status = .upToDate
                log("up to date (\(AppVersion.marketingVersion))")
            }
        } catch let error as UpdateError {
            status = .failed(error)
            log("check failed: \(error)")
        } catch {
            status = .failed(.unreachable(error.localizedDescription))
            log("check failed: \(error.localizedDescription)")
        }
    }

    // MARK: Installing

    /// Download, verify, swap the app bundle and relaunch. On success the app
    /// quits and the new copy starts; on failure the reason lands in `status`
    /// and the app is left as it was.
    func install() async {
        guard case let .available(cast) = status else { return }
        guard Self.isBundled else {
            status = .failed(.notBundled)
            return
        }
        if let minimum = cast.minimumSystemVersion, !Self.systemIsAtLeast(minimum) {
            status = .failed(.needsNewerSystem(minimum))
            return
        }
        guard let feed = feedURL, let source = URL(string: cast.url, relativeTo: feed)?.absoluteURL else {
            status = .failed(.badFeed("no download address"))
            return
        }

        status = .installing
        log("downloading \(source.absoluteString)")

        do {
            let (file, response) = try await session.download(from: source)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw UpdateError.unreachable("HTTP \(http.statusCode)")
            }
            let bundle = Bundle.main.bundleURL
            let runningVersion = AppVersion.marketingVersion
            let bundleIdentifier = Bundle.main.bundleIdentifier
            let publicKey = Self.publicKey
            try await Task.detached(priority: .utility) {
                try UpdateInstaller.install(
                    downloaded: file,
                    cast: cast,
                    bundle: bundle,
                    runningVersion: runningVersion,
                    bundleIdentifier: bundleIdentifier,
                    publicKey: publicKey
                )
            }.value
            log("\(cast.version) in place, relaunching")
            UpdateInstaller.relaunch(bundle: bundle)
            NSApp.terminate(nil)
        } catch let error as UpdateError {
            status = .failed(error)
            log("install failed: \(error)")
        } catch {
            status = .failed(.cannotInstall(error.localizedDescription))
            log("install failed: \(error.localizedDescription)")
        }
    }

    // MARK: Helpers

    private func log(_ message: String) {
        Self.logger.info("\(message, privacy: .public)")
        if CommandLine.arguments.contains("--update-now") {
            FileHandle.standardError.write(Data("update: \(message)\n".utf8))
        }
    }

    /// Leftovers of an interrupted update: staging copies next to the app and
    /// work folders in the cache (the previous version is kept for a rollback).
    private static func cleanUp() {
        let fm = FileManager.default
        let parent = Bundle.main.bundleURL.deletingLastPathComponent()
        for name in (try? fm.contentsOfDirectory(atPath: parent.path)) ?? [] where name.hasPrefix(".RMetronome-update-") {
            try? fm.removeItem(at: parent.appendingPathComponent(name))
        }
        if let cache = try? UpdateInstaller.cacheFolder() {
            for name in (try? fm.contentsOfDirectory(atPath: cache.path)) ?? [] where name.hasPrefix("update-") {
                try? fm.removeItem(at: cache.appendingPathComponent(name))
            }
        }
    }

    private static func systemIsAtLeast(_ version: String) -> Bool {
        let numbers = version.split(separator: ".").compactMap { Int($0) }
        guard let major = numbers.first else { return true }
        let wanted = OperatingSystemVersion(
            majorVersion: major, minorVersion: numbers.count > 1 ? numbers[1] : 0, patchVersion: numbers.count > 2 ? numbers[2] : 0
        )
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(wanted)
    }
}

/// The file work of an update, off the main thread.
enum UpdateInstaller {
    /// Verifies the downloaded image, mounts it out of sight and swaps the
    /// running bundle for the new one. The previous copy is kept in
    /// `~/Library/Caches/<bundle id>/previous/`.
    static func install(
        downloaded: URL,
        cast: Appcast,
        bundle: URL,
        runningVersion: String,
        bundleIdentifier: String?,
        publicKey: String
    ) throws {
        let fm = FileManager.default
        let parent = bundle.deletingLastPathComponent()
        guard !bundle.path.hasPrefix("/Volumes/"), !bundle.path.contains("/AppTranslocation/"),
              fm.isWritableFile(atPath: parent.path)
        else {
            throw UpdateError.cannotInstall("the app runs from a place it cannot write to; move it to Applications first")
        }

        // 1. The signature, before the image is even mounted.
        let image = try Data(contentsOf: downloaded, options: .mappedIfSafe)
        guard ReleaseSignature.verify(image, signature: cast.signature, publicKey: publicKey) else {
            throw UpdateError.badSignature
        }

        // 2. Mount it out of sight and find the app inside.
        let work = try cacheFolder().appendingPathComponent("update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let dmg = work.appendingPathComponent("RMetronome.dmg")
        try fm.moveItem(at: downloaded, to: dmg)
        let mountPoint = work.appendingPathComponent("volume")
        try fm.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        let attach = run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path])
        guard attach.status == 0 else { throw UpdateError.badImage("hdiutil: \(attach.output.suffix(200))") }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-force"]) }

        let fresh = mountPoint.appendingPathComponent(bundle.lastPathComponent)
        guard let info = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist")) else {
            throw UpdateError.badImage("no \(bundle.lastPathComponent) inside")
        }

        // 3. It must be this app, and really the promised newer version: an old
        //    signed image offered under a new version number goes no further.
        guard info["CFBundleIdentifier"] as? String == bundleIdentifier,
              let version = info["CFBundleShortVersionString"] as? String, version == cast.version,
              ReleaseVersion.isVersion(version, newerThan: runningVersion)
        else {
            throw UpdateError.badImage("it does not contain RMetronome \(cast.version)")
        }

        // 4. Copy next to the running app (same volume), then swap by renaming.
        let staged = parent.appendingPathComponent(".RMetronome-update-\(UUID().uuidString).app")
        do {
            try fm.copyItem(at: fresh, to: staged)
        } catch {
            try? fm.removeItem(at: staged)
            throw UpdateError.cannotInstall(error.localizedDescription)
        }
        let previous = try cacheFolder().appendingPathComponent("previous")
        try? fm.removeItem(at: previous)
        try fm.createDirectory(at: previous, withIntermediateDirectories: true)
        let backup = previous.appendingPathComponent("RMetronome-\(runningVersion).app")
        do {
            try fm.moveItem(at: bundle, to: backup)
        } catch {
            try? fm.removeItem(at: staged)
            throw UpdateError.cannotInstall(error.localizedDescription)
        }
        do {
            try fm.moveItem(at: staged, to: bundle)
        } catch {
            try? fm.moveItem(at: backup, to: bundle)
            try? fm.removeItem(at: staged)
            throw UpdateError.cannotInstall(error.localizedDescription)
        }
    }

    /// Opens the new copy once this process has quit.
    static func relaunch(bundle: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\""
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "rmetronome-relaunch", "\(pid)", bundle.path]
        try? helper.run()
    }

    static func cacheFolder() throws -> URL {
        let base = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.randan.r-metronome")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
