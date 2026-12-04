import XCTest
@testable import RMetronomeCore

final class StandardMIDIFileTests: XCTestCase {
    // MARK: Helpers

    private func plainState(bpm: Double = 120, beats: Int = 4, unit: Int = 4) -> MetronomeState {
        MetronomeState(
            bpm: bpm,
            timeSignature: TimeSignature(beatsPerMeasure: beats, beatUnit: unit),
            pattern: .regular(beatsPerMeasure: beats),
            isPlaying: true
        )
    }

    private func phase(_ beats: Int, _ unit: Int = 4, bars: Int, from start: Double, to end: Double? = nil) -> TempoPhase {
        TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: beats, beatUnit: unit), bars: bars, startBPM: start, endBPM: end)
    }

    private func programState(_ phases: [TempoPhase]) -> MetronomeState {
        var state = plainState()
        state.phaseProgram = PhaseProgram(phases: phases)
        return state
    }

    private func vlq(_ value: Int) -> [UInt8] {
        var value = value
        var bytes = [UInt8(value & 0x7F)]
        value >>= 7
        while value > 0 {
            bytes.insert(UInt8(value & 0x7F) | 0x80, at: 0)
            value >>= 7
        }
        return bytes
    }

    /// Independent note reader for the click track written by the exporter.
    private func noteOns(in data: Data) -> [(tick: Int, note: UInt8, velocity: UInt8)] {
        let bytes = [UInt8](data)
        var position = 14
        var tracks: [Range<Int>] = []
        while position + 8 <= bytes.count {
            let length = bytes[(position + 4)..<(position + 8)].reduce(0) { $0 << 8 | Int($1) }
            tracks.append((position + 8)..<(position + 8 + length))
            position += 8 + length
        }
        guard tracks.count >= 2 else { return [] }

        var result: [(Int, UInt8, UInt8)] = []
        var index = tracks[1].lowerBound
        var tick = 0
        func readVLQ() -> Int {
            var value = 0
            while true {
                let byte = bytes[index]
                index += 1
                value = value << 7 | Int(byte & 0x7F)
                if byte & 0x80 == 0 { return value }
            }
        }
        while index < tracks[1].upperBound {
            tick += readVLQ()
            let status = bytes[index]
            index += 1
            if status == 0xFF {
                index += 1
                index += readVLQ()
            } else {
                let note = bytes[index], velocity = bytes[index + 1]
                index += 2
                if status == 0x99 { result.append((tick, note, velocity)) }
            }
        }
        return result
    }

    private func smf(format: Int = 0, division: Int = 480, tracks: [[UInt8]]) -> Data {
        var bytes = Array("MThd".utf8) + [0, 0, 0, 6, 0, UInt8(format), 0, UInt8(tracks.count), UInt8(division >> 8), UInt8(division & 0xFF)]
        for track in tracks {
            bytes += Array("MTrk".utf8)
            let count = track.count
            bytes += [UInt8(count >> 24), UInt8((count >> 16) & 0xFF), UInt8((count >> 8) & 0xFF), UInt8(count & 0xFF)]
            bytes += track
        }
        return Data(bytes)
    }

    private func tempoEvent(delta: Int, microseconds: Int) -> [UInt8] {
        vlq(delta) + [0xFF, 0x51, 0x03, UInt8(microseconds >> 16), UInt8((microseconds >> 8) & 0xFF), UInt8(microseconds & 0xFF)]
    }

    private func signatureEvent(delta: Int, numerator: Int, denominator: Int) -> [UInt8] {
        vlq(delta) + [0xFF, 0x58, 0x04, UInt8(numerator), UInt8(denominator.trailingZeroBitCount), 24, 8]
    }

    private func endOfTrack(delta: Int) -> [UInt8] {
        vlq(delta) + [0xFF, 0x2F, 0x00]
    }

    // MARK: Export

    func testExportWritesTempoSignatureAndLength() throws {
        let data = try StandardMIDIFile.export(state: plainState(), bars: 2)
        let info = try StandardMIDIFile.parse(data)

        XCTAssertEqual(info.format, 1)
        XCTAssertEqual(info.ticksPerQuarter, 480)
        XCTAssertEqual(info.tempos, [MIDITempoEvent(tick: 0, microsecondsPerQuarter: 500_000)])
        XCTAssertEqual(info.timeSignatures, [MIDITimeSignatureEvent(tick: 0, numerator: 4, denominator: 4)])
        XCTAssertEqual(info.lengthTicks, 3_840)
    }

    func testExportWritesGeneralMIDIClicksOnChannelTen() throws {
        let data = try StandardMIDIFile.export(state: plainState(), bars: 2)
        let notes = noteOns(in: data)

        XCTAssertEqual(notes.map(\.tick), (0..<8).map { $0 * 480 })
        XCTAssertEqual(notes.map(\.note), [34, 33, 33, 33, 34, 33, 33, 33])
        XCTAssertEqual(notes[0].velocity, 127)
        XCTAssertEqual(notes[1].velocity, 102)
    }

    func testExportWritesEveryPhaseOfAProgram() throws {
        let state = programState([
            phase(4, bars: 2, from: 120),
            phase(3, bars: 1, from: 90),
            phase(7, 8, bars: 2, from: 150)
        ])
        let info = try StandardMIDIFile.parse(try StandardMIDIFile.export(state: state, bars: 5))

        XCTAssertEqual(info.timeSignatures, [
            MIDITimeSignatureEvent(tick: 0, numerator: 4, denominator: 4),
            MIDITimeSignatureEvent(tick: 3_840, numerator: 3, denominator: 4),
            MIDITimeSignatureEvent(tick: 5_280, numerator: 7, denominator: 8)
        ])
        // 7/8 at 150 eighths per minute is 75 quarters per minute.
        XCTAssertEqual(info.tempos, [
            MIDITempoEvent(tick: 0, microsecondsPerQuarter: 500_000),
            MIDITempoEvent(tick: 3_840, microsecondsPerQuarter: 666_667),
            MIDITempoEvent(tick: 5_280, microsecondsPerQuarter: 800_000)
        ])
        XCTAssertEqual(info.lengthTicks, 3_840 + 1_440 + 2 * 7 * 240)
    }

    func testLinearPhaseWritesATempoEventPerBeat() throws {
        let state = programState([phase(4, bars: 1, from: 100, to: 120)])
        let info = try StandardMIDIFile.parse(try StandardMIDIFile.export(state: state, bars: 1))

        XCTAssertEqual(info.tempos.map(\.tick), [0, 480, 960, 1_440])
        XCTAssertEqual(info.tempos.map(\.microsecondsPerQuarter), [600_000, 571_429, 545_455, 521_739])
    }

    func testExportIsCappedAtTheProgramLength() throws {
        let state = programState([phase(4, bars: 2, from: 120)])
        let info = try StandardMIDIFile.parse(try StandardMIDIFile.export(state: state, bars: 50))

        XCTAssertEqual(info.lengthTicks, 3_840)
    }

    func testExportRejectsNonPowerOfTwoDenominators() {
        XCTAssertThrowsError(try StandardMIDIFile.export(state: plainState(unit: 3), bars: 1)) { error in
            XCTAssertEqual(error as? MIDIError, .unsupportedTimeSignature(denominator: 3))
        }
        XCTAssertThrowsError(try StandardMIDIFile.export(state: plainState(), bars: 0))
    }

    // MARK: Parse

    func testParseRejectsGarbageAndTruncatedFiles() {
        XCTAssertThrowsError(try StandardMIDIFile.parse(Data("not a midi file at all".utf8))) { error in
            XCTAssertEqual(error as? MIDIError, .notAMIDIFile)
        }

        let truncated = smf(tracks: [tempoEvent(delta: 0, microseconds: 500_000) + endOfTrack(delta: 0)]).prefix(30)
        XCTAssertThrowsError(try StandardMIDIFile.parse(Data(truncated)))
    }

    func testParseRejectsSMPTETiming() {
        let data = smf(division: 0xE728, tracks: [endOfTrack(delta: 0)])

        XCTAssertThrowsError(try StandardMIDIFile.parse(data)) { error in
            XCTAssertEqual(error as? MIDIError, .smpteTimingNotSupported)
        }
    }

    func testParseHandlesRunningStatus() throws {
        let track: [UInt8] = [0x00, 0x90, 0x3C, 0x40, 0x10, 0x3C, 0x00] + endOfTrack(delta: 0)
        let info = try StandardMIDIFile.parse(smf(tracks: [track]))

        XCTAssertEqual(info.lengthTicks, 16)
    }

    // MARK: Import

    func testSingleTempoAndSignatureSetThemDirectly() throws {
        let track = signatureEvent(delta: 0, numerator: 3, denominator: 4)
            + tempoEvent(delta: 0, microseconds: 500_000)
            + endOfTrack(delta: 1_440)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        XCTAssertEqual(result.content, .single(bpm: 120, timeSignature: TimeSignature(beatsPerMeasure: 3, beatUnit: 4)))
        XCTAssertTrue(result.warnings.isEmpty)
    }

    func testMissingTempoIsReportedInsteadOfAssumed() throws {
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [endOfTrack(delta: 1_920)])))

        XCTAssertEqual(result.content, .single(bpm: 120, timeSignature: TimeSignature(beatsPerMeasure: 4, beatUnit: 4)))
        XCTAssertEqual(result.warnings, [.noTempoInFile])
    }

    func testTempoOutsideTheAppRangeIsClamped() throws {
        let track = tempoEvent(delta: 0, microseconds: 5_000_000) + endOfTrack(delta: 1_920)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        guard case let .single(bpm, _) = result.content else { return XCTFail("expected a single tempo") }
        XCTAssertEqual(bpm, 20)
        XCTAssertEqual(result.warnings, [.bpmClamped(original: 12, applied: 20)])
    }

    func testTempoMapBecomesPhases() throws {
        let track = signatureEvent(delta: 0, numerator: 4, denominator: 4)
            + tempoEvent(delta: 0, microseconds: 500_000)         // 120 BPM
            + tempoEvent(delta: 3_840, microseconds: 600_000)      // bar 3: 100 BPM
            + signatureEvent(delta: 0, numerator: 3, denominator: 4)
            + endOfTrack(delta: 1_440 * 2)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        guard case let .program(program) = result.content else { return XCTFail("expected a program") }
        XCTAssertEqual(program.phases.map(\.bars), [2, 2])
        XCTAssertEqual(program.phases.map(\.timeSignature.beatsPerMeasure), [4, 3])
        XCTAssertEqual(program.phases.map(\.startBPM), [120, 100])
        XCTAssertEqual(program.phases.map(\.endBPM), [120, 100])
        XCTAssertTrue(result.warnings.isEmpty)
    }

    func testChangesBetweenBarLinesMoveToTheNearestBar() throws {
        let track = tempoEvent(delta: 0, microseconds: 500_000)
            + tempoEvent(delta: 2_000, microseconds: 600_000)    // 80 ticks into bar 2
            + endOfTrack(delta: 1_840)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        guard case let .program(program) = result.content else { return XCTFail("expected a program") }
        XCTAssertEqual(program.phases.map(\.bars), [1, 1])
        XCTAssertEqual(program.phases.map(\.startBPM), [120, 100])
        XCTAssertEqual(result.warnings, [.changesMovedToBarLines(count: 1)])
    }

    func testTooManyTempoChangesFallBackToTheFirstTempo() throws {
        var track = tempoEvent(delta: 0, microseconds: 500_000)
        for bar in 1...70 {
            track += tempoEvent(delta: 1_920, microseconds: bar.isMultiple(of: 2) ? 500_000 : 600_000)
        }
        track += endOfTrack(delta: 1_920)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        guard case let .single(bpm, _) = result.content else { return XCTFail("expected a single tempo") }
        XCTAssertEqual(bpm, 120)
        XCTAssertEqual(result.warnings, [.tooManyTempoChanges(count: 71)])
    }

    // MARK: Round trip

    func testExportedProgramImportsBackAsTheSamePhases() throws {
        let original = [
            phase(4, bars: 2, from: 120),
            phase(3, bars: 1, from: 90),
            phase(7, 8, bars: 2, from: 150)
        ]
        let data = try StandardMIDIFile.export(state: programState(original), bars: 5)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(data))

        guard case let .program(program) = result.content else { return XCTFail("expected a program") }
        XCTAssertEqual(program.phases.map(\.bars), original.map(\.bars))
        XCTAssertEqual(program.phases.map(\.timeSignature), original.map(\.timeSignature))
        for (imported, expected) in zip(program.phases, original) {
            XCTAssertEqual(imported.startBPM, expected.startBPM, accuracy: 0.001)
        }
        XCTAssertTrue(result.warnings.isEmpty)
    }

    func testExportedLinearPhaseImportsBackAsOneLinearPhase() throws {
        let original = [phase(4, bars: 8, from: 100, to: 110)]
        let data = try StandardMIDIFile.export(state: programState(original), bars: 8)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(data))

        guard case let .program(program) = result.content else { return XCTFail("expected a program") }
        XCTAssertEqual(program.phases.count, 1)
        XCTAssertEqual(program.phases[0].bars, 8)
        XCTAssertEqual(program.phases[0].startBPM, 100, accuracy: 0.001)
        XCTAssertEqual(program.phases[0].endBPM, 110, accuracy: 0.001)
    }

    func testLinearPhaseBetweenConstantPhasesRoundTrips() throws {
        let original = [
            phase(4, bars: 2, from: 90),
            phase(4, bars: 6, from: 100, to: 130),
            phase(3, bars: 2, from: 120)
        ]
        let data = try StandardMIDIFile.export(state: programState(original), bars: 10)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(data))

        guard case let .program(program) = result.content else { return XCTFail("expected a program") }
        XCTAssertEqual(program.phases.map(\.bars), [2, 6, 2])
        XCTAssertEqual(program.phases.map(\.isLinear), [false, true, false])
        XCTAssertEqual(program.phases[1].startBPM, 100, accuracy: 0.001)
        XCTAssertEqual(program.phases[1].endBPM, 130, accuracy: 0.001)
    }

    func testSingleTempoFileReportsItsLengthInBars() throws {
        let track = tempoEvent(delta: 0, microseconds: 500_000) + endOfTrack(delta: 3 * 1_920)
        let result = MIDIImport.result(from: try StandardMIDIFile.parse(smf(tracks: [track])))

        guard case .single = result.content else { return XCTFail("expected a single tempo") }
        XCTAssertEqual(result.lengthBars, 3)
    }

    func testParserSurvivesDamagedFiles() throws {
        let valid = try StandardMIDIFile.export(
            state: programState([phase(4, bars: 2, from: 100, to: 120), phase(3, bars: 2, from: 90)]),
            bars: 4
        )
        var generator = SystemRandomNumberGenerator()

        // Every truncation.
        for length in 0..<valid.count {
            _ = try? StandardMIDIFile.parse(valid.prefix(length))
        }
        // Random byte damage; whatever parses must also import without trapping.
        for _ in 0..<1_000 {
            var bytes = [UInt8](valid)
            for _ in 0..<Int.random(in: 1...6, using: &generator) {
                bytes[Int.random(in: 0..<bytes.count, using: &generator)] = UInt8.random(in: 0...255, using: &generator)
            }
            if let info = try? StandardMIDIFile.parse(Data(bytes)) {
                _ = MIDIImport.result(from: info)
            }
        }
    }
}
