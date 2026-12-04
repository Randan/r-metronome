import AVFoundation
import XCTest
@testable import RMetronomeCore

final class OfflineRendererTests: XCTestCase {
    private func plainState(bpm: Double = 120, beats: Int = 4) -> MetronomeState {
        MetronomeState(
            bpm: bpm,
            timeSignature: TimeSignature(beatsPerMeasure: beats, beatUnit: 4),
            pattern: .regular(beatsPerMeasure: beats),
            isPlaying: true
        )
    }

    func testFrameCountIsExactlyTheRequestedBars() {
        // 4 bars of 4/4 at 120 BPM last 8 s.
        XCTAssertEqual(OfflineRenderer.frameCount(forBars: 4, state: plainState()), 384_000)
    }

    func testClicksLandOnTheSchedulerSamples() throws {
        let state = plainState()
        let samples = try OfflineRenderer.render(bars: 2, state: state)
        let scheduler = MetronomeScheduler(sampleRate: OfflineRenderer.sampleRate, startSampleTime: 0, state: state)
        let events = scheduler.events(from: 0, through: Int64(samples[0].count - 1))

        XCTAssertEqual(samples[0].count, 192_000)
        XCTAssertEqual(events.count, 8)
        for event in events {
            let start = Int(event.sampleTime)
            let after = samples[0][start..<(start + 64)].map(abs).max() ?? 0
            XCTAssertGreaterThan(after, 0, "no click at \(start)")
            if start >= 64 {
                let before = samples[0][(start - 64)..<start].map(abs).max() ?? 0
                XCTAssertEqual(before, 0, "sound before click at \(start)")
            }
        }
    }

    func testClickRingingAcrossABlockBoundaryIsContinuous() throws {
        // Second beat lands at frame 65_500, so its click straddles the
        // 65_536 frame block boundary.
        let bpm = 60.0 * OfflineRenderer.sampleRate / 32_750
        let state = plainState(bpm: bpm)
        let samples = try OfflineRenderer.render(bars: 1, state: state)

        let generator = ClickGenerator(sampleRate: OfflineRenderer.sampleRate, layerSounds: state.layerSounds)
        let reference = generator.buffer(for: .normal)
        let expectedGain = state.layerGains.normal
        let channel = try XCTUnwrap(reference.floatChannelData)[0]

        XCTAssertGreaterThan(Int(reference.frameLength), 65_536 - 65_500)
        for offset in 0..<Int(reference.frameLength) {
            XCTAssertEqual(samples[0][65_500 + offset], channel[offset] * expectedGain, accuracy: 1e-6, "offset \(offset)")
        }
    }

    func testWAVHas24BitStereoAtExpectedLength() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("render-test-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        try OfflineRenderer.writeWAV(bars: 4, state: plainState(), to: url)

        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.fileFormat.sampleRate, 48_000)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertEqual(file.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 24)
        XCTAssertEqual(file.length, 384_000)

        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1_000))
        try file.read(into: buffer, frameCount: 1_000)
        let peak = (0..<1_000).map { abs(try! XCTUnwrap(buffer.floatChannelData)[0][$0]) }.max() ?? 0
        XCTAssertGreaterThan(peak, 0.1)
    }

    func testRendersAPhaseProgramToItsExactLength() throws {
        let program = PhaseProgram(phases: [
            TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: 4, beatUnit: 4), bars: 2, startBPM: 120),
            TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: 3, beatUnit: 4), bars: 1, startBPM: 60)
        ])
        var state = plainState()
        state.phaseProgram = program

        let samples = try OfflineRenderer.render(bars: program.totalBars, state: state)

        // 2 bars of 4 beats at 120 BPM (4 s) plus one 3-beat bar at 60 BPM (3 s).
        XCTAssertEqual(samples[0].count, 7 * 48_000)
        XCTAssertEqual(ExportLength.maximumBars(for: state), 3)
    }

    func testBarsForSecondsRoundsUpToWholeBars() {
        let state = plainState()   // 2 s per bar

        XCTAssertEqual(ExportLength.bars(forSeconds: 221, state: state), 111)
        XCTAssertEqual(ExportLength.bars(forSeconds: 222, state: state), 111)
        XCTAssertEqual(ExportLength.bars(forSeconds: 222.01, state: state), 112)
        XCTAssertEqual(ExportLength.bars(forSeconds: 0, state: state), 1)
        XCTAssertEqual(ExportLength.seconds(forBars: 111, state: state), 222, accuracy: 1e-6)
    }

    func testBarsForSecondsWorksWithTempoRamp() {
        var state = plainState()
        state.tempoRamp = TempoRamp(bpmStep: 10, everyMeasures: 1, maximumBPM: 240)

        let target = 30.0
        let bars = ExportLength.bars(forSeconds: target, state: state)

        XCTAssertGreaterThanOrEqual(ExportLength.seconds(forBars: bars, state: state), target - 1e-6)
        XCTAssertLessThan(ExportLength.seconds(forBars: bars - 1, state: state), target)
    }

    func testBarsForSecondsIsCappedByTheProgram() {
        var state = plainState()
        state.phaseProgram = PhaseProgram(phases: [
            TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: 4, beatUnit: 4), bars: 3, startBPM: 120)
        ])

        XCTAssertEqual(ExportLength.bars(forSeconds: 1_000, state: state), 3)
    }
}
