import Foundation
import Observation
import RMetronomeCore

@Observable
@MainActor
final class MetronomeViewModel: ObservableObject {
    var bpm: Double = 120
    var beatsPerMeasure: Int = 4
    var beatUnit: Int = 4
    var groupingText = ""
    var patternText = ""
    var subdivision: Subdivision = .none
    var muteEveryOtherMeasure = false
    var tempoRampEnabled = false
    var rampStep: Double = 5
    var rampEveryMeasures: Int = 4
    var rampMaximumBPM: Double = 180
    var polyrhythmEnabled = false
    var polyrhythmBPM: Double = 180
    var polyrhythmBeats: Int = 3
    var accentGain: Double = 1.0
    var normalGain: Double = 0.8
    var subdivisionGain: Double = 0.6
    var polyrhythmGain: Double = 0.7
    var accentSound: MetronomeSound = .beep
    var normalSound: MetronomeSound = .click
    var subdivisionSound: MetronomeSound = .clave
    var polyrhythmSound: MetronomeSound = .cowbell
    var outputDevices: [AudioOutputDevice] = []
    var selectedOutputDeviceID: UInt32?
    var selectedChannelPair = ChannelPair.stereoMain
    var pendulumMode: PendulumMode = .swing
    var automaticLatencyCompensation = true
    var manualLatencyCompensationMilliseconds: Double = 0
    var isPlaying = false
    var status = ""
    var showPendulumSection = true
    var showPatternSection = true
    var showPracticeSection = true
    var showMixerSection = true
    var showOutputSection = true
    var selectedTheme: AppTheme = .system {
        didSet {
            saveSettings()
        }
    }
    var selectedLanguage: AppLanguage = .system {
        didSet {
            L.use(selectedLanguage)
            refreshLocalizedStatus()
            objectWillChange.send()
            saveSettings()
        }
    }

    var currentLocale: Locale {
        selectedLanguage.locale
    }

    private let transport = MetronomeTransport()
    private var tapTimes: [Date] = []
    private let settingsKey = "r-metronome.settings.v1"
    private let savedSettingsKey = "r-metronome.saved-settings.v1"

    private static let factorySettings = AppSettings(
        bpm: 120,
        beatsPerMeasure: 4,
        beatUnit: 4,
        groupingText: "",
        patternText: "",
        subdivision: .none,
        muteEveryOtherMeasure: false,
        tempoRampEnabled: false,
        rampStep: 5,
        rampEveryMeasures: 4,
        rampMaximumBPM: 180,
        polyrhythmEnabled: false,
        polyrhythmBPM: 180,
        polyrhythmBeats: 3,
        accentGain: 1.0,
        normalGain: 0.8,
        subdivisionGain: 0.6,
        polyrhythmGain: 0.7,
        accentSound: .beep,
        normalSound: .click,
        subdivisionSound: .clave,
        polyrhythmSound: .cowbell,
        selectedOutputDeviceID: nil,
        selectedChannelPair: .stereoMain,
        pendulumMode: .swing,
        automaticLatencyCompensation: true,
        manualLatencyCompensationMilliseconds: 0,
        selectedLanguage: .system,
        selectedTheme: .system,
        showPendulumSection: true,
        showPatternSection: true,
        showPracticeSection: true,
        showMixerSection: true,
        showOutputSection: true
    )

    init() {
        loadSettings()
        L.use(selectedLanguage)
        status = L.ready
    }

    deinit {
        transport.stop()
    }

    func togglePlayback() {
        if isPlaying {
            stop()
        } else {
            start()
        }
    }

    func start() {
        stop()

        do {
            saveSettings()
            try transport.start(state: try makeState(isPlaying: true))
            isPlaying = true
            status = L.playingBPM(Int(bpm))
        } catch {
            isPlaying = false
            status = L.audioError(error.localizedDescription)
        }
    }

    func stop() {
        transport.stop()
        isPlaying = false
        status = L.stopped
    }

    func applyChangedTiming() {
        saveSettings()
        guard isPlaying else { return }
        do {
            transport.update(state: try makeState(isPlaying: true))
            status = L.playingBPM(Int(bpm))
        } catch {
            status = L.patternError(error.localizedDescription)
        }
    }

    func applyDisplayChange() {
        saveSettings()
    }

    func refreshSystemLanguageIfNeeded() {
        guard selectedLanguage == .system else { return }
        L.use(.system)
        refreshLocalizedStatus()
        objectWillChange.send()
    }

