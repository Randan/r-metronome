import Foundation

/// One stretch of a tempo program: a time signature, a number of bars and a
/// tempo that is either constant or moves linearly from `startBPM` to `endBPM`.
///
/// Like the rest of the app, BPM counts beats of the time signature's
/// denominator.
public struct TempoPhase: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var timeSignature: TimeSignature
    public var bars: Int
    public var startBPM: Double
    public var endBPM: Double

    public init(
        id: UUID = UUID(),
        timeSignature: TimeSignature,
        bars: Int,
        startBPM: Double,
        endBPM: Double? = nil
    ) {
        self.id = id
        self.timeSignature = timeSignature
        self.bars = max(1, bars)
        self.startBPM = max(1, startBPM)
        self.endBPM = max(1, endBPM ?? startBPM)
    }

    public var isLinear: Bool {
        startBPM != endBPM
    }

    public var beats: Int {
        bars * timeSignature.beatsPerMeasure
    }
}

/// An ordered list of phases that replaces the single tempo and time
/// signature. Playback stops after the last phase.
public struct PhaseProgram: Codable, Equatable, Sendable {
    public var phases: [TempoPhase]

    public init(phases: [TempoPhase]) {
        self.phases = phases
    }

    public var isEmpty: Bool {
        phases.isEmpty
    }

    public var totalBars: Int {
        phases.reduce(0) { $0 + $1.bars }
    }

    public var timeline: PhaseTimeline {
        PhaseTimeline(phases: phases)
    }

    public var totalSeconds: Double {
        timeline.totalSeconds
    }
}

/// Beat-by-beat expansion of a `PhaseProgram`.
///
/// Tempo changes in steps of one beat: beat `k` of a phase with `B` beats plays
/// at `start + (end - start) * k / B` BPM. The same model is written to MIDI
/// (one tempo event per beat), so playback, WAV and MIDI share identical times.
public struct PhaseTimeline: Equatable, Sendable {
    public let beatCount: Int
    public let measureCount: Int
    /// Start of every beat in seconds; one extra entry marks the program end.
    public let beatStartSeconds: [Double]
    public let beatBPM: [Double]
    public let beatMeasure: [Int]
    public let beatInMeasure: [Int]
    public let beatsInMeasure: [Int]
    /// First beat of every measure; one extra entry marks the program end.
    public let measureStartBeat: [Int]
    public let measureTimeSignature: [TimeSignature]

    public init(phases: [TempoPhase]) {
        var startSeconds: [Double] = []
        var bpms: [Double] = []
        var measures: [Int] = []
        var inMeasure: [Int] = []
        var inMeasureCounts: [Int] = []
        var measureStarts: [Int] = []
        var signatures: [TimeSignature] = []

        var elapsed = 0.0
        var measureIndex = 0

        for phase in phases {
            let beatsPerMeasure = phase.timeSignature.beatsPerMeasure
            let phaseBeats = phase.beats

            for bar in 0..<phase.bars {
                measureStarts.append(startSeconds.count)
                signatures.append(phase.timeSignature)

                for beatInBar in 0..<beatsPerMeasure {
                    let beatInPhase = bar * beatsPerMeasure + beatInBar
                    let progress = Double(beatInPhase) / Double(phaseBeats)
                    let bpm = phase.startBPM + (phase.endBPM - phase.startBPM) * progress

                    startSeconds.append(elapsed)
                    bpms.append(bpm)
                    measures.append(measureIndex)
                    inMeasure.append(beatInBar)
                    inMeasureCounts.append(beatsPerMeasure)

                    elapsed += 60.0 / bpm
                }

                measureIndex += 1
            }
        }

        measureStarts.append(startSeconds.count)
        startSeconds.append(elapsed)

        beatCount = bpms.count
        measureCount = measureIndex
        beatStartSeconds = startSeconds
        beatBPM = bpms
        beatMeasure = measures
        beatInMeasure = inMeasure
        beatsInMeasure = inMeasureCounts
        measureStartBeat = measureStarts
        measureTimeSignature = signatures
    }

    public var totalSeconds: Double {
        beatStartSeconds.last ?? 0
    }

    /// Start time of a beat. Beats past the end continue at the last tempo so
    /// the mapping stays monotonic; callers decide whether to schedule them.
    public func seconds(forBeat beat: Int64) -> Double {
        guard beatCount > 0, beat > 0 else { return 0 }
        if beat <= Int64(beatCount) {
            return beatStartSeconds[Int(beat)]
        }
        let lastBeatSeconds = 60.0 / beatBPM[beatCount - 1]
        return totalSeconds + Double(beat - Int64(beatCount)) * lastBeatSeconds
    }

    public func clampedBeat(_ beat: Int64) -> Int {
        guard beatCount > 0 else { return 0 }
        return Int(min(max(beat, 0), Int64(beatCount - 1)))
    }

    public func measureStartSeconds(_ measure: Int) -> Double {
        guard measureCount > 0 else { return 0 }
        return beatStartSeconds[measureStartBeat[min(max(measure, 0), measureCount)]]
    }

    /// Seconds taken by the first `bars` measures (capped at the program end).
    public func seconds(forBars bars: Int) -> Double {
        measureStartSeconds(bars)
    }

    /// Smallest number of whole bars that lasts at least `seconds`, or `nil`
    /// when the program is shorter than that.
    public func bars(coveringSeconds seconds: Double) -> Int? {
        guard measureCount > 0 else { return nil }
        if seconds <= 0 { return 1 }
        for bars in 1...measureCount where measureStartSeconds(bars) >= seconds - 1e-9 {
            return bars
        }
        return nil
    }
}
