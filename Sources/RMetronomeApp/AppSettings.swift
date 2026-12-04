import Foundation
import RMetronomeCore
import AppKit
import SwiftUI

struct AppSettings: Codable {
    var bpm: Double
    var beatsPerMeasure: Int
    var beatUnit: Int
    var groupingText: String
    var patternText: String
    var subdivision: Subdivision
    var muteEveryOtherMeasure: Bool
    var tempoRampEnabled: Bool
    var rampStep: Double
    var rampEveryMeasures: Int
    var rampMaximumBPM: Double
    var polyrhythmEnabled: Bool
    var polyrhythmBPM: Double
    var polyrhythmBeats: Int
    var accentGain: Double
    var normalGain: Double
    var subdivisionGain: Double
    var polyrhythmGain: Double
    var accentSound: MetronomeSound?
    var normalSound: MetronomeSound?
    var subdivisionSound: MetronomeSound?
    var polyrhythmSound: MetronomeSound?
    var selectedOutputDeviceID: UInt32?
    var selectedChannelPair: ChannelPair?
    var pendulumMode: PendulumMode?
    var automaticLatencyCompensation: Bool?
    var manualLatencyCompensationMilliseconds: Double?
    var selectedLanguage: AppLanguage?
    var selectedTheme: AppTheme?
    var showPendulumSection: Bool?
    var showPatternSection: Bool?
    var showPracticeSection: Bool?
    var showMixerSection: Bool?
    var showOutputSection: Bool?
    var phasesEnabled: Bool?
    var phases: [TempoPhase]?
    var showPhasesSection: Bool?
}

enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .system:
            L.systemDefault
        case .light:
            L.lightTheme
        case .dark:
            L.darkTheme
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            nil
        case .light:
            .light
        case .dark:
            .dark
        }
    }

    /// `nil` means "follow the system".
    var appearance: NSAppearance? {
        switch self {
        case .system:
            nil
        case .light:
            NSAppearance(named: .aqua)
        case .dark:
            NSAppearance(named: .darkAqua)
        }
    }
}

enum PendulumMode: String, Codable, CaseIterable {
    case swing
    case blink
    case clock

    @MainActor
    var title: String {
        switch self {
        case .swing:
            L.swing
        case .blink:
            L.blink
        case .clock:
            L.clock
        }
    }
}

struct AppPlaybackTiming: Equatable {
    var bpm: Double
    var beatPosition: Double
    var measurePosition: Double
    var polyrhythmBeatPosition: Double?
}
