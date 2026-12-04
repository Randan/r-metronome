import AVFoundation
import Foundation

public extension MetronomeScheduler {
    /// Sample time at which `bars` whole measures have elapsed. For a phase
    /// program the count is capped at the program length.
    func sampleTime(atBarBoundary bars: Int) -> Int64 {
        let bars = max(0, bars)
        if let timeline {
            return sampleTime(forBeat: Int64(timeline.measureStartBeat[min(bars, timeline.measureCount)]))
        }
        return sampleTime(forBeat: Int64(bars) * Int64(state.pattern.beats.count))
    }

    /// Number of bars in the active phase program, or `nil` when playback has no end.
    var programBarCount: Int? {
        timeline?.measureCount
    }
}

/// Length helpers shared by the export UI and the exporters.
public enum ExportLength {
    private static func scheduler(for state: MetronomeState, sampleRate: Double) -> MetronomeScheduler {
        var state = state
        state.isPlaying = true
        return MetronomeScheduler(sampleRate: sampleRate, startSampleTime: 0, state: state)
    }

    /// Most bars that can be exported, or `nil` when the state has no end.
    public static func maximumBars(for state: MetronomeState) -> Int? {
        guard let program = state.phaseProgram, !program.isEmpty else { return nil }
        return program.totalBars
    }

    public static func seconds(forBars bars: Int, state: MetronomeState, sampleRate: Double = OfflineRenderer.sampleRate) -> Double {
        let scheduler = scheduler(for: state, sampleRate: sampleRate)
        return Double(scheduler.sampleTime(atBarBoundary: bars)) / sampleRate
    }

    /// Smallest whole number of bars that lasts at least `seconds`
    /// (110.5 bars of material gives 111).
    public static func bars(forSeconds seconds: Double, state: MetronomeState, sampleRate: Double = OfflineRenderer.sampleRate) -> Int {
        let scheduler = scheduler(for: state, sampleRate: sampleRate)
        let target = max(0, seconds) * sampleRate - 0.5
        let limit = maximumBars(for: state) ?? 100_000

        func samples(_ bars: Int) -> Double { Double(scheduler.sampleTime(atBarBoundary: bars)) }

        var high = 1
        while high < limit, samples(high) < target {
            high = min(limit, high * 2)
        }
        var low = 1
        while low < high {
            let middle = (low + high) / 2
            if samples(middle) >= target {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}

public enum OfflineRenderer {
    public static let sampleRate = 48_000.0
    public static let blockFrames = 1 << 16

    public enum RenderError: Error, Equatable {
        case noBars
        case cannotCreateFile(String)
    }

    /// Total frames of `bars` whole measures.
    public static func frameCount(forBars bars: Int, state: MetronomeState, sampleRate: Double = sampleRate) -> Int {
        var state = state
        state.isPlaying = true
        let scheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: 0, state: state)
        return Int(scheduler.sampleTime(atBarBoundary: bars))
    }

    /// Renders the whole clip into memory. Meant for short clips and tests;
    /// `writeWAV` streams block by block.
    public static func render(bars: Int, state: MetronomeState, sampleRate: Double = sampleRate) throws -> [[Float]] {
        var channels: [[Float]] = [[], []]
        try renderBlocks(bars: bars, state: state, sampleRate: sampleRate) { left, right in
            channels[0] += left
            channels[1] += right
        }
        return channels
    }

    /// Writes a 24-bit stereo WAV that lasts exactly `bars` measures. Click
    /// tails that run past the end are cut.
    public static func writeWAV(bars: Int, state: MetronomeState, to url: URL, sampleRate: Double = sampleRate) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let file: AVAudioFile
        do {
            file = try AVAudioFile(
                forWriting: url,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
        } catch {
            throw RenderError.cannotCreateFile(error.localizedDescription)
        }

        try renderBlocks(bars: bars, state: state, sampleRate: sampleRate) { left, right in
            guard
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(left.count)),
                let data = buffer.floatChannelData
            else { return }
            buffer.frameLength = AVAudioFrameCount(left.count)
            left.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: left.count) }
            right.withUnsafeBufferPointer { data[1].update(from: $0.baseAddress!, count: right.count) }
            try file.write(from: buffer)
        }
    }

    private static func renderBlocks(
        bars: Int,
        state: MetronomeState,
        sampleRate: Double,
        emit: ([Float], [Float]) throws -> Void
    ) throws {
        guard bars > 0 else { throw RenderError.noBars }

        var state = state
        state.isPlaying = true
        let scheduler = MetronomeScheduler(sampleRate: sampleRate, startSampleTime: 0, state: state)
        let totalFrames = Int(scheduler.sampleTime(atBarBoundary: bars))
        guard totalFrames > 0 else { throw RenderError.noBars }

        let generator = ClickGenerator(sampleRate: sampleRate, layerSounds: state.layerSounds)
        let longestClick = ClickEvent.Layer.allCases.map { Int(generator.buffer(for: $0).frameLength) }.max() ?? 0
        let gains = state.layerGains

        func gain(for layer: ClickEvent.Layer) -> Float {
            switch layer {
            case .accent: gains.accent
            case .normal: gains.normal
            case .subdivision: gains.subdivision
            case .polyrhythm: gains.polyrhythm
            }
        }

        var blockStart = 0
        while blockStart < totalFrames {
            let blockLength = min(blockFrames, totalFrames - blockStart)
            var left = [Float](repeating: 0, count: blockLength)
            var right = [Float](repeating: 0, count: blockLength)

            // Events that started before the block can still be ringing into it.
            let events = scheduler.events(
                from: Int64(blockStart - longestClick),
                through: Int64(blockStart + blockLength - 1)
            )

            for event in events {
                let buffer = generator.buffer(for: event.layer)
                guard let channels = buffer.floatChannelData else { continue }
                let eventFrame = Int(event.sampleTime)
                let firstFrame = max(eventFrame, blockStart)
                let lastFrame = min(eventFrame + Int(buffer.frameLength), blockStart + blockLength)
                guard firstFrame < lastFrame else { continue }

                let volume = gain(for: event.layer)
                let rightChannel = Int(buffer.format.channelCount) > 1 ? 1 : 0
                for frame in firstFrame..<lastFrame {
                    let sourceFrame = frame - eventFrame
                    left[frame - blockStart] += channels[0][sourceFrame] * volume
                    right[frame - blockStart] += channels[rightChannel][sourceFrame] * volume
                }
            }

            for index in 0..<blockLength {
                left[index] = min(max(left[index], -1), 1)
                right[index] = min(max(right[index], -1), 1)
            }

            try emit(left, right)
            blockStart += blockLength
        }
    }
}
