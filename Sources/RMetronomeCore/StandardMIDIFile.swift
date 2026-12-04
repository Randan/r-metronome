import Foundation

public struct MIDITempoEvent: Equatable, Sendable {
    public var tick: Int
    public var microsecondsPerQuarter: Int

    public init(tick: Int, microsecondsPerQuarter: Int) {
        self.tick = tick
        self.microsecondsPerQuarter = microsecondsPerQuarter
    }

    public var quarterNotesPerMinute: Double {
        60_000_000.0 / Double(max(1, microsecondsPerQuarter))
    }
}

public struct MIDITimeSignatureEvent: Equatable, Sendable {
    public var tick: Int
    public var numerator: Int
    public var denominator: Int

    public init(tick: Int, numerator: Int, denominator: Int) {
        self.tick = tick
        self.numerator = numerator
        self.denominator = denominator
    }
}

/// What the app needs from a MIDI file: the timing map and the length.
public struct MIDIFileInfo: Equatable, Sendable {
    public var format: Int
    public var ticksPerQuarter: Int
    public var tempos: [MIDITempoEvent]
    public var timeSignatures: [MIDITimeSignatureEvent]
    public var lengthTicks: Int

    public init(
        format: Int,
        ticksPerQuarter: Int,
        tempos: [MIDITempoEvent],
        timeSignatures: [MIDITimeSignatureEvent],
        lengthTicks: Int
    ) {
        self.format = format
        self.ticksPerQuarter = ticksPerQuarter
        self.tempos = tempos
        self.timeSignatures = timeSignatures
        self.lengthTicks = lengthTicks
    }
}

public enum MIDIError: Error, Equatable, Sendable {
    case notAMIDIFile
    case truncated
    case smpteTimingNotSupported
    case unsupportedTimeSignature(denominator: Int)
    case noBars
}

/// Minimal Standard MIDI File writer and reader (no CoreMIDI needed).
public enum StandardMIDIFile {
    public static let ticksPerQuarter = 480
    public static let noteTicks = 30

    /// General MIDI percussion notes, channel 10.
    public enum Note {
        public static let accent: UInt8 = 34      // Metronome Bell
        public static let normal: UInt8 = 33      // Metronome Click
        public static let subdivision: UInt8 = 37 // Side Stick
        public static let polyrhythm: UInt8 = 56  // Cowbell
    }

    // MARK: - Export

    /// A format 1 file: track 0 holds the tempo and time signature map, track 1
    /// the clicks of `bars` whole measures (capped at a phase program's length).
    ///
    /// MIDI tempo is per quarter note while the app's BPM counts beats of the
    /// denominator, so `quarterBPM = bpm * 4 / beatUnit`.
    public static func export(
        state: MetronomeState,
        bars requestedBars: Int,
        sampleRate: Double = OfflineRenderer.sampleRate
    ) throws -> Data {
        guard requestedBars > 0 else { throw MIDIError.noBars }

        var state = state
        state.isPlaying = true
        let scheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: 0, state: state)
        let bars = min(requestedBars, scheduler.programBarCount ?? requestedBars)

        var beatTicks: [Int] = []
        var beatSamples: [Int64] = []
        var tempoEvents: [MIDITempoEvent] = []
        var signatureEvents: [MIDITimeSignatureEvent] = []

        var tick = 0
        var beatIndex: Int64 = 0
        var lastMicroseconds: Int?
        var lastSignature: (Int, Int)?

        for bar in 0..<bars {
            let signature = barSignature(bar, state: state, scheduler: scheduler)
            guard signature.beatUnit > 0, signature.beatUnit & (signature.beatUnit - 1) == 0 else {
                throw MIDIError.unsupportedTimeSignature(denominator: signature.beatUnit)
            }
            if lastSignature?.0 != signature.beatsPerMeasure || lastSignature?.1 != signature.beatUnit {
                signatureEvents.append(
                    MIDITimeSignatureEvent(tick: tick, numerator: signature.beatsPerMeasure, denominator: signature.beatUnit)
                )
                lastSignature = (signature.beatsPerMeasure, signature.beatUnit)
            }

            let ticksPerBeat = ticksPerQuarter * 4 / signature.beatUnit
            for _ in 0..<signature.beatsPerMeasure {
                let sample = scheduler.sampleTime(forBeat: beatIndex)
                beatTicks.append(tick)
                beatSamples.append(sample)

                let quarterBPM = scheduler.bpm(atSampleTime: sample) * 4.0 / Double(signature.beatUnit)
                let microseconds = Int((60_000_000.0 / quarterBPM).rounded())
                if microseconds != lastMicroseconds {
                    tempoEvents.append(MIDITempoEvent(tick: tick, microsecondsPerQuarter: microseconds))
                    lastMicroseconds = microseconds
                }

                tick += ticksPerBeat
                beatIndex += 1
            }
        }

