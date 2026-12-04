import Foundation

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case english
    case ukrainian
    case french

    var id: String { rawValue }

    var localeIdentifier: String {
        switch self {
        case .system:
            Self.systemLocaleIdentifier
        case .english:
            "en"
        case .ukrainian:
            "uk"
        case .french:
            "fr"
        }
    }

    var locale: Locale {
        Locale(identifier: localeIdentifier)
    }

    @MainActor
    var title: String {
        switch self {
        case .system:
            L.systemDefault
        case .english:
            L.english
        case .ukrainian:
            L.ukrainian
        case .french:
            L.french
        }
    }

    private static var systemLocaleIdentifier: String {
        let languageCode = Locale.autoupdatingCurrent.language.languageCode?.identifier
        guard let languageCode, supportedLocaleIdentifiers.contains(languageCode) else {
            return "en"
        }
        return languageCode
    }

    static let supportedLocaleIdentifiers = ["en", "uk", "fr"]
}

@MainActor
enum L {
    private static var selectedLanguage: AppLanguage = .system

    static func use(_ language: AppLanguage) {
        self.selectedLanguage = language
    }

    static var locale: Locale {
        selectedLanguage.locale
    }

    static func text(_ key: String, _ arguments: CVarArg...) -> String {
        let format = bundle.localizedString(forKey: key, value: key, table: nil)
        return String(format: format, locale: locale, arguments: arguments)
    }

    private static var bundle: Bundle {
        let identifier = selectedLanguage.localeIdentifier
        guard
            let path = Bundle.module.path(forResource: identifier, ofType: "lproj"),
            let bundle = Bundle(path: path)
        else {
            return Bundle.module
        }
        return bundle
    }

