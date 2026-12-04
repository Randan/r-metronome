import XCTest
@testable import RMetronomeCore

final class PhaseProgramTests: XCTestCase {
    private let sampleRate = 48_000.0

    private func state(
        _ phases: [TempoPhase],
        subdivision: Subdivision = .none,
        muteTrainer: MuteTrainer? = nil,
        polyrhythm: PolyrhythmSettings? = nil
    ) -> MetronomeState {
        MetronomeState(
            bpm: phases.first?.startBPM ?? 120,
            timeSignature: phases.first?.timeSignature ?? TimeSignature(beatsPerMeasure: 4, beatUnit: 4),
            pattern: .regular(beatsPerMeasure: phases.first?.timeSignature.beatsPerMeasure ?? 4),
            subdivision: subdivision,
            muteTrainer: muteTrainer,
            polyrhythm: polyrhythm,
            phaseProgram: PhaseProgram(phases: phases),
            isPlaying: true
        )
    }

    private func scheduler(_ state: MetronomeState) -> MetronomeScheduler {
        MetronomeScheduler(sampleRate: sampleRate, startSampleTime: 0, state: state)
    }

    private func phase(_ beats: Int, _ unit: Int = 4, bars: Int, from start: Double, to end: Double? = nil) -> TempoPhase {
        TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: beats, beatUnit: unit), bars: bars, startBPM: start, endBPM: end)
    }

    func testConstantPhaseMatchesPlainTempoAndStopsAtProgramEnd() {
        let scheduler = scheduler(state([phase(4, bars: 2, from: 120)]))

        let events = scheduler.events(from: 0, through: 10_000_000)

        XCTAssertEqual(events.map(\.sampleTime), (0..<8).map { Int64($0 * 24_000) })
        XCTAssertEqual(events.map(\.layer), [.accent, .normal, .normal, .normal, .accent, .normal, .normal, .normal])
        XCTAssertEqual(scheduler.programEndSampleTime, 192_000)
    }

    func testLinearPhaseChangesTempoOnEveryBeat() {
        // 4 beats, 100 -> 120: beats play at 100, 105, 110, 115 BPM.
        let program = PhaseProgram(phases: [phase(4, bars: 1, from: 100, to: 120)])
        let timeline = program.timeline

        XCTAssertEqual(timeline.beatBPM, [100, 105, 110, 115])
        XCTAssertEqual(timeline.beatStartSeconds[1], 0.6, accuracy: 1e-12)
        XCTAssertEqual(timeline.beatStartSeconds[2], 0.6 + 60.0 / 105.0, accuracy: 1e-12)
        let beatSeconds: [Double] = [100.0, 105.0, 110.0, 115.0].map { 60.0 / $0 }
        let expectedTotal: Double = beatSeconds.reduce(0, +)
        XCTAssertEqual(timeline.totalSeconds, expectedTotal, accuracy: 1e-12)

        let events = scheduler(state(program.phases)).events(from: 0, through: 1_000_000)
        let expected = (0..<4).map { Int64((timeline.beatStartSeconds[$0] * sampleRate).rounded()) }
        XCTAssertEqual(events.map(\.sampleTime), expected)
    }

    func testPhasesCanChangeTimeSignature() {
        let scheduler = scheduler(state([
            phase(4, bars: 1, from: 120),
            phase(3, bars: 2, from: 60)
        ]))

        let events = scheduler.events(from: 0, through: 10_000_000)
        let accents = events.filter { $0.layer == .accent }.map(\.beatIndex)

        XCTAssertEqual(accents, [0, 4, 7])
        XCTAssertEqual(events.count, 10)
        // 4 beats at 120 BPM (2 s), then 3 beats per bar at 60 BPM.
        XCTAssertEqual(events[4].sampleTime, 96_000)
        XCTAssertEqual(events[5].sampleTime, 96_000 + 48_000)
        XCTAssertEqual(scheduler.programEndSampleTime, 96_000 + 6 * 48_000)
    }

    func testMuteTrainerUsesGlobalMeasureIndexAcrossPhases() {
        let scheduler = scheduler(state(
            [phase(2, bars: 1, from: 120), phase(4, bars: 2, from: 120)],
            muteTrainer: .everyOtherMeasure
        ))

        let events = scheduler.events(from: 0, through: 10_000_000)

        // Measure 1 (the first bar of the second phase) is muted.
        XCTAssertEqual(events.map(\.beatIndex), [0, 1, 6, 7, 8, 9])
    }

    func testSubdivisionsFollowEachBeatsOwnLength() {
        let scheduler = scheduler(state([phase(2, bars: 1, from: 60, to: 120)], subdivision: .eighths))

        let events = scheduler.events(from: 0, through: 1_000_000)

        // Beats play at 60 and 90 BPM: 1 s and 2/3 s long.
        let expectedSamples: [Int64] = [0, 24_000, 48_000, 64_000]
        XCTAssertEqual(events.map(\.sampleTime), expectedSamples)
        XCTAssertEqual(events.map(\.layer), [.accent, .subdivision, .normal, .subdivision])
    }

    func testPositionsAndTempoFollowTheProgram() {
        let scheduler = scheduler(state([phase(4, bars: 4, from: 120)]))

        let sample = Int64(2.0 * sampleRate) + 24_000 * 2   // one bar plus two beats
        XCTAssertEqual(scheduler.bpm(atSampleTime: sample), 120)
        XCTAssertEqual(scheduler.measurePosition(atSampleTime: sample), 1.5, accuracy: 1e-9)
        XCTAssertEqual(scheduler.beatPosition(atSampleTime: sample), 6, accuracy: 1e-9)
    }

    func testLockedPolyrhythmFollowsVariableMeasures() {
        let scheduler = scheduler(state(
            [phase(4, bars: 1, from: 60), phase(2, bars: 1, from: 60)],
            polyrhythm: .overPrimaryMeasure(beats: 3)
        ))

        let events = scheduler.events(from: 0, through: 10_000_000).filter { $0.layer == .polyrhythm }

        // Measure 0 lasts 4 s, measure 1 lasts 2 s; three clicks each.
        let expectedSamples: [Int64] = [0, 64_000, 128_000, 192_000, 224_000, 256_000]
        XCTAssertEqual(events.map(\.sampleTime), expectedSamples)
    }

    func testBarsCoveringSecondsRoundUp() {
        // One 4/4 bar at 120 BPM lasts 2 s: 221 s is 110.5 bars.
        let timeline = PhaseProgram(phases: [phase(4, bars: 200, from: 120)]).timeline

        XCTAssertEqual(timeline.bars(coveringSeconds: 221), 111)
        XCTAssertEqual(timeline.bars(coveringSeconds: 222), 111)
        XCTAssertEqual(timeline.bars(coveringSeconds: 222.01), 112)
        XCTAssertEqual(timeline.bars(coveringSeconds: 0.1), 1)
        XCTAssertEqual(timeline.seconds(forBars: 111), 222, accuracy: 1e-9)
        XCTAssertNil(timeline.bars(coveringSeconds: 401))
    }

    func testEmptyProgramFallsBackToPlainTempo() {
        var state = state([phase(4, bars: 1, from: 120)])
        state.phaseProgram = PhaseProgram(phases: [])

        let events = scheduler(state).events(from: 0, through: 48_000)

        XCTAssertEqual(events.map(\.sampleTime), [0, 24_000, 48_000])
    }

    func testProgramSurvivesCodingAndOldSessionsStillDecode() throws {
        let original = state([phase(7, 8, bars: 3, from: 100, to: 130)])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MetronomeState.self, from: data)

        XCTAssertEqual(decoded, original)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "phaseProgram")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(MetronomeState.self, from: legacyData)

        XCTAssertNil(legacy.phaseProgram)
    }
}