    func applyGroupingText() {
        if let grouping = try? RMetronomeCore.Pattern.parseGrouping(groupingText), !grouping.isEmpty {
            beatsPerMeasure = grouping.reduce(0, +)
            patternText = ""
        }
        applyChangedTiming()
    }

    func applyPatternText() {
        if let pattern = try? RMetronomeCore.Pattern.parseBeatGrid(patternText) {
            beatsPerMeasure = pattern.beats.count
            groupingText = ""
        }
        applyChangedTiming()
    }

    func applyPreset(_ preset: MetronomePreset) {
        switch preset {
        case .fourFour:
            beatsPerMeasure = 4
            beatUnit = 4
            groupingText = ""
            patternText = ""
        case .sixEight:
            beatsPerMeasure = 6
            beatUnit = 8
            groupingText = "3+3"
            patternText = ""
        case .sevenEight:
            beatsPerMeasure = 7
            beatUnit = 8
            groupingText = "3+2+2"
            patternText = ""
        case .clave:
            beatsPerMeasure = 8
            beatUnit = 8
            groupingText = ""
            patternText = "A x n x n x A x"
        }
        applyChangedTiming()
    }

    func tapTempo() {
        let now = Date()
        tapTimes.append(now)
        tapTimes = tapTimes.suffix(6)

        guard tapTimes.count >= 2 else {
            status = L.tapAgain
            return
        }

        let intervals = zip(tapTimes.dropFirst(), tapTimes).map { newer, older in
            newer.timeIntervalSince(older)
        }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0 else { return }

        bpm = min(max((60.0 / average).rounded(), 20), 300)
        applyChangedTiming()
    }

    func adjustTempo(by delta: Double) {
        bpm = min(max((bpm + delta).rounded(), 20), 300)
        applyChangedTiming()
    }

    func refreshDevices() {
        do {
            outputDevices = try OutputDeviceManager.outputDevices()
            if let selectedOutputDeviceID, !outputDevices.contains(where: { $0.id == selectedOutputDeviceID }) {
                self.selectedOutputDeviceID = nil
                selectedChannelPair = .stereoMain
            }
            if let selectedDevice, !selectedDevice.channelPairs.contains(selectedChannelPair) {
                selectedChannelPair = selectedDevice.channelPairs.first ?? .stereoMain
            }
        } catch {
            outputDevices = []
            status = L.deviceQueryFailed
        }
    }

    var selectedDevice: AudioOutputDevice? {
        guard let selectedOutputDeviceID else { return nil }
        return outputDevices.first { $0.id == selectedOutputDeviceID }
    }

    var availableChannelPairs: [ChannelPair] {
        selectedDevice?.channelPairs ?? [.stereoMain]
    }

    var effectiveLatencyCompensationMilliseconds: Double {
        guard showOutputSection else { return 0 }
        if automaticLatencyCompensation {
            return automaticLatencyCompensationMilliseconds
        }
        return manualLatencyCompensationMilliseconds
    }

    var automaticLatencyCompensationMilliseconds: Double {
        guard let selectedDevice else { return 0 }
        if selectedDevice.isWireless {
            return max(selectedDevice.reportedLatencyMilliseconds ?? 0, 150)
        }
        return selectedDevice.reportedLatencyMilliseconds ?? 0
    }

    var latencyCompensationSummary: String {
        let milliseconds = effectiveLatencyCompensationMilliseconds
        guard milliseconds > 0 else { return "-" }
        return "\(Int(milliseconds.rounded())) ms"
    }

    var selectedDeviceLatencySummary: String {
        guard let selectedDevice else { return L.systemDefaultOutput }

        let reported = selectedDevice.reportedLatencyMilliseconds.map { L.reportedMilliseconds(Int($0.rounded())) } ?? L.latencyUnknown
        let transport = selectedDevice.isWireless ? L.wireless : selectedDevice.transportTypeName
        return L.transportLatencySummary(transport, reported)
    }

    var polyrhythmDisplayBPM: Double {
        bpm * Double(polyrhythmBeats) / Double(max(beatsPerMeasure, 1))
    }

    func currentPlaybackTiming() -> AppPlaybackTiming {
        if isPlaying, let timing = transport.currentTiming(outputLatencyMilliseconds: effectiveLatencyCompensationMilliseconds) {
            return AppPlaybackTiming(
                bpm: timing.bpm,
                beatPosition: timing.beatPosition,
                measurePosition: timing.measurePosition,
                polyrhythmBeatPosition: timing.polyrhythmBeatPosition
            )
        }

        return AppPlaybackTiming(
            bpm: bpm,
            beatPosition: 0,
            measurePosition: 0,
            polyrhythmBeatPosition: showPracticeSection && polyrhythmEnabled ? 0 : nil
        )
    }

