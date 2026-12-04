import Foundation
import RMetronomeCore

/// What happened after importing a MIDI file.
struct MIDIImportOutcome {
    var message: String
    var warnings: [String]
}

enum MIDISingleChoice {
    case setTempoAndMeter
    case addAsPhase
}

extension MetronomeViewModel {
    func readMIDI(from url: URL) throws -> MIDIImportResult {
        let info = try StandardMIDIFile.parse(try Data(contentsOf: url))
        return MIDIImport.result(from: info)
    }

    /// Applies an imported file. `choice` matters only for a file without
    /// tempo changes; a file with changes is appended to the phase list.
    func applyMIDI(_ result: MIDIImportResult, choice: MIDISingleChoice) -> MIDIImportOutcome {
        var warnings = result.warnings.map(Self.describe)
        let message: String

        switch result.content {
        case let .single(bpm: tempo, timeSignature: signature):
            switch choice {
            case .setTempoAndMeter:
                self.bpm = tempo
                beatsPerMeasure = signature.beatsPerMeasure
                beatUnit = signature.beatUnit
                groupingText = ""
                patternText = ""
                message = L.importedSingle(Int(tempo.rounded()), signature.beatsPerMeasure, signature.beatUnit)
                if activePhaseProgram != nil { warnings.append(L.importTempoUsedWithoutPhases) }
            case .addAsPhase:
                phases.append(TempoPhase(timeSignature: signature, bars: result.lengthBars, startBPM: tempo))
                phasesEnabled = true
                showPhasesSection = true
                message = L.importedPhases(1)
            }
        case let .program(program):
            phases.append(contentsOf: program.phases)
            phasesEnabled = true
            showPhasesSection = true
            message = L.importedPhases(program.phases.count)
        }
        applyChangedTiming()
        return MIDIImportOutcome(message: message, warnings: warnings)
    }

    private static func describe(_ warning: MIDIImportResult.Warning) -> String {
        switch warning {
        case .noTempoInFile:
            L.midiNoTempo
        case let .bpmClamped(original, applied):
            L.midiBPMClamped(Int(original.rounded()), Int(applied.rounded()))
        case let .changesMovedToBarLines(count):
            L.midiMovedToBarLines(count)
        case let .tooManyTempoChanges(count):
            L.midiTooManyChanges(count)
        }
    }

    static func describeMIDIError(_ error: Error) -> String {
        guard let error = error as? MIDIError else { return error.localizedDescription }
        switch error {
        case .notAMIDIFile:
            return L.midiNotAFile
        case .truncated:
            return L.midiTruncated
        case .smpteTimingNotSupported:
            return L.midiSMPTE
        case let .unsupportedTimeSignature(denominator):
            return L.midiUnsupportedSignature(denominator)
        case .noBars:
            return L.midiNoBars
        }
    }
}