    static var appName: String { text("RMetronome") }
    static var playing: String { text("Playing") }
    static var stopped: String { text("Stopped") }
    static func practiceBPM(_ bpm: Int) -> String { text("Practice %d BPM", bpm) }
    static var bpm: String { text("BPM") }
    static var tempo: String { text("Tempo") }
    static var pendulum: String { text("Pendulum") }
    static var swing: String { text("Swing") }
    static var blink: String { text("Blink") }
    static var clock: String { text("Clock") }
    static var pattern: String { text("Pattern") }
    static var meter: String { text("Meter") }
    static var grouping: String { text("Grouping") }
    static var grid: String { text("Grid") }
    static var subdivision: String { text("Subdivision") }
    static var none: String { text("None") }
    static var eighths: String { text("Eighths") }
    static var triplets: String { text("Triplets") }
    static var sixteenths: String { text("Sixteenths") }
    static var practice: String { text("Practice") }
    static var muteEveryOtherMeasure: String { text("Mute every other measure") }
    static var ramp: String { text("Ramp") }
    static var step: String { text("Step") }
    static var every: String { text("Every") }
    static var max: String { text("Max") }
    static var polyrhythm: String { text("Polyrhythm") }
    static var beatsOverMeasureTitle: String { text("Beats over measure") }
    static func beatsOverMeasure(_ beats: Int, _ measure: Int) -> String { text("%d over %d", beats, measure) }
    static var mixer: String { text("Mixer") }
    static var accent: String { text("Accent") }
    static var normal: String { text("Normal") }
    static var output: String { text("Output") }
    static var device: String { text("Device") }
    static var systemDefault: String { text("System Default") }
    static var channels: String { text("Channels") }
    static var autoCompensate: String { text("Auto compensate") }
    static var latency: String { text("Latency") }
    static var refreshDevices: String { text("Refresh Devices") }
    static var stop: String { text("Stop") }
    static var play: String { text("Play") }
    static var tap: String { text("Tap") }
    static var reset: String { text("Reset") }
    static var settings: String { text("Settings") }
    static var sections: String { text("Sections") }
    static var language: String { text("Language") }
    static var theme: String { text("Theme") }
    static var saveSettings: String { text("Save Current Settings") }
    static var resetToFactorySettings: String { text("Reset to Factory Settings") }
    static var lightTheme: String { text("Light") }
    static var darkTheme: String { text("Dark") }
    static var english: String { text("English") }
    static var ukrainian: String { text("Ukrainian") }
    static var french: String { text("French") }
    static var groupingPlaceholder: String { text("3+2+2") }
    static var patternPlaceholder: String { text("A n n x") }
    static var systemDefaultOutput: String { text("System default output") }
    static var latencyUnknown: String { text("latency unknown") }
    static var wireless: String { text("wireless") }
    static var ready: String { text("Ready") }
    static var settingsSaved: String { text("Settings saved") }
    static var factorySettingsRestored: String { text("Factory settings restored") }
    static var tapAgain: String { text("Tap again") }
    static var deviceQueryFailed: String { text("Device query failed") }
    static func playingBPM(_ bpm: Int) -> String { text("Playing %d BPM", bpm) }
    static func audioError(_ message: String) -> String { text("Audio error: %@", message) }
    static func patternError(_ message: String) -> String { text("Pattern error: %@", message) }
    static func reportedMilliseconds(_ milliseconds: Int) -> String { text("%d ms reported", milliseconds) }
    static func transportLatencySummary(_ transport: String, _ reported: String) -> String { text("%@, %@", transport, reported) }
    static func deviceNameWithChannels(_ name: String, channels: Int) -> String { text("%@ (%d ch)", name, channels) }
    static func appVersion(_ version: String, _ build: String) -> String { text("Version %@ (%@)", version, build) }
    static var playlists: String { text("Playlists") }
    static var newPlaylist: String { text("New Playlist") }
    static var playlistNamePlaceholder: String { text("Playlist name") }
    static var songNamePlaceholder: String { text("Song name") }
    static var run: String { text("Run") }
    static var duplicate: String { text("Duplicate") }
    static var rename: String { text("Rename") }
    static var delete: String { text("Delete") }
    static var addSong: String { text("Add Current Settings") }
    static var updateFromCurrentSettings: String { text("Update from Current Settings") }
    static func songsCount(_ count: Int) -> String { text("%d songs", count) }
    static var noPlaylists: String { text("No playlists yet") }
    static var noSongs: String { text("No songs yet") }
    static var exitPlaylist: String { text("Exit Playlist") }
    static var cancel: String { text("Cancel") }
    static var save: String { text("Save") }
    static func duplicatedName(_ name: String) -> String { text("%@ copy", name) }
    static var updates: String { text("Updates") }
    static var autoCheck: String { text("Auto check") }
    static var updateNever: String { text("Never") }
    static var updateDaily: String { text("Daily") }
    static var updateWeekly: String { text("Weekly") }
    static var updateMonthly: String { text("Monthly") }
    static var checkForUpdates: String { text("Check for Updates") }
    static var installAndRestart: String { text("Install and Restart") }
    static var checkingForUpdates: String { text("Checking…") }
    static var upToDate: String { text("You have the latest version") }
    static func updateAvailable(_ version: String) -> String { text("Version %@ is available", version) }
    static var installingUpdate: String { text("Installing the update…") }
    static var updateNotBundled: String { text("Updates work only in the packaged app") }
    static func updateUnreachable(_ why: String) -> String { text("The update server did not answer (%@). Try again later.", why) }
    static func updateBadFeed(_ why: String) -> String { text("The update server sent something unexpected (%@).", why) }
    static func updateNeedsNewerSystem(_ version: String) -> String { text("The new version needs macOS %@ or later.", version) }
    static var updateBadSignature: String { text("The downloaded update is not signed by the author. Nothing was installed.") }
    static func updateBadImage(_ why: String) -> String { text("The downloaded update could not be opened (%@). Nothing was installed.", why) }
    static func updateCannotInstall(_ why: String) -> String { text("The update could not be put in place (%@). The app was left as it was.", why) }
    static var phases: String { text("Phases") }
    static var usePhaseProgram: String { text("Use phase program") }
    static var phasesHint: String { text("Phases play once in order, then playback stops. They override tempo, meter and pattern.") }
    static var addPhase: String { text("Add Phase") }
    static var noPhases: String { text("No phases yet") }
    static func phaseNumber(_ number: Int) -> String { text("Phase %d", number) }
    static var phaseBeats: String { text("Beats") }
    static var bars: String { text("Bars") }
    static var phaseStart: String { text("Start") }
    static var phaseEnd: String { text("End") }
    static var linear: String { text("Linear") }
    static var moveUp: String { text("Move Up") }
    static var moveDown: String { text("Move Down") }
    static func phaseProgress(_ phase: Int, _ phases: Int, _ bar: Int, _ bars: Int) -> String { text("Phase %d of %d, bar %d of %d", phase, phases, bar, bars) }
    static func programSummary(_ bars: Int, _ duration: String) -> String { text("%d bars, %@", bars, duration) }
    static var programFinished: String { text("Program finished") }
    static var rampInactiveWithPhases: String { text("Ramp is inactive while the phase program is on") }
    static var importExport: String { text("Import/Export") }
    static var exportLength: String { text("Length") }
    static var seconds: String { text("Seconds") }
    static var roundedUpToBars: String { text("Rounded up to whole bars") }
    static var limitedByProgram: String { text("Limited by the phase program") }
    static var exportWAV: String { text("Export WAV…") }
    static var exportMIDI: String { text("Export MIDI…") }
    static var importMIDI: String { text("Import MIDI…") }
    static var dropMIDIHint: String { text("Drop a .mid file here to import its tempo and meter") }
    static func savedFile(_ name: String) -> String { text("Saved %@", name) }
    static func exportFailed(_ why: String) -> String { text("Export failed: %@", why) }
    static func importedSingle(_ bpm: Int, _ beats: Int, _ unit: Int) -> String { text("Imported %d BPM, %d/%d", bpm, beats, unit) }
    static func importedPhases(_ count: Int) -> String { text("Imported %d phases", count) }
    static func importFailed(_ why: String) -> String { text("Import failed: %@", why) }
    static var midiNotAFile: String { text("This is not a MIDI file") }
    static var midiTruncated: String { text("The MIDI file is cut off") }
    static var midiSMPTE: String { text("SMPTE timing is not supported") }
    static func midiUnsupportedSignature(_ denominator: Int) -> String { text("Time signature with 1/%d is not supported", denominator) }
    static var midiNoBars: String { text("The MIDI file has no bars") }
    static var midiNoTempo: String { text("No tempo in the file, 120 BPM assumed") }
    static func midiBPMClamped(_ original: Int, _ applied: Int) -> String { text("Tempo %d BPM is out of range, using %d", original, applied) }
    static func midiMovedToBarLines(_ count: Int) -> String { text("%d changes were moved to the nearest bar line", count) }
    static func midiTooManyChanges(_ count: Int) -> String { text("Too many tempo changes (%d), only the first tempo was used", count) }
    static func wholeProgramExport(_ bars: Int, _ duration: String) -> String { text("The whole program will be exported: %d bars, %@", bars, duration) }
    static func importSingleTitle(_ bpm: Int, _ beats: Int, _ unit: Int) -> String { text("The file has one tempo: %d BPM, %d/%d", bpm, beats, unit) }
    static var importSingleQuestion: String { text("Add it as a new phase, or just set the tempo and meter?") }
    static var addAsPhase: String { text("Add as Phase") }
    static var setTempoAndMeter: String { text("Set Tempo and Meter") }
    static var importTempoUsedWithoutPhases: String { text("Phases are on, so this tempo is used only after you turn them off") }
}
