import Foundation

public struct ClickEvent: Equatable, Sendable {
    public enum Layer: CaseIterable, Equatable, Sendable {
        case accent
        case normal
        case subdivision
        case polyrhythm
    }

    public var sampleTime: Int64
    public var beatIndex: Int64
    public var subdivisionIndex: Int
    public var layer: Layer

    public init(sampleTime: Int64, beatIndex: Int64, subdivisionIndex: Int, layer: Layer) {
        self.sampleTime = sampleTime
        self.beatIndex = beatIndex
        self.subdivisionIndex = subdivisionIndex
        self.layer = layer
    }
}

public struct MetronomeScheduler: Sendable {
    public var sampleRate: Double
    public var startSampleTime: Int64
    public var state: MetronomeState {
        didSet { timeline = Self.timeline(for: state) }
    }

    /// Present only while a non-empty `phaseProgram` drives the tempo.
    private(set) var timeline: PhaseTimeline?

    public init(sampleRate: Double, startSampleTime: Int64, state: MetronomeState) {
        precondition(sampleRate > 0, "sampleRate must be greater than zero")
        self.sampleRate = sampleRate
        self.startSampleTime = startSampleTime
        self.state = state
        self.timeline = Self.timeline(for: state)
    }

    private static func timeline(for state: MetronomeState) -> PhaseTimeline? {
        guard let program = state.phaseProgram, !program.isEmpty else { return nil }
        return program.timeline
    }

    /// Sample time at which a phase program ends, if one is active.
    public var programEndSampleTime: Int64? {
        timeline.map { startSampleTime + Int64(($0.totalSeconds * sampleRate).rounded()) }
    }

    public var samplesPerBeat: Double {
        sampleRate * 60.0 / state.bpm
    }

    public var beatsPerMeasure: Int {
        timeline?.beatsInMeasure.first ?? state.pattern.beats.count
    }

    public func events(from lowerBound: Int64, through upperBound: Int64) -> [ClickEvent] {
        guard state.isPlaying, upperBound >= lowerBound else { return [] }
        if let timeline {
            return programEvents(from: lowerBound, through: upperBound, timeline: timeline)
        }
        let primaryEvents = scheduledEvents(
            from: lowerBound,
            through: upperBound,
            pattern: state.pattern,
            subdivision: state.subdivision,
            outputLayerOverride: nil,
            isMuted: isMuted(beatIndex:)
        )

        guard let polyrhythm = state.polyrhythm else { return primaryEvents }

        if polyrhythm.locksToPrimaryMeasure {
            return (primaryEvents + lockedPolyrhythmEvents(from: lowerBound, through: upperBound, settings: polyrhythm))
                .sorted(by: eventSort)
        }

        let secondaryState = MetronomeState(
            bpm: polyrhythm.bpm,
            timeSignature: TimeSignature(beatsPerMeasure: polyrhythm.pattern.beats.count, beatUnit: state.timeSignature.beatUnit),
            pattern: polyrhythm.pattern,
            isPlaying: true
        )
        let secondaryScheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: startSampleTime, state: secondaryState)
        let secondaryEvents = secondaryScheduler.scheduledEvents(
            from: lowerBound,
            through: upperBound,
            pattern: polyrhythm.pattern,
            subdivision: .none,
            outputLayerOverride: .polyrhythm,
            isMuted: { _ in false }
        )
        .filter { !isMuted(sampleTime: $0.sampleTime) }