    func selectOutputDevice(_ deviceID: UInt32?) {
        selectedOutputDeviceID = deviceID
        if let selectedDevice {
            selectedChannelPair = selectedDevice.channelPairs.first ?? .stereoMain
        } else {
            selectedChannelPair = .stereoMain
        }
        applyChangedOutput()
    }

    func selectChannelPair(_ channelPair: ChannelPair) {
        selectedChannelPair = channelPair
        applyChangedOutput()
    }

    func applyChangedLatencyCompensation() {
        saveSettings()
    }

    func applySectionVisibilityChange() {
        saveSettings()
        guard isPlaying else { return }
        applyChangedTiming()
    }

    func saveCurrentSettingsAsResetPoint() {
        saveSettings()
        saveCurrentSettings(to: savedSettingsKey)
        status = L.settingsSaved
    }

    func resetToSavedSettings() {
        applySettings(loadSettings(from: savedSettingsKey) ?? Self.factorySettings)
    }

    func resetToFactorySettings() {
        applySettings(Self.factorySettings)
        saveCurrentSettings(to: savedSettingsKey)
        status = L.factorySettingsRestored
    }

    private func applyChangedOutput() {
        saveSettings()
        guard isPlaying else { return }
        start()
    }

    func localizedDeviceName(_ name: String, channels: Int) -> String {
        L.deviceNameWithChannels(name, channels: channels)
    }

    private func loadSettings() {
        guard let settings = loadSettings(from: settingsKey) else { return }

        applySettings(settings, persists: false)
    }

    private func applySettings(_ settings: AppSettings, persists: Bool = true) {
        let shouldRestart = isPlaying
        bpm = settings.bpm
        beatsPerMeasure = settings.beatsPerMeasure
        beatUnit = settings.beatUnit
        groupingText = settings.groupingText
        patternText = settings.patternText
        subdivision = settings.subdivision
        muteEveryOtherMeasure = settings.muteEveryOtherMeasure
        tempoRampEnabled = settings.tempoRampEnabled
        rampStep = settings.rampStep
        rampEveryMeasures = settings.rampEveryMeasures
        rampMaximumBPM = settings.rampMaximumBPM
        polyrhythmEnabled = settings.polyrhythmEnabled
        polyrhythmBPM = settings.polyrhythmBPM
        polyrhythmBeats = settings.polyrhythmBeats
        accentGain = settings.accentGain
        normalGain = settings.normalGain
        subdivisionGain = settings.subdivisionGain
        polyrhythmGain = settings.polyrhythmGain
        accentSound = settings.accentSound ?? .beep
        normalSound = settings.normalSound ?? .click
        subdivisionSound = settings.subdivisionSound ?? .clave
        polyrhythmSound = settings.polyrhythmSound ?? .cowbell
        selectedOutputDeviceID = settings.selectedOutputDeviceID
        selectedChannelPair = settings.selectedChannelPair ?? .stereoMain
        pendulumMode = settings.pendulumMode ?? .swing
        automaticLatencyCompensation = settings.automaticLatencyCompensation ?? true
        manualLatencyCompensationMilliseconds = settings.manualLatencyCompensationMilliseconds ?? 0
        showPendulumSection = settings.showPendulumSection ?? true
        showPatternSection = settings.showPatternSection ?? true
        showPracticeSection = settings.showPracticeSection ?? true
        showMixerSection = settings.showMixerSection ?? true
        showOutputSection = settings.showOutputSection ?? true
        selectedTheme = settings.selectedTheme ?? .system
        selectedLanguage = settings.selectedLanguage ?? .system

        if persists {
            saveSettings()
            if shouldRestart {
                start()
            } else {
                refreshLocalizedStatus()
            }
        }
    }

    private func saveSettings() {
        saveCurrentSettings(to: settingsKey)
    }

    private func saveCurrentSettings(to key: String) {
        let settings = currentSettings

        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func loadSettings(from key: String) -> AppSettings? {
        guard
            let data = UserDefaults.standard.data(forKey: key),
            let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return nil
        }

        return settings
    }