        let endTick = tick
        let endSample = scheduler.sampleTime(forBeat: beatIndex)
        beatTicks.append(endTick)
        beatSamples.append(endSample)

        // Conductor track.
        var conductor: [(tick: Int, order: Int, bytes: [UInt8])] = []
        conductor.append((0, 0, meta(0x03, Array("Metronome tempo map".utf8))))
        for event in signatureEvents {
            let power = event.denominator.trailingZeroBitCount
            conductor.append((event.tick, 1, meta(0x58, [UInt8(event.numerator), UInt8(power), 24, 8])))
        }
        for event in tempoEvents {
            let value = event.microsecondsPerQuarter
            conductor.append((event.tick, 2, meta(0x51, [UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)])))
        }

        // Click track.
        var clicks: [(tick: Int, order: Int, bytes: [UInt8])] = []
        clicks.append((0, 0, meta(0x03, Array("Metronome".utf8))))

        if endSample > 0 {
            let gains = state.layerGains
            let events = scheduler.events(from: 0, through: endSample - 1)
            for event in events {
                let onTick = self.tick(forSample: event.sampleTime, beatTicks: beatTicks, beatSamples: beatSamples)
                guard onTick < endTick else { continue }
                let offTick = onTick + max(1, min(noteTicks, endTick - onTick))

                let (note, gain): (UInt8, Float) = switch event.layer {
                case .accent: (Note.accent, gains.accent)
                case .normal: (Note.normal, gains.normal)
                case .subdivision: (Note.subdivision, gains.subdivision)
                case .polyrhythm: (Note.polyrhythm, gains.polyrhythm)
                }
                let velocity = UInt8(min(127, max(1, Int((gain * 127).rounded()))))
                clicks.append((onTick, 2, [0x99, note, velocity]))
                clicks.append((offTick, 1, [0x89, note, 0]))
            }
        }

        var data = Data()
        data += Array("MThd".utf8)
        data += uint32(6)
        data += uint16(1)
        data += uint16(2)
        data += uint16(UInt16(ticksPerQuarter))
        data += track(events: conductor, endTick: endTick)
        data += track(events: clicks, endTick: endTick)
        return data
    }

    private static func barSignature(
        _ bar: Int,
        state: MetronomeState,
        scheduler: MetronomeScheduler
    ) -> (beatsPerMeasure: Int, beatUnit: Int) {
        if let timeline = scheduler.timeline {
            let signature = timeline.measureTimeSignature[bar]
            return (signature.beatsPerMeasure, signature.beatUnit)
        }
        return (state.pattern.beats.count, state.timeSignature.beatUnit)
    }

    private static func tick(forSample sample: Int64, beatTicks: [Int], beatSamples: [Int64]) -> Int {
        let beatCount = beatTicks.count - 1
        var low = 0
        var high = beatCount - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if beatSamples[middle] <= sample {
                low = middle
            } else {
                high = middle - 1
            }
        }
        let beatSampleSpan = max(1, beatSamples[low + 1] - beatSamples[low])
        let fraction = Double(sample - beatSamples[low]) / Double(beatSampleSpan)
        return beatTicks[low] + Int((fraction * Double(beatTicks[low + 1] - beatTicks[low])).rounded())
    }

    private static func track(events: [(tick: Int, order: Int, bytes: [UInt8])], endTick: Int) -> Data {
        var body: [UInt8] = []
        var previousTick = 0
        for event in events.sorted(by: { ($0.tick, $0.order) < ($1.tick, $1.order) }) {
            body += variableLength(event.tick - previousTick)
            body += event.bytes
            previousTick = event.tick
        }
        body += variableLength(max(0, endTick - previousTick))
        body += meta(0x2F, [])

        var data = Data(Array("MTrk".utf8))
        data += uint32(UInt32(body.count))
        data += body
        return data
    }

    private static func meta(_ type: UInt8, _ payload: [UInt8]) -> [UInt8] {
        [0xFF, type] + variableLength(payload.count) + payload
    }

    private static func variableLength(_ value: Int) -> [UInt8] {
        var value = max(0, value)
        var bytes = [UInt8(value & 0x7F)]
        value >>= 7
        while value > 0 {
            bytes.insert(UInt8(value & 0x7F) | 0x80, at: 0)
            value >>= 7
        }
        return bytes
    }

    private static func uint16(_ value: UInt16) -> [UInt8] {
        [UInt8(value >> 8), UInt8(value & 0xFF)]
    }

    private static func uint32(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    // MARK: - Parse

    public static func parse(_ data: Data) throws -> MIDIFileInfo {
        let bytes = [UInt8](data)
        var position = 0

        func read(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, position + count <= bytes.count else { throw MIDIError.truncated }
            defer { position += count }
            return bytes[position..<(position + count)]
        }
        func readUInt16() throws -> Int {
            let value = try read(2)
            return Int(value[value.startIndex]) << 8 | Int(value[value.startIndex + 1])
        }
        func readUInt32() throws -> Int {
            let value = try read(4)
            return value.reduce(0) { $0 << 8 | Int($1) }
        }
        func readVariableLength() throws -> Int {
            var result = 0
            for _ in 0..<4 {
                let byte = try read(1).first ?? 0
                result = result << 7 | Int(byte & 0x7F)
                if byte & 0x80 == 0 { return result }
            }
            throw MIDIError.truncated
        }

        guard bytes.count >= 14, Array(bytes[0..<4]) == Array("MThd".utf8) else { throw MIDIError.notAMIDIFile }
        position = 4
        let headerLength = try readUInt32()
        let format = try readUInt16()
        let trackCount = try readUInt16()
        let division = try readUInt16()
        position = 8 + headerLength

        guard format <= 2 else { throw MIDIError.notAMIDIFile }
        guard division & 0x8000 == 0, division > 0 else { throw MIDIError.smpteTimingNotSupported }

        var tempos: [MIDITempoEvent] = []
        var signatures: [MIDITimeSignatureEvent] = []
        var lengthTicks = 0

        for _ in 0..<trackCount {
            guard position + 8 <= bytes.count else { break }
            let chunkType = Array(try read(4))
            let chunkLength = try readUInt32()
            guard chunkType == Array("MTrk".utf8) else {
                position += chunkLength
                continue
            }

            let end = min(bytes.count, position + chunkLength)
            var tick = 0
            var runningStatus: UInt8 = 0

            while position < end {
                tick += try readVariableLength()
                var status = try read(1).first ?? 0

                if status < 0x80 {
                    // Running status: the byte we just read is already data.
                    guard runningStatus != 0 else { throw MIDIError.truncated }
                    position -= 1
                    status = runningStatus
                }

                switch status {
                case 0xFF:
                    let type = try read(1).first ?? 0
                    let length = try readVariableLength()
                    let payload = [UInt8](try read(length))
                    switch type {
                    case 0x51 where payload.count == 3:
                        let value = Int(payload[0]) << 16 | Int(payload[1]) << 8 | Int(payload[2])
                        tempos.append(MIDITempoEvent(tick: tick, microsecondsPerQuarter: value))
                    case 0x58 where payload.count >= 2:
                        signatures.append(
                            MIDITimeSignatureEvent(
                                tick: tick,
                                numerator: Int(payload[0]),
                                denominator: 1 << Int(min(payload[1], 7))
                            )
                        )
                    default:
                        break
                    }
                    if type == 0x2F { lengthTicks = max(lengthTicks, tick) }
                case 0xF0, 0xF7:
                    let length = try readVariableLength()
                    _ = try read(length)
                case 0x80...0xEF:
                    runningStatus = status
                    let dataBytes = (status & 0xF0 == 0xC0 || status & 0xF0 == 0xD0) ? 1 : 2
                    _ = try read(dataBytes)
                    lengthTicks = max(lengthTicks, tick)
                default:
                    throw MIDIError.notAMIDIFile
                }
            }
            position = end
        }

        return MIDIFileInfo(
            format: format,
            ticksPerQuarter: division,
            tempos: tempos.sorted { $0.tick < $1.tick },
            timeSignatures: signatures.sorted { $0.tick < $1.tick },
            lengthTicks: lengthTicks
        )
    }
}