        return (primaryEvents + secondaryEvents).sorted(by: eventSort)
    }

    // MARK: - Phase program

    private func programEvents(from lowerBound: Int64, through upperBound: Int64, timeline: PhaseTimeline) -> [ClickEvent] {
        guard timeline.beatCount > 0 else { return [] }

        var result: [ClickEvent] = []
        let firstBeat = max(0, beatIndex(atOrBefore: lowerBound) - 1)
        let lastBeat = min(Int64(timeline.beatCount - 1), beatIndex(atOrBefore: upperBound) + 2)

        if firstBeat <= lastBeat {
            let subdivisionCount = state.subdivision.rawValue

            for beat in firstBeat...lastBeat {
                let index = Int(beat)
                guard !(state.muteTrainer?.isMuted(measureIndex: timeline.beatMeasure[index]) ?? false) else { continue }

                let beatSample = sampleTime(forBeat: beat)
                if beatSample >= lowerBound, beatSample <= upperBound {
                    let layer: ClickEvent.Layer = timeline.beatInMeasure[index] == 0 ? .accent : .normal
                    result.append(ClickEvent(sampleTime: beatSample, beatIndex: beat, subdivisionIndex: 0, layer: layer))
                }

                guard state.subdivision != .none else { continue }
                let beatSamples = (timeline.beatStartSeconds[index + 1] - timeline.beatStartSeconds[index]) * sampleRate
                for subdivisionIndex in 1..<subdivisionCount {
                    let offset = beatSamples * Double(subdivisionIndex) / Double(subdivisionCount)
                    let subdivisionSample = beatSample + Int64(offset.rounded())
                    if subdivisionSample >= lowerBound, subdivisionSample <= upperBound {
                        result.append(
                            ClickEvent(
                                sampleTime: subdivisionSample,
                                beatIndex: beat,
                                subdivisionIndex: subdivisionIndex,
                                layer: .subdivision
                            )
                        )
                    }
                }
            }
        }

        if let polyrhythm = state.polyrhythm {
            if polyrhythm.locksToPrimaryMeasure {
                result += programLockedPolyrhythmEvents(from: lowerBound, through: upperBound, settings: polyrhythm, timeline: timeline)
            } else {
                let secondaryState = MetronomeState(
                    bpm: polyrhythm.bpm,
                    timeSignature: TimeSignature(beatsPerMeasure: polyrhythm.pattern.beats.count, beatUnit: state.timeSignature.beatUnit),
                    pattern: polyrhythm.pattern,
                    isPlaying: true
                )
                let secondaryScheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: startSampleTime, state: secondaryState)
                let endSample = programEndSampleTime ?? Int64.max
                result += secondaryScheduler.scheduledEvents(
                    from: lowerBound,
                    through: upperBound,
                    pattern: polyrhythm.pattern,
                    subdivision: .none,
                    outputLayerOverride: .polyrhythm,
                    isMuted: { _ in false }
                )
                .filter { $0.sampleTime < endSample && !isMuted(sampleTime: $0.sampleTime) }
            }
        }

        return result.sorted(by: eventSort)
    }

    private func programLockedPolyrhythmEvents(
        from lowerBound: Int64,
        through upperBound: Int64,
        settings: PolyrhythmSettings,
        timeline: PhaseTimeline
    ) -> [ClickEvent] {
        let polyrhythmBeats = settings.pattern.beats.count
        let firstMeasure = max(0, timeline.beatMeasure[timeline.clampedBeat(beatIndex(atOrBefore: lowerBound))] - 1)
        let lastMeasure = min(timeline.measureCount - 1, timeline.beatMeasure[timeline.clampedBeat(beatIndex(atOrBefore: upperBound))] + 1)
        guard firstMeasure <= lastMeasure else { return [] }

        var result: [ClickEvent] = []
        for measureIndex in firstMeasure...lastMeasure {
            guard !(state.muteTrainer?.isMuted(measureIndex: measureIndex) ?? false) else { continue }

            let measureStart = sampleTime(forBeat: Int64(timeline.measureStartBeat[measureIndex]))
            let measureEnd = sampleTime(forBeat: Int64(timeline.measureStartBeat[measureIndex + 1]))
            let measureDuration = measureEnd - measureStart

            for polyrhythmIndex in 0..<polyrhythmBeats {
                let offset = Double(measureDuration) * Double(polyrhythmIndex) / Double(polyrhythmBeats)
                let sampleTime = measureStart + Int64(offset.rounded())
                if sampleTime >= lowerBound, sampleTime <= upperBound {
                    result.append(
                        ClickEvent(
                            sampleTime: sampleTime,
                            beatIndex: Int64(measureIndex * polyrhythmBeats + polyrhythmIndex),
                            subdivisionIndex: polyrhythmIndex,
                            layer: .polyrhythm
                        )
                    )
                }
            }
        }
        return result
    }

    private func lockedPolyrhythmEvents(
        from lowerBound: Int64,
        through upperBound: Int64,
        settings: PolyrhythmSettings
    ) -> [ClickEvent] {
        let primaryBeatsPerMeasure = Int64(state.pattern.beats.count)
        let polyrhythmBeats = settings.pattern.beats.count
        let firstMeasure = max(0, Int(beatIndex(atOrBefore: lowerBound) / primaryBeatsPerMeasure) - 1)
        let lastMeasure = max(0, Int(beatIndex(atOrBefore: upperBound) / primaryBeatsPerMeasure) + 2)

        var result: [ClickEvent] = []
        for measureIndex in firstMeasure...lastMeasure {
            guard !(state.muteTrainer?.isMuted(measureIndex: measureIndex) ?? false) else { continue }

            let measureStart = sampleTime(forBeat: Int64(measureIndex) * primaryBeatsPerMeasure)
            let measureEnd = sampleTime(forBeat: Int64(measureIndex + 1) * primaryBeatsPerMeasure)
            let measureDuration = measureEnd - measureStart

            for polyrhythmIndex in 0..<polyrhythmBeats {
                let offset = Double(measureDuration) * Double(polyrhythmIndex) / Double(polyrhythmBeats)
                let sampleTime = measureStart + Int64(offset.rounded())
                if sampleTime >= lowerBound, sampleTime <= upperBound {
                    result.append(
                        ClickEvent(
                            sampleTime: sampleTime,
                            beatIndex: Int64(measureIndex * polyrhythmBeats + polyrhythmIndex),
                            subdivisionIndex: polyrhythmIndex,
                            layer: .polyrhythm
                        )
                    )
                }
            }
        }

        return result
    }

    private func scheduledEvents(
        from lowerBound: Int64,
        through upperBound: Int64,
        pattern: Pattern,
        subdivision: Subdivision,
        outputLayerOverride: ClickEvent.Layer?,
        isMuted: (Int64) -> Bool
    ) -> [ClickEvent] {

        let firstBeat = max(0, beatIndex(atOrBefore: lowerBound) - 1)
        let lastBeat = max(0, beatIndex(atOrBefore: upperBound) + 2)

        var result: [ClickEvent] = []
        for beatIndex in firstBeat...lastBeat {
            guard !isMuted(beatIndex) else { continue }

            let beatSample = sampleTime(forBeat: beatIndex)
            if beatSample >= lowerBound, beatSample <= upperBound {
                if var event = beatEvent(beatIndex: beatIndex, sampleTime: beatSample, pattern: pattern) {
                    if let outputLayerOverride {
                        event.layer = outputLayerOverride
                    }
                    result.append(event)
                }
            }

            guard subdivision != .none else { continue }
            let subdivisionCount = subdivision.rawValue
            for subdivisionIndex in 1..<subdivisionCount {
                let offset = samplesPerBeat(forBeat: beatIndex) * Double(subdivisionIndex) / Double(subdivisionCount)
                let subdivisionSample = beatSample + Int64(offset.rounded())
                if subdivisionSample >= lowerBound, subdivisionSample <= upperBound {
                    result.append(
                        ClickEvent(
                            sampleTime: subdivisionSample,
                            beatIndex: beatIndex,
                            subdivisionIndex: subdivisionIndex,
                            layer: .subdivision
                        )
                    )
                }
            }
        }

        return result.sorted(by: eventSort)
    }

    public func sampleTime(forBeat beatIndex: Int64) -> Int64 {
        if let timeline {
            return startSampleTime + Int64((timeline.seconds(forBeat: beatIndex) * sampleRate).rounded())
        }

        guard state.tempoRamp != nil else {
            return startSampleTime + Int64((Double(beatIndex) * samplesPerBeat).rounded())
        }

        let beatsPerMeasure = Int64(state.pattern.beats.count)
        let measureIndex = Int(beatIndex / beatsPerMeasure)
        let beatInMeasure = Int(beatIndex % beatsPerMeasure)

        var sampleOffset = 0.0
        if measureIndex > 0 {
            for index in 0..<measureIndex {
                sampleOffset += samplesPerBeat(forMeasure: index) * Double(beatsPerMeasure)
            }
        }
        sampleOffset += samplesPerBeat(forMeasure: measureIndex) * Double(beatInMeasure)

        return startSampleTime + Int64(sampleOffset.rounded())
    }

    public func bpm(forMeasure measureIndex: Int) -> Double {
        if let timeline, timeline.measureCount > 0 {
            return timeline.beatBPM[timeline.measureStartBeat[min(max(measureIndex, 0), timeline.measureCount - 1)]]
        }
        return state.tempoRamp?.bpm(baseBPM: state.bpm, measureIndex: measureIndex) ?? state.bpm
    }

    public func bpm(atSampleTime sampleTime: Int64) -> Double {
        if let timeline, timeline.beatCount > 0 {
            return timeline.beatBPM[timeline.clampedBeat(beatIndex(atOrBefore: sampleTime))]
        }
        return bpm(forMeasure: measureIndex(atOrBefore: sampleTime))
    }

    public func beatPosition(atSampleTime sampleTime: Int64) -> Double {
        guard sampleTime > startSampleTime else { return 0 }

        let currentBeatIndex = beatIndex(atOrBefore: sampleTime)
        let beatStart = self.sampleTime(forBeat: currentBeatIndex)
        let beatEnd = self.sampleTime(forBeat: currentBeatIndex + 1)
        let beatDuration = max(1, beatEnd - beatStart)
        let progress = Double(sampleTime - beatStart) / Double(beatDuration)

        return Double(currentBeatIndex) + min(max(progress, 0), 1)
    }

    public func measurePosition(atSampleTime sampleTime: Int64) -> Double {
        if let timeline, timeline.beatCount > 0 {
            let position = beatPosition(atSampleTime: sampleTime)
            let beat = timeline.clampedBeat(Int64(position.rounded(.down)))
            let measure = timeline.beatMeasure[beat]
            let measureStartBeat = Double(timeline.measureStartBeat[measure])
            return Double(measure) + (position - measureStartBeat) / Double(timeline.beatsInMeasure[beat])
        }
        return beatPosition(atSampleTime: sampleTime) / Double(max(beatsPerMeasure, 1))
    }

    public func polyrhythmBeatPosition(atSampleTime sampleTime: Int64) -> Double? {
        guard let polyrhythm = state.polyrhythm else { return nil }

        if polyrhythm.locksToPrimaryMeasure {
            return measurePosition(atSampleTime: sampleTime) * Double(max(polyrhythm.pattern.beats.count, 1))
        }

        let secondaryState = MetronomeState(
            bpm: polyrhythm.bpm,
            timeSignature: TimeSignature(beatsPerMeasure: polyrhythm.pattern.beats.count, beatUnit: state.timeSignature.beatUnit),
            pattern: polyrhythm.pattern,
            isPlaying: true
        )
        let secondaryScheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: startSampleTime, state: secondaryState)
        return secondaryScheduler.beatPosition(atSampleTime: sampleTime)
    }

    private func beatEvent(beatIndex: Int64, sampleTime: Int64, pattern: Pattern) -> ClickEvent? {
        let patternIndex = Int(beatIndex % Int64(pattern.beats.count))
        switch pattern.beats[patternIndex].kind {
        case .accent:
            return ClickEvent(sampleTime: sampleTime, beatIndex: beatIndex, subdivisionIndex: 0, layer: .accent)
        case .normal:
            return ClickEvent(sampleTime: sampleTime, beatIndex: beatIndex, subdivisionIndex: 0, layer: .normal)
        case .mute:
            return nil
        }
    }

    private func isMuted(beatIndex: Int64) -> Bool {
        guard let muteTrainer = state.muteTrainer else { return false }
        if let timeline {
            return muteTrainer.isMuted(measureIndex: timeline.beatMeasure[timeline.clampedBeat(beatIndex)])
        }
        let measureIndex = Int(beatIndex / Int64(state.pattern.beats.count))
        return muteTrainer.isMuted(measureIndex: measureIndex)
    }

    private func isMuted(sampleTime: Int64) -> Bool {
        guard let muteTrainer = state.muteTrainer else { return false }
        return muteTrainer.isMuted(measureIndex: measureIndex(atOrBefore: sampleTime))
    }

    private func samplesPerBeat(forBeat beatIndex: Int64) -> Double {
        if let timeline, beatIndex >= 0, beatIndex < Int64(timeline.beatCount) {
            let index = Int(beatIndex)
            return (timeline.beatStartSeconds[index + 1] - timeline.beatStartSeconds[index]) * sampleRate
        }
        let measureIndex = Int(beatIndex / Int64(state.pattern.beats.count))
        return samplesPerBeat(forMeasure: measureIndex)
    }

    private func samplesPerBeat(forMeasure measureIndex: Int) -> Double {
        sampleRate * 60.0 / bpm(forMeasure: measureIndex)
    }

    private func beatIndex(atOrBefore sampleTime: Int64) -> Int64 {
        guard sampleTime > startSampleTime else { return 0 }

        var upper: Int64 = 1
        while self.sampleTime(forBeat: upper) <= sampleTime {
            upper *= 2
        }

        var lower: Int64 = 0
        while lower + 1 < upper {
            let midpoint = (lower + upper) / 2
            if self.sampleTime(forBeat: midpoint) <= sampleTime {
                lower = midpoint
            } else {
                upper = midpoint
            }
        }

        return lower
    }

    private func measureIndex(atOrBefore sampleTime: Int64) -> Int {
        if let timeline, timeline.beatCount > 0 {
            return timeline.beatMeasure[timeline.clampedBeat(beatIndex(atOrBefore: sampleTime))]
        }
        return Int(beatIndex(atOrBefore: sampleTime) / Int64(max(state.pattern.beats.count, 1)))
    }

    private func eventSort(_ lhs: ClickEvent, _ rhs: ClickEvent) -> Bool {
        if lhs.sampleTime == rhs.sampleTime {
            if lhs.subdivisionIndex == rhs.subdivisionIndex {
                return layerSortIndex(lhs.layer) < layerSortIndex(rhs.layer)
            }
            return lhs.subdivisionIndex < rhs.subdivisionIndex
        }
        return lhs.sampleTime < rhs.sampleTime
    }

    private func layerSortIndex(_ layer: ClickEvent.Layer) -> Int {
        switch layer {
        case .accent:
            0
        case .normal:
            1
        case .subdivision:
            2
        case .polyrhythm:
            3
        }
    }
}