    private var currentSettings: AppSettings {
        AppSettings(
            bpm: bpm,
            beatsPerMeasure: beatsPerMeasure,
            beatUnit: beatUnit,
            groupingText: groupingText,
            patternText: patternText,
            subdivision: subdivision,
            muteEveryOtherMeasure: muteEveryOtherMeasure,
            tempoRampEnabled: tempoRampEnabled,
            rampStep: rampStep,
            rampEveryMeasures: rampEveryMeasures,
            rampMaximumBPM: rampMaximumBPM,
            polyrhythmEnabled: polyrhythmEnabled,
            polyrhythmBPM: polyrhythmBPM,
            polyrhythmBeats: polyrhythmBeats,
            accentGain: accentGain,
            normalGain: normalGain,
            subdivisionGain: subdivisionGain,
            polyrhythmGain: polyrhythmGain,
            accentSound: accentSound,
            normalSound: normalSound,
            subdivisionSound: subdivisionSound,
            polyrhythmSound: polyrhythmSound,
            selectedOutputDeviceID: selectedOutputDeviceID,
            selectedChannelPair: selectedChannelPair,
            pendulumMode: pendulumMode,
            automaticLatencyCompensation: automaticLatencyCompensation,
            manualLatencyCompensationMilliseconds: manualLatencyCompensationMilliseconds,
            selectedLanguage: selectedLanguage,
            selectedTheme: selectedTheme,
            showPendulumSection: showPendulumSection,
            showPatternSection: showPatternSection,
            showPracticeSection: showPracticeSection,
            showMixerSection: showMixerSection,
            showOutputSection: showOutputSection
        )
    }

    private func makePattern() throws -> RMetronomeCore.Pattern {
        let trimmedPattern = patternText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPattern.isEmpty {
            return try RMetronomeCore.Pattern.parseBeatGrid(trimmedPattern)
        }

        let trimmedGrouping = groupingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedGrouping.isEmpty {
            return RMetronomeCore.Pattern.regular(beatsPerMeasure: beatsPerMeasure)
        }
        return try RMetronomeCore.Pattern.grouped(RMetronomeCore.Pattern.parseGrouping(trimmedGrouping))
    }

    private func makeState(isPlaying: Bool) throws -> MetronomeState {
        let pattern = try makePattern()
        let effectivePattern: RMetronomeCore.Pattern
        if showPatternSection {
            effectivePattern = pattern
        } else {
            effectivePattern = RMetronomeCore.Pattern.regular(beatsPerMeasure: 4)
        }

        let effectiveSubdivision = showPatternSection ? subdivision : .none
        let effectiveMuteTrainer = showPracticeSection && muteEveryOtherMeasure ? MuteTrainer.everyOtherMeasure : nil
        let effectiveTempoRamp = showPracticeSection && tempoRampEnabled ? TempoRamp(
            bpmStep: rampStep,
            everyMeasures: rampEveryMeasures,
            maximumBPM: rampMaximumBPM
        ) : nil
        let effectivePolyrhythm = showPracticeSection && polyrhythmEnabled ? PolyrhythmSettings.overPrimaryMeasure(beats: polyrhythmBeats) : nil
        let effectiveLayerGains = showMixerSection ? LayerGains(
            accent: Float(accentGain),
            normal: Float(normalGain),
            subdivision: Float(subdivisionGain),
            polyrhythm: Float(polyrhythmGain)
        ) : LayerGains(
            accent: 1.0,
            normal: 0.8,
            subdivision: 0.6,
            polyrhythm: 0.7
        )
        let effectiveLayerSounds = showMixerSection ? LayerSounds(
            accent: accentSound,
            normal: normalSound,
            subdivision: subdivisionSound,
            polyrhythm: polyrhythmSound
        ) : .default
        let effectiveOutputSelection = showOutputSection ? AudioOutputSelection(
            deviceID: selectedOutputDeviceID,
            channelPair: selectedChannelPair
        ) : AudioOutputSelection(deviceID: nil, channelPair: .stereoMain)

        return MetronomeState(
            bpm: bpm,
            timeSignature: TimeSignature(beatsPerMeasure: effectivePattern.beats.count, beatUnit: showPatternSection ? beatUnit : 4),
            pattern: effectivePattern,
            subdivision: effectiveSubdivision,
            muteTrainer: effectiveMuteTrainer,
            tempoRamp: effectiveTempoRamp,
            polyrhythm: effectivePolyrhythm,
            layerGains: effectiveLayerGains,
            layerSounds: effectiveLayerSounds,
            outputSelection: effectiveOutputSelection,
            isPlaying: isPlaying
        )
    }

    private func refreshLocalizedStatus() {
        if isPlaying {
            status = L.playingBPM(Int(bpm))
        } else if status.isEmpty || status == "Ready" || status == L.ready {
            status = L.ready
        } else {
            status = L.stopped
        }
    }
}
