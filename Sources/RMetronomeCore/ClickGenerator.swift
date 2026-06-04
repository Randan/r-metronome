import AVFoundation
import Foundation

public final class ClickGenerator {
    public struct Buffers {
        public let accent: AVAudioPCMBuffer
        public let normal: AVAudioPCMBuffer
        public let subdivision: AVAudioPCMBuffer
        public let polyrhythm: AVAudioPCMBuffer
    }

    public let format: AVAudioFormat
    public private(set) var buffers: Buffers

    public init(sampleRate: Double, channelCount: AVAudioChannelCount = 2, layerSounds: LayerSounds = .default) {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: channelCount,
            interleaved: false
        ) else {
            fatalError("Unable to create click audio format")
        }

        self.format = format
        self.buffers = Self.makeBuffers(format: format, layerSounds: layerSounds)
    }

    public func updateSounds(_ layerSounds: LayerSounds) {
        buffers = Self.makeBuffers(format: format, layerSounds: layerSounds)
    }

    public func buffer(for layer: ClickEvent.Layer) -> AVAudioPCMBuffer {
        switch layer {
        case .accent:
            buffers.accent
        case .normal:
            buffers.normal
        case .subdivision:
            buffers.subdivision
        case .polyrhythm:
            buffers.polyrhythm
        }
    }

    private static func makeBuffers(format: AVAudioFormat, layerSounds: LayerSounds) -> Buffers {
        Buffers(
            accent: makeSound(layerSounds.accent, format: format),
            normal: makeSound(layerSounds.normal, format: format),
            subdivision: makeSound(layerSounds.subdivision, format: format),
            polyrhythm: makeSound(layerSounds.polyrhythm, format: format)
        )
    }

    private static func makeSound(_ sound: MetronomeSound, format: AVAudioFormat) -> AVAudioPCMBuffer {
        switch sound {
        case .click:
            makeClick(format: format, frequency: 1100, duration: 0.016, gain: 0.65)
        case .woodblock:
            makePercussiveTone(format: format, frequency: 950, duration: 0.035, gain: 0.78, noiseMix: 0.20, decay: 95)
        case .cowbell:
            makeDualTone(format: format, firstFrequency: 540, secondFrequency: 810, duration: 0.070, gain: 0.64, decay: 42)
        case .beep:
            makeSquareTone(format: format, frequency: 1350, duration: 0.045, gain: 0.55, decay: 55)
        case .clave:
            makePercussiveTone(format: format, frequency: 1700, duration: 0.026, gain: 0.76, noiseMix: 0.08, decay: 110)
        case .rimshot:
            makePercussiveTone(format: format, frequency: 1250, duration: 0.020, gain: 0.85, noiseMix: 0.45, decay: 150)
        case .hiHat:
            makeNoise(format: format, duration: 0.030, gain: 0.52, decay: 125)
        case .bell:
            makeDualTone(format: format, firstFrequency: 1560, secondFrequency: 2340, duration: 0.090, gain: 0.65, decay: 34)
        case .shaker:
            makeNoise(format: format, duration: 0.045, gain: 0.35, decay: 70)
        }
    }

    private static func makeClick(format: AVAudioFormat, frequency: Double, duration: Double, gain: Float) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount((format.sampleRate * duration).rounded(.up))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            fatalError("Unable to allocate click buffer")
        }
        buffer.frameLength = frameCount

        let channels = Int(format.channelCount)
        let frames = Int(frameCount)
        for channel in 0..<channels {
            guard let channelData = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<frames {
                let t = Double(frame) / format.sampleRate
                let envelope = exp(-t * 180.0)
                channelData[frame] = gain * Float(sin(2.0 * .pi * frequency * t) * envelope)
            }
        }

        return buffer
    }

    private static func makePercussiveTone(
        format: AVAudioFormat,
        frequency: Double,
        duration: Double,
        gain: Float,
        noiseMix: Double,
        decay: Double
    ) -> AVAudioPCMBuffer {
        makeBuffer(format: format, duration: duration) { t, frame in
            let tone = sin(2.0 * .pi * frequency * t)
            let noise = deterministicNoise(frame)
            let envelope = exp(-t * decay)
            return gain * Float(((1.0 - noiseMix) * tone + noiseMix * noise) * envelope)
        }
    }

    private static func makeDualTone(
        format: AVAudioFormat,
        firstFrequency: Double,
        secondFrequency: Double,
        duration: Double,
        gain: Float,
        decay: Double
    ) -> AVAudioPCMBuffer {
        makeBuffer(format: format, duration: duration) { t, _ in
            let tone = 0.55 * sin(2.0 * .pi * firstFrequency * t) + 0.45 * sin(2.0 * .pi * secondFrequency * t)
            let envelope = exp(-t * decay)
            return gain * Float(tone * envelope)
        }
    }

    private static func makeSquareTone(
        format: AVAudioFormat,
        frequency: Double,
        duration: Double,
        gain: Float,
        decay: Double
    ) -> AVAudioPCMBuffer {
        makeBuffer(format: format, duration: duration) { t, _ in
            let tone = sin(2.0 * .pi * frequency * t) >= 0 ? 1.0 : -1.0
            let envelope = exp(-t * decay)
            return gain * Float(tone * envelope)
        }
    }

    private static func makeNoise(format: AVAudioFormat, duration: Double, gain: Float, decay: Double) -> AVAudioPCMBuffer {
        makeBuffer(format: format, duration: duration) { t, frame in
            let envelope = exp(-t * decay)
            return gain * Float(deterministicNoise(frame) * envelope)
        }
    }

    private static func makeBuffer(
        format: AVAudioFormat,
        duration: Double,
        sample: (Double, Int) -> Float
    ) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount((format.sampleRate * duration).rounded(.up))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            fatalError("Unable to allocate click buffer")
        }
        buffer.frameLength = frameCount

        let channels = Int(format.channelCount)
        let frames = Int(frameCount)
        for channel in 0..<channels {
            guard let channelData = buffer.floatChannelData?[channel] else { continue }
            for frame in 0..<frames {
                channelData[frame] = sample(Double(frame) / format.sampleRate, frame)
            }
        }

        return buffer
    }

    private static func deterministicNoise(_ frame: Int) -> Double {
        let value = sin(Double(frame * 12_989 + 78_233)) * 43_758.5453
        return (value - floor(value)) * 2.0 - 1.0
    }
}
