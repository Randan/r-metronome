import Foundation
import RMetronomeCore

/// What happened after importing a MIDI file.
struct MIDIImportOutcome {
    var message: String
    var warnings: [String]
}

extension MetronomeViewModel {
    func importMIDI(from url: URL) throws -> MIDIImportOutcome {
        let data = try Data(contentsOf: url)
        let info = try StandardMIDIFile.parse(data)
        let result = MIDIImport.result(from: info)

        let message: String
        switch result.content {
        case let .single(bpm: tempo, timeSignature: signature):
            self.bpm = tempo
            beatsPerMeasure = signature.beatsPerMeasure
            beatUnit = signature.beatUnit
            groupingText = ""
            patternText = ""
            phasesEnabled = false
            message = L.importedSingle(Int(tempo.rounded()), signature.beatsPerMeasure, signature.beatUnit)
        case let .program(program):
            phases = program.phases
            phasesEnabled = true
            showPhasesSection = true
            message = L.importedPhases(program.phases.count)
        }
        applyChangedTiming()

        let warnings = result.warnings.map { warning -> String in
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
        return MIDIImportOutcome(message: message, warnings: warnings)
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
