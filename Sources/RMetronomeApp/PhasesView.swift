import RMetronomeCore
import SwiftUI

struct PhasesPanel: View {
    var viewModel: MetronomeViewModel

    private static let beatUnits = [1, 2, 4, 8, 16, 32]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(L.usePhaseProgram)
                    .foregroundStyle(.secondary)
                Toggle("", isOn: enabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                Spacer()
                progressText
            }

            Text(L.phasesHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if viewModel.phases.isEmpty {
                Text(L.noPhases)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(viewModel.phases.enumerated()), id: \.element.id) { index, phase in
                        phaseCard(index: index, phase: phase)
                    }
                }
                .disabled(!viewModel.phasesEnabled)
                .opacity(viewModel.phasesEnabled ? 1 : 0.55)
            }

            HStack {
                Button {
                    viewModel.addPhase()
                } label: {
                    Label(L.addPhase, systemImage: "plus")
                }

                Spacer()

                Text(L.programSummary(viewModel.phaseTotalBars, Self.durationText(viewModel.phaseTotalSeconds)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private var progressText: some View {
        if viewModel.isPlaying, viewModel.activePhaseProgram != nil {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                if let progress = viewModel.phaseProgress(atMeasurePosition: viewModel.currentPlaybackTiming().measurePosition) {
                    Text(L.phaseProgress(progress.phaseIndex + 1, progress.phaseCount, progress.barInPhase, progress.barsInPhase))
                        .font(.caption)
                        .foregroundStyle(Color.appAccent)
                        .monospacedDigit()
                }
            }
        }
    }

    private func phaseCard(index: Int, phase: TempoPhase) -> some View {
        let binding = binding(for: phase.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(L.phaseNumber(index + 1))
                    .fontWeight(.semibold)
                    .frame(width: 64, alignment: .leading)

                Stepper(value: beatsBinding(binding), in: 1...16, step: 1) {
                    Text("\(phase.timeSignature.beatsPerMeasure)")
                        .monospacedDigit()
                        .frame(width: 24, alignment: .trailing)
                }
                .frame(width: 74)

                Text("/")
                    .foregroundStyle(.secondary)

                Stepper {
                    Text("\(phase.timeSignature.beatUnit)")
                        .monospacedDigit()
                        .frame(width: 24, alignment: .trailing)
                } onIncrement: {
                    shiftBeatUnit(binding, by: 1)
                } onDecrement: {
                    shiftBeatUnit(binding, by: -1)
                }
                .frame(width: 74)

                Text(L.bars)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)

                Stepper(value: barsBinding(binding), in: 1...999, step: 1) {
                    Text("\(phase.bars)")
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }

                Spacer(minLength: 0)

                rowMenu(index: index, id: phase.id)
            }

            HStack(spacing: 12) {
                Text(L.phaseStart)
                    .foregroundStyle(.secondary)
                    .frame(width: 64, alignment: .leading)

                Stepper(value: startBinding(binding), in: 20...300, step: 1) {
                    Text("\(Int(phase.startBPM.rounded()))")
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }
                .frame(width: 92)

                Toggle(L.linear, isOn: linearBinding(binding))
                    .toggleStyle(.checkbox)

                Text(L.phaseEnd)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)

                Stepper(value: endBinding(binding), in: 20...300, step: 1) {
                    Text("\(Int(phase.endBPM.rounded()))")
                        .monospacedDigit()
                        .frame(width: 36, alignment: .trailing)
                }
                .frame(width: 92)
                .disabled(!phase.isLinear)
                .opacity(phase.isLinear ? 1 : 0.45)

                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func rowMenu(index: Int, id: UUID) -> some View {
        HStack(spacing: 2) {
            iconButton("chevron.up", help: L.moveUp) { viewModel.movePhase(id, by: -1) }
                .disabled(index == 0)
            iconButton("plus.square.on.square", help: L.duplicate) { viewModel.duplicatePhase(id) }
            iconButton("trash", help: L.delete, tint: .red) { viewModel.deletePhase(id) }
            iconButton("chevron.down", help: L.moveDown) { viewModel.movePhase(id, by: 1) }
                .disabled(index == viewModel.phases.count - 1)
        }
    }

    private func iconButton(
        _ systemImage: String,
        help: String,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint ?? .secondary)
        .help(help)
    }

    // MARK: - Bindings

    private var enabledBinding: Binding<Bool> {
        Binding {
            viewModel.phasesEnabled
        } set: { newValue in
            viewModel.phasesEnabled = newValue
            viewModel.applySectionVisibilityChange()
        }
    }

    private func binding(for id: UUID) -> Binding<TempoPhase> {
        Binding {
            viewModel.phases.first { $0.id == id } ?? TempoPhase(timeSignature: TimeSignature(beatsPerMeasure: 4, beatUnit: 4), bars: 1, startBPM: 120)
        } set: { newValue in
            guard let index = viewModel.phases.firstIndex(where: { $0.id == id }) else { return }
            viewModel.phases[index] = newValue
            viewModel.applyChangedTiming()
        }
    }

    private func beatsBinding(_ phase: Binding<TempoPhase>) -> Binding<Int> {
        Binding {
            phase.wrappedValue.timeSignature.beatsPerMeasure
        } set: { newValue in
            var value = phase.wrappedValue
            value.timeSignature = TimeSignature(beatsPerMeasure: newValue, beatUnit: value.timeSignature.beatUnit)
            phase.wrappedValue = value
        }
    }

    private func barsBinding(_ phase: Binding<TempoPhase>) -> Binding<Int> {
        Binding {
            phase.wrappedValue.bars
        } set: { newValue in
            var value = phase.wrappedValue
            value.bars = max(1, newValue)
            phase.wrappedValue = value
        }
    }

    private func startBinding(_ phase: Binding<TempoPhase>) -> Binding<Double> {
        Binding {
            phase.wrappedValue.startBPM
        } set: { newValue in
            var value = phase.wrappedValue
            let wasLinear = value.isLinear
            value.startBPM = newValue
            if !wasLinear { value.endBPM = newValue }
            phase.wrappedValue = value
        }
    }

    private func endBinding(_ phase: Binding<TempoPhase>) -> Binding<Double> {
        Binding {
            phase.wrappedValue.endBPM
        } set: { newValue in
            var value = phase.wrappedValue
            value.endBPM = newValue
            phase.wrappedValue = value
        }
    }

    private func linearBinding(_ phase: Binding<TempoPhase>) -> Binding<Bool> {
        Binding {
            phase.wrappedValue.isLinear
        } set: { isLinear in
            var value = phase.wrappedValue
            if isLinear {
                let up = value.startBPM + 10
                value.endBPM = up <= 300 ? up : max(20, value.startBPM - 10)
            } else {
                value.endBPM = value.startBPM
            }
            phase.wrappedValue = value
        }
    }

    private func shiftBeatUnit(_ phase: Binding<TempoPhase>, by offset: Int) {
        var value = phase.wrappedValue
        let current = value.timeSignature.beatUnit
        let index = Self.beatUnits.firstIndex(of: current)
            ?? Self.beatUnits.enumerated().min { abs($0.element - current) < abs($1.element - current) }?.offset
            ?? 2
        let next = Self.beatUnits[min(max(index + offset, 0), Self.beatUnits.count - 1)]
        guard next != current else { return }
        value.timeSignature = TimeSignature(beatsPerMeasure: value.timeSignature.beatsPerMeasure, beatUnit: next)
        phase.wrappedValue = value
    }

    static func durationText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
