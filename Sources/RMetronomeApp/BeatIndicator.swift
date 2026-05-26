import SwiftUI

struct BeatIndicator: View {
    var mode: PendulumMode
    var timing: AppPlaybackTiming
    var beatsPerMeasure: Int
    var polyrhythmBeats: Int
    var showsPolyrhythm: Bool
    var isPlaying: Bool

    var body: some View {
        switch mode {
        case .swing:
            VStack(spacing: 12) {
                movingSquare(color: .blue, beatPosition: timing.beatPosition)

                if showsPolyrhythm {
                    movingSquare(color: .red, beatPosition: timing.polyrhythmBeatPosition ?? 0)
                }
            }
        case .blink:
            HStack(spacing: 0) {
                blinkBar(color: .blue, beatPosition: timing.beatPosition)

                if showsPolyrhythm {
                    blinkBar(color: .red, beatPosition: timing.polyrhythmBeatPosition ?? 0)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        case .clock:
            clockFace()
        }
    }

    private func movingSquare(color: Color, beatPosition: Double) -> some View {
        GeometryReader { geometry in
            let size = 30.0
            let travel = max(0, geometry.size.width - size)
            let beatIndex = floor(beatPosition)
            let beatProgress = isPlaying ? beatPosition - beatIndex : 0
            let position = Int(beatIndex).isMultiple(of: 2) ? beatProgress : 1.0 - beatProgress

            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: size, height: size)
                .offset(x: travel * position)
        }
        .frame(height: 30)
    }

    private func blinkBar(color: Color, beatPosition: Double) -> some View {
        let beatPhase = isPlaying ? beatPosition - floor(beatPosition) : 0
        let intensity = isPlaying ? max(0.18, 1.0 - beatPhase * 3.5) : 0.18

        return Rectangle()
            .fill(color.opacity(intensity))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func clockFace() -> some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let center = CGPoint(x: geometry.size.width / 2.0, y: geometry.size.height / 2.0)
            let outerRadius = size * 0.42
            let innerRadius = size * 0.27
            let measurePhase = isPlaying ? timing.measurePosition - floor(timing.measurePosition) : 0
            let angle = measurePhase * .pi * 2.0 - .pi / 2.0
            let handEnd = CGPoint(
                x: center.x + cos(angle) * outerRadius,
                y: center.y + sin(angle) * outerRadius
            )

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.82), lineWidth: 2)
                    .frame(width: outerRadius * 2.0, height: outerRadius * 2.0)
                    .position(center)

                if showsPolyrhythm {
                    Circle()
                        .stroke(Color.white.opacity(0.7), lineWidth: 2)
                        .frame(width: innerRadius * 2.0, height: innerRadius * 2.0)
                        .position(center)
                }

                ForEach(0..<max(beatsPerMeasure, 1), id: \.self) { index in
                    clockDot(
                        index: index,
                        count: max(beatsPerMeasure, 1),
                        radius: outerRadius,
                        center: center,
                        color: .blue,
                        beatPosition: timing.beatPosition
                    )
                }

                if showsPolyrhythm {
                    ForEach(0..<max(polyrhythmBeats, 1), id: \.self) { index in
                        clockDot(
                            index: index,
                            count: max(polyrhythmBeats, 1),
                            radius: innerRadius,
                            center: center,
                            color: .red,
                            beatPosition: timing.polyrhythmBeatPosition ?? 0
                        )
                    }
                }

                Path { path in
                    path.move(to: center)
                    path.addLine(to: handEnd)
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))

                Circle()
                    .fill(Color.white)
                    .frame(width: 7, height: 7)
                    .position(center)
            }
        }
    }

    private func clockDot(
        index: Int,
        count: Int,
        radius: Double,
        center: CGPoint,
        color: Color,
        beatPosition: Double
    ) -> some View {
        let dotAngle = Double(index) / Double(max(count, 1)) * .pi * 2.0 - .pi / 2.0
        let point = CGPoint(
            x: center.x + cos(dotAngle) * radius,
            y: center.y + sin(dotAngle) * radius
        )
        let beatIndex = Int(floor(beatPosition)).modulo(max(count, 1))
        let beatProgress = isPlaying ? beatPosition - floor(beatPosition) : 0.0
        let active = isPlaying && beatIndex == index
        let decayBeatLength = max(0.001, 0.5 * timing.bpm / 60.0)
        let pulseProgress = active ? min(1.0, beatProgress / decayBeatLength) : 1.0
        let activeFraction = 1.0 - pulseProgress
        let dotSize = 16.0 + (10.0 * activeFraction)
        let justStartedBeat = active && beatProgress < 0.01

        return Circle()
            .fill(color)
            .frame(width: dotSize, height: dotSize)
            .shadow(color: activeFraction > 0 ? color.opacity(0.65) : .clear, radius: 8)
            .position(point)
            .transaction { transaction in
                transaction.animation = justStartedBeat
                    ? .easeIn(duration: 0)
                    : .easeOut(duration: 0.25)
            }
    }
}

extension Int {
    func modulo(_ divisor: Int) -> Int {
        guard divisor > 0 else { return 0 }
        let remainder = self % divisor
        return remainder >= 0 ? remainder : remainder + divisor
    }
}
