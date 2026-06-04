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
}
