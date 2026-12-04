import Foundation
import RMetronomeCore

/// Where playback currently is inside the phase program.
struct PhaseProgress: Equatable {
    var phaseIndex: Int
    var phaseCount: Int
    var barInPhase: Int
    var barsInPhase: Int
}

extension MetronomeViewModel {
    /// The program that drives playback, or `nil` when phases are off or empty.
    var activePhaseProgram: PhaseProgram? {
        guard showPhasesSection, phasesEnabled, !phases.isEmpty else { return nil }
        return PhaseProgram(phases: phases)
    }

    var phaseTotalBars: Int {
        phases.reduce(0) { $0 + $1.bars }
    }

    var phaseTotalSeconds: Double {
        PhaseProgram(phases: phases).totalSeconds
    }

    func phaseProgress(atMeasurePosition position: Double) -> PhaseProgress? {
        guard let program = activePhaseProgram else { return nil }
        let measure = min(max(Int(position.rounded(.down)), 0), program.totalBars - 1)

        var firstBar = 0
        for (index, phase) in program.phases.enumerated() {
            if measure < firstBar + phase.bars {
                return PhaseProgress(
                    phaseIndex: index,
                    phaseCount: program.phases.count,
                    barInPhase: measure - firstBar + 1,
                    barsInPhase: phase.bars
                )
            }
            firstBar += phase.bars
        }
        return nil
    }

    func addPhase() {
        var phase = phases.last ?? Self.defaultPhases[0]
        phase.id = UUID()
        phases.append(phase)
        applyChangedTiming()
    }

    func duplicatePhase(_ id: UUID) {
        guard let index = phases.firstIndex(where: { $0.id == id }) else { return }
        var copy = phases[index]
        copy.id = UUID()
        phases.insert(copy, at: index + 1)
        applyChangedTiming()
    }

    func deletePhase(_ id: UUID) {
        phases.removeAll { $0.id == id }
        applyChangedTiming()
    }

    func movePhase(_ id: UUID, by offset: Int) {
        guard
            let index = phases.firstIndex(where: { $0.id == id }),
            phases.indices.contains(index + offset)
        else { return }
        phases.swapAt(index, index + offset)
        applyChangedTiming()
    }
}