// MARK: - Import

public struct MIDIImportResult: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// One tempo and one time signature: set them directly.
        case single(bpm: Double, timeSignature: TimeSignature)
        /// Several changes: a phase program with constant-tempo phases.
        case program(PhaseProgram)
    }

    public enum Warning: Equatable, Sendable {
        case noTempoInFile
        case bpmClamped(original: Double, applied: Double)
        case changesMovedToBarLines(count: Int)
        case tooManyTempoChanges(count: Int)
    }

    public var content: Content
    public var warnings: [Warning]
    /// Length of the file in bars of its first time signature (at least 1).
    public var lengthBars: Int = 1
}

public enum MIDIImport {
    public static let bpmRange: ClosedRange<Double> = 20...300
    public static let maximumPhases = 64
    private static let defaultMicroseconds = 500_000
    private static let maximumBars = 100_000

    public static func result(from info: MIDIFileInfo) -> MIDIImportResult {
        var warnings: [MIDIImportResult.Warning] = []
        let ppq = max(1, info.ticksPerQuarter)

        var tempos = normalized(info.tempos, key: \.tick) { $0.microsecondsPerQuarter }
        if tempos.isEmpty {
            warnings.append(.noTempoInFile)
            tempos = [MIDITempoEvent(tick: 0, microsecondsPerQuarter: defaultMicroseconds)]
        } else if tempos[0].tick > 0 {
            tempos.insert(MIDITempoEvent(tick: 0, microsecondsPerQuarter: defaultMicroseconds), at: 0)
        }

        var signatures = normalized(info.timeSignatures, key: \.tick) { $0.numerator * 1000 + $0.denominator }
            .filter { $0.numerator > 0 && $0.denominator > 0 }
        if signatures.isEmpty || signatures[0].tick > 0 {
            signatures.insert(MIDITimeSignatureEvent(tick: 0, numerator: 4, denominator: 4), at: 0)
        }

        var clamped: (original: Double, applied: Double)?
        func beatBPM(_ microseconds: Int, denominator: Int) -> Double {
            let quarterBPM = 60_000_000.0 / Double(max(1, microseconds))
            let value = quarterBPM * Double(denominator) / 4.0
            let applied = min(max(value, bpmRange.lowerBound), bpmRange.upperBound)
            if applied != value, clamped == nil { clamped = (value, applied) }
            return applied
        }

        let first = signatures[0]
        let firstSignature = TimeSignature(beatsPerMeasure: first.numerator, beatUnit: first.denominator)
        let fileBars = max(1, Int((Double(info.lengthTicks) / Double(barTicks(of: ppq, first))).rounded()))

        func single() -> MIDIImportResult {
            let bpm = beatBPM(tempos[0].microsecondsPerQuarter, denominator: first.denominator)
            if let clamped { warnings.append(.bpmClamped(original: clamped.original, applied: clamped.applied)) }
            return MIDIImportResult(content: .single(bpm: bpm, timeSignature: firstSignature), warnings: warnings, lengthBars: fileBars)
        }

        if tempos.count == 1, signatures.count == 1 { return single() }

        // Lay out the bars, then give each bar the tempo and signature that
        // apply at its start (changes are moved to the nearest bar line).
        let lastChange = max(tempos.last?.tick ?? 0, signatures.last?.tick ?? 0)
        let length = max(info.lengthTicks, lastChange + 1)

        var bars: [(start: Int, signature: MIDITimeSignatureEvent)] = []
        var cursor = 0
        var current = signatures[0]
        while cursor < length, bars.count < maximumBars {
            if let next = signatures.last(where: { $0.tick <= cursor + barTicks(of: ppq, current) / 2 }) {
                current = next
            }
            bars.append((cursor, current))
            cursor += barTicks(of: ppq, current)
        }

        var barTempos: [Int] = []
        for bar in bars {
            let half = barTicks(of: ppq, bar.signature) / 2
            barTempos.append(tempos.last { $0.tick <= bar.start + half }?.microsecondsPerQuarter ?? defaultMicroseconds)
        }

        // Count changes that were not on a bar line.
        let barStarts = bars.map(\.start)
        let tolerance = max(1, ppq / 8)
        let off = (tempos.dropFirst().map(\.tick) + signatures.dropFirst().map(\.tick)).filter { tick in
            let nearest = barStarts.min { abs($0 - tick) < abs($1 - tick) } ?? 0
            return abs(nearest - tick) > tolerance
        }
        if !off.isEmpty { warnings.append(.changesMovedToBarLines(count: off.count)) }

        // Tempo at the start of every bar. A run of three or more bars whose
        // start tempos change by the same step is a linear phase (that is how
        // the exporter writes one: a tempo event on every beat).
        let barBPM = bars.indices.map { beatBPM(barTempos[$0], denominator: bars[$0].signature.denominator) }
        // Exactly at the bar line (the values above look half a bar ahead so
        // that changes snap to the nearest bar line, which skews a ramp).
        let exactBPM = bars.indices.map { index -> Double in
            let micro = tempos.last { $0.tick <= bars[index].start }?.microsecondsPerQuarter ?? defaultMicroseconds
            return beatBPM(micro, denominator: bars[index].signature.denominator)
        }
        func sameMeter(_ a: Int, _ b: Int) -> Bool {
            bars[a].signature.numerator == bars[b].signature.numerator
                && bars[a].signature.denominator == bars[b].signature.denominator
        }
        let stepTolerance = 0.02

        var phases: [TempoPhase] = []
        var index = 0
        while index < bars.count {
            let signature = bars[index].signature
            let timeSignature = TimeSignature(beatsPerMeasure: signature.numerator, beatUnit: signature.denominator)

            var constantEnd = index + 1
            while constantEnd < bars.count, sameMeter(constantEnd, index), barTempos[constantEnd] == barTempos[index] {
                constantEnd += 1
            }

            if constantEnd == index + 1, index + 2 < bars.count, sameMeter(index + 1, index), sameMeter(index + 2, index) {
                let step = exactBPM[index + 1] - exactBPM[index]
                if abs(step) > stepTolerance, abs((exactBPM[index + 2] - exactBPM[index + 1]) - step) <= stepTolerance {
                    var last = index + 2
                    while last + 1 < bars.count, sameMeter(last + 1, index),
                          abs((exactBPM[last + 1] - exactBPM[last]) - step) <= stepTolerance {
                        last += 1
                    }
                    let end = min(max(exactBPM[last] + step, bpmRange.lowerBound), bpmRange.upperBound)
                    phases.append(TempoPhase(
                        timeSignature: timeSignature,
                        bars: last - index + 1,
                        startBPM: exactBPM[index],
                        endBPM: end
                    ))
                    index = last + 1
                    continue
                }
            }

            phases.append(TempoPhase(
                timeSignature: timeSignature,
                bars: constantEnd - index,
                startBPM: barBPM[index]
            ))
            index = constantEnd
        }

        if phases.count > maximumPhases {
            warnings.append(.tooManyTempoChanges(count: phases.count))
            return single()
        }
        if phases.count <= 1, let only = phases.first, !only.isLinear {
            if let clamped { warnings.append(.bpmClamped(original: clamped.original, applied: clamped.applied)) }
            return MIDIImportResult(
                content: .single(bpm: only.startBPM, timeSignature: only.timeSignature),
                warnings: warnings,
                lengthBars: only.bars
            )
        }

        if let clamped { warnings.append(.bpmClamped(original: clamped.original, applied: clamped.applied)) }
        return MIDIImportResult(content: .program(PhaseProgram(phases: phases)), warnings: warnings, lengthBars: phases.reduce(0) { $0 + $1.bars })
    }

    private static func barTicks(of ppq: Int, _ signature: MIDITimeSignatureEvent) -> Int {
        max(1, ppq * 4 * signature.numerator / max(1, signature.denominator))
    }

    /// Sorted by tick, one event per tick (the last wins), and without
    /// consecutive events that repeat the previous value.
    private static func normalized<Event>(
        _ events: [Event],
        key: KeyPath<Event, Int>,
        value: (Event) -> Int
    ) -> [Event] {
        var perTick: [Int: Event] = [:]
        for event in events { perTick[event[keyPath: key]] = event }

        var result: [Event] = []
        for event in perTick.values.sorted(by: { $0[keyPath: key] < $1[keyPath: key] }) {
            if let last = result.last, value(last) == value(event) { continue }
            result.append(event)
        }
        return result
    }
}
