@preconcurrency import AppKit
import RMetronomeCore
import SwiftUI

struct MetronomeView: View {
    private enum FocusedField: Hashable {
        case grouping
        case pattern
    }

    private enum CollapsibleSection: Hashable {
        case pendulum
        case pattern
        case practice
        case mixer
        case output
    }

    @State private var viewModel = MetronomeViewModel()
    @State private var expandedSections: Set<CollapsibleSection> = [
        .pendulum,
        .pattern,
        .practice,
        .mixer,
        .output
    ]
    @FocusState private var focusedField: FocusedField?

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView {
                VStack(spacing: 16) {
                    tempoPanel
                    pendulumPanel
                    patternPanel
                    practicePanel
                    mixerPanel
                    outputPanel
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            transportBar
        }
        .background(
            KeyboardAndFocusMonitor(
                hasTextFocus: { focusedField != nil },
                handleCommand: handleKeyboardCommand(_:)
            )
        )
        .contentShape(Rectangle())
        .onTapGesture { clearFocus() }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.appAccent)
        .onAppear {
            viewModel.refreshDevices()
            DispatchQueue.main.async { clearFocus() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("RMetronome")
                    .font(.system(size: 26, weight: .semibold))
            }

            Spacer()

            statusPill
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(viewModel.isPlaying ? Color.green : Color.secondary.opacity(0.45))
                .frame(width: 10, height: 10)
            Text(viewModel.isPlaying ? "Playing" : "Stopped")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private var tempoPanel: some View {
        section("Tempo") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(Int(viewModel.bpm.rounded()))")
                        .font(.system(size: 72, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .frame(minWidth: 142, alignment: .leading)
                    Text("BPM")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Stepper("", value: $viewModel.bpm, in: 20...300, step: 1)
                        .labelsHidden()
                        .onChange(of: viewModel.bpm) { _, _ in viewModel.applyChangedTiming() }
                }

                Slider(value: $viewModel.bpm, in: 20...300)
                    .onChange(of: viewModel.bpm) { _, _ in viewModel.applyChangedTiming() }

                HStack(spacing: 10) {
                    ForEach(MetronomePreset.allCases, id: \.rawValue) { preset in
                        Button(preset.title) {
                            viewModel.applyPreset(preset)
                        }
                    }
                    Spacer()
                }
            }
        }
    }

    private var pendulumPanel: some View {
        section("Pendulum", collapsible: .pendulum) {
            VStack(spacing: 12) {
                Picker("", selection: $viewModel.pendulumMode) {
                    ForEach(PendulumMode.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 180)
                .onChange(of: viewModel.pendulumMode) { _, _ in viewModel.applyDisplayChange() }

                BeatIndicator(
                    mode: viewModel.pendulumMode,
                    bpm: viewModel.bpm,
                    beatsPerMeasure: viewModel.beatsPerMeasure,
                    polyrhythmBPM: viewModel.polyrhythmDisplayBPM,
                    polyrhythmBeats: viewModel.polyrhythmBeats,
                    showsPolyrhythm: viewModel.polyrhythmEnabled,
                    latencyCompensationMilliseconds: viewModel.effectiveLatencyCompensationMilliseconds,
                    isPlaying: viewModel.isPlaying
                )
                .frame(height: indicatorHeight)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var indicatorHeight: CGFloat {
        switch viewModel.pendulumMode {
        case .swing:
            viewModel.polyrhythmEnabled ? 86 : 42
        case .blink:
            80
        case .clock:
            300
        }
    }

    private var patternPanel: some View {
        section("Pattern", collapsible: .pattern) {
            VStack(spacing: 12) {
                controlRow("Meter") {
                    HStack(spacing: 12) {
                        Stepper(value: $viewModel.beatsPerMeasure, in: 1...16, step: 1) {
                            Text("\(viewModel.beatsPerMeasure)")
                                .monospacedDigit()
                                .frame(width: 28, alignment: .trailing)
                        }
                        .onChange(of: viewModel.beatsPerMeasure) { _, _ in viewModel.applyChangedTiming() }

                        Picker("", selection: $viewModel.beatUnit) {
                            Text("2").tag(2)
                            Text("4").tag(4)
                            Text("8").tag(8)
                            Text("16").tag(16)
                        }
                        .labelsHidden()
                        .frame(width: 88)
                        .onChange(of: viewModel.beatUnit) { _, _ in viewModel.applyChangedTiming() }
                    }
                }

                controlRow("Grouping") {
                    TextField("3+2+2", text: $viewModel.groupingText)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .grouping)
                        .onSubmit { viewModel.applyGroupingText() }
                        .onChange(of: viewModel.groupingText) { _, _ in
                            guard viewModel.groupingText.isEmpty else { return }
                            viewModel.applyChangedTiming()
                        }
                }

                controlRow("Grid") {
                    TextField("A n n x", text: $viewModel.patternText)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .pattern)
                        .onSubmit { viewModel.applyPatternText() }
                        .onChange(of: viewModel.patternText) { _, _ in
                            guard viewModel.patternText.isEmpty else { return }
                            viewModel.applyChangedTiming()
                        }
                }

                controlRow("Subdivision") {
                    Picker("", selection: $viewModel.subdivision) {
                        Text("None").tag(Subdivision.none)
                        Text("Eighths").tag(Subdivision.eighths)
                        Text("Triplets").tag(Subdivision.triplets)
                        Text("Sixteenths").tag(Subdivision.sixteenths)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .onChange(of: viewModel.subdivision) { _, _ in viewModel.applyChangedTiming() }
                }
            }
        }
    }

    private var practicePanel: some View {
        section("Practice", collapsible: .practice) {
            VStack(spacing: 12) {
                controlRow("Mute") {
                    Toggle("Every other measure", isOn: $viewModel.muteEveryOtherMeasure)
                        .toggleStyle(.checkbox)
                        .onChange(of: viewModel.muteEveryOtherMeasure) { _, _ in viewModel.applyChangedTiming() }
                }

                controlRow("Ramp") {
                    Toggle("Enabled", isOn: $viewModel.tempoRampEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: viewModel.tempoRampEnabled) { _, _ in viewModel.applyChangedTiming() }
                }

                HStack(spacing: 14) {
                    smallStepper("Step", value: $viewModel.rampStep, range: -20...20)
                    smallStepper("Every", value: $viewModel.rampEveryMeasures, range: 1...32)
                    smallStepper("Max", value: $viewModel.rampMaximumBPM, range: 20...300)
                }
                .padding(.leading, 116)
                .disabled(!viewModel.tempoRampEnabled)
                .foregroundStyle(viewModel.tempoRampEnabled ? .primary : .secondary)

                controlRow("Polyrhythm") {
                    Toggle("Enabled", isOn: $viewModel.polyrhythmEnabled)
                        .toggleStyle(.checkbox)
                        .onChange(of: viewModel.polyrhythmEnabled) { _, _ in viewModel.applyChangedTiming() }
                }

                HStack(spacing: 14) {
                    smallStepper("Beats over measure", value: $viewModel.polyrhythmBeats, range: 1...16)
                    Text("\(viewModel.polyrhythmBeats) over \(viewModel.beatsPerMeasure)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                }
                .padding(.leading, 116)
                .disabled(!viewModel.polyrhythmEnabled)
                .foregroundStyle(viewModel.polyrhythmEnabled ? .primary : .secondary)
            }
        }
    }

    private var mixerPanel: some View {
        section("Mixer", collapsible: .mixer) {
            VStack(spacing: 10) {
                gainSlider("Accent", value: $viewModel.accentGain)
                gainSlider("Normal", value: $viewModel.normalGain)
                gainSlider("Subdivision", value: $viewModel.subdivisionGain)
                gainSlider("Polyrhythm", value: $viewModel.polyrhythmGain)
            }
        }
    }

    private var outputPanel: some View {
        section("Output", collapsible: .output) {
            VStack(spacing: 12) {
                controlRow("Device") {
                    Picker("", selection: outputDeviceBinding) {
                        Text("System Default").tag(UInt32(0))
                        ForEach(viewModel.outputDevices) { device in
                            Text("\(device.name) (\(device.outputChannelCount) ch)").tag(device.id)
                        }
                    }
                    .labelsHidden()
                }

                controlRow("Channels") {
                    Picker("", selection: channelPairBinding) {
                        ForEach(viewModel.availableChannelPairs, id: \.self) { pair in
                            Text(pair.displayName).tag(pair)
                        }
                    }
                    .labelsHidden()
                    .disabled(viewModel.selectedDevice == nil)
                }

                controlRow("Latency") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Auto compensate", isOn: $viewModel.automaticLatencyCompensation)
                            .toggleStyle(.checkbox)
                            .onChange(of: viewModel.automaticLatencyCompensation) { _, _ in
                                viewModel.applyChangedLatencyCompensation()
                            }

                        HStack(spacing: 10) {
                            Slider(value: $viewModel.manualLatencyCompensationMilliseconds, in: 0...300)
                                .disabled(viewModel.automaticLatencyCompensation)
                                .onChange(of: viewModel.manualLatencyCompensationMilliseconds) { _, _ in
                                    viewModel.applyChangedLatencyCompensation()
                                }

                            Text(viewModel.latencyCompensationSummary)
                                .monospacedDigit()
                                .frame(width: 64, alignment: .trailing)
                        }

                        Text(viewModel.selectedDeviceLatencySummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Spacer()
                    Button("Refresh Devices") {
                        viewModel.refreshDevices()
                    }
                }
            }
        }
    }

    private var transportBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.togglePlayback()
            } label: {
                Label(viewModel.isPlaying ? "Stop" : "Play", systemImage: viewModel.isPlaying ? "stop.fill" : "play.fill")
                    .frame(minWidth: 112)
            }
            .buttonStyle(PrimaryTransportButtonStyle())

            Button {
                viewModel.tapTempo()
            } label: {
                Label("Tap", systemImage: "hand.tap.fill")
            }
            .controlSize(.large)

            Button {
                reset()
            } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .controlSize(.large)

            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var outputDeviceBinding: Binding<UInt32> {
        Binding {
            viewModel.selectedOutputDeviceID ?? 0
        } set: { id in
            viewModel.selectOutputDevice(id == 0 ? nil : id)
        }
    }

    private var channelPairBinding: Binding<ChannelPair> {
        Binding {
            viewModel.selectedChannelPair
        } set: { pair in
            viewModel.selectChannelPair(pair)
        }
    }

    private func section<Content: View>(
        _ title: String,
        collapsible: CollapsibleSection? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = collapsible.map { expandedSections.contains($0) } ?? true

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title, collapsible: collapsible, isExpanded: isExpanded)

            if isExpanded {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func sectionHeader(
        _ title: String,
        collapsible: CollapsibleSection?,
        isExpanded: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.headline)

            if collapsible != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }

            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard let collapsible else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                toggleSection(collapsible)
            }
        }
    }

    private func toggleSection(_ section: CollapsibleSection) {
        if expandedSections.contains(section) {
            expandedSections.remove(section)
        } else {
            expandedSections.insert(section)
        }
    }

    private func controlRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 102, alignment: .trailing)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func gainSlider(_ title: String, value: Binding<Double>) -> some View {
        controlRow(title) {
            HStack {
                Slider(value: value, in: 0...1)
                    .onChange(of: value.wrappedValue) { _, _ in viewModel.applyChangedTiming() }
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private func smallStepper(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            Stepper(value: value, in: range, step: 1) {
                Text("\(Int(value.wrappedValue))")
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            .onChange(of: value.wrappedValue) { _, _ in viewModel.applyChangedTiming() }
        }
    }

    private func smallStepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        LabeledContent(title) {
            Stepper(value: value, in: range, step: 1) {
                Text("\(value.wrappedValue)")
                    .monospacedDigit()
                    .frame(width: 28, alignment: .trailing)
            }
            .onChange(of: value.wrappedValue) { _, _ in viewModel.applyChangedTiming() }
        }
    }

    private func reset() {
        viewModel.bpm = 120
        viewModel.beatsPerMeasure = 4
        viewModel.beatUnit = 4
        viewModel.groupingText = ""
        viewModel.patternText = ""
        viewModel.subdivision = .none
        viewModel.muteEveryOtherMeasure = false
        viewModel.tempoRampEnabled = false
        viewModel.rampStep = 5
        viewModel.rampEveryMeasures = 4
        viewModel.rampMaximumBPM = 180
        viewModel.polyrhythmEnabled = false
        viewModel.polyrhythmBPM = 180
        viewModel.polyrhythmBeats = 3
        viewModel.accentGain = 1.0
        viewModel.normalGain = 0.8
        viewModel.subdivisionGain = 0.6
        viewModel.polyrhythmGain = 0.7
        viewModel.pendulumMode = .swing
        viewModel.automaticLatencyCompensation = true
        viewModel.manualLatencyCompensationMilliseconds = 0
        viewModel.selectOutputDevice(nil)
        viewModel.applyChangedTiming()
    }

    private func clearFocus() {
        focusedField = nil
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func handleKeyboardCommand(_ command: KeyboardCommand) {
        switch command {
        case .togglePlayback:
            viewModel.togglePlayback()
        case .decreaseTempo:
            viewModel.adjustTempo(by: -1)
        case .increaseTempo:
            viewModel.adjustTempo(by: 1)
        }
    }
}

private struct PrimaryTransportButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlActiveState) private var controlActiveState

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 22)
            .padding(.vertical, 9)
            .background {
                Capsule()
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            }
            .overlay {
                Capsule()
                    .stroke(.white.opacity(0.18), lineWidth: 1)
            }
            .contentShape(Capsule())
    }

    private var foregroundColor: Color {
        guard isEnabled else { return .secondary }
        return isWindowActive ? .white : .primary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else { return Color.secondary.opacity(0.18) }
        if isWindowActive {
            return Color.appAccent.opacity(isPressed ? 0.82 : 1.0)
        }
        return Color.secondary.opacity(isPressed ? 0.28 : 0.18)
    }

    private var isWindowActive: Bool {
        controlActiveState != .inactive
    }
}

private enum KeyboardCommand {
    case togglePlayback
    case decreaseTempo
    case increaseTempo
}

private struct KeyboardAndFocusMonitor: NSViewRepresentable {
    var hasTextFocus: () -> Bool
    var handleCommand: (KeyboardCommand) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            hasTextFocus: hasTextFocus,
            handleCommand: handleCommand
        )
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.view = view
        context.coordinator.installMonitor()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.view = nsView
        context.coordinator.hasTextFocus = hasTextFocus
        context.coordinator.handleCommand = handleCommand
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.removeMonitor()
    }

    final class Coordinator: NSObject {
        weak var view: NSView?
        var hasTextFocus: () -> Bool
        var handleCommand: (KeyboardCommand) -> Void
        private var monitor: Any?

        init(
            hasTextFocus: @escaping () -> Bool,
            handleCommand: @escaping (KeyboardCommand) -> Void
        ) {
            self.hasTextFocus = hasTextFocus
            self.handleCommand = handleCommand
        }

        func installMonitor() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            handleKeyDown(event)
        }

        private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
            guard !hasTextFocus() else { return event }

            switch event.keyCode {
            case 49:
                handleCommand(.togglePlayback)
                return nil
            case 123:
                handleCommand(.decreaseTempo)
                return nil
            case 124:
                handleCommand(.increaseTempo)
                return nil
            default:
                return event
            }
        }
    }
}

private struct BeatIndicator: View {
    var mode: PendulumMode
    var bpm: Double
    var beatsPerMeasure: Int
    var polyrhythmBPM: Double
    var polyrhythmBeats: Int
    var showsPolyrhythm: Bool
    var latencyCompensationMilliseconds: Double
    var isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            switch mode {
            case .swing:
                VStack(spacing: 12) {
                    movingSquare(color: .blue, bpm: bpm, date: timeline.date)

                    if showsPolyrhythm {
                        movingSquare(color: .red, bpm: polyrhythmBPM, date: timeline.date)
                    }
                }
            case .blink:
                HStack(spacing: 0) {
                    blinkBar(color: .blue, bpm: bpm, date: timeline.date)

                    if showsPolyrhythm {
                        blinkBar(color: .red, bpm: polyrhythmBPM, date: timeline.date)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            case .clock:
                clockFace(date: timeline.date)
            }
        }
    }

    private func movingSquare(color: Color, bpm: Double, date: Date) -> some View {
        GeometryReader { geometry in
            let size = 30.0
            let travel = max(0, geometry.size.width - size)
            let beatDuration = 60.0 / max(bpm, 1)
            let phase = isPlaying ? compensatedTime(for: date) / beatDuration : 0
            let beatIndex = floor(phase)
            let beatProgress = phase - beatIndex
            let easedProgress = (1.0 - cos(beatProgress * .pi)) / 2.0
            let position = Int(beatIndex).isMultiple(of: 2) ? easedProgress : 1.0 - easedProgress

            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: size, height: size)
                .offset(x: travel * position)
        }
        .frame(height: 30)
    }

    private func blinkBar(color: Color, bpm: Double, date: Date) -> some View {
        let beatDuration = 60.0 / max(bpm, 1)
        let phase = isPlaying ? compensatedTime(for: date) / beatDuration : 0
        let beatPhase = phase - floor(phase)
        let intensity = isPlaying ? max(0.18, 1.0 - beatPhase * 3.5) : 0.18

        return Rectangle()
            .fill(color.opacity(intensity))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func clockFace(date: Date) -> some View {
        GeometryReader { geometry in
            let size = min(geometry.size.width, geometry.size.height)
            let center = CGPoint(x: geometry.size.width / 2.0, y: geometry.size.height / 2.0)
            let outerRadius = size * 0.42
            let innerRadius = size * 0.27
            let measureDuration = 60.0 / max(bpm, 1) * Double(max(beatsPerMeasure, 1))
            let phase = isPlaying ? compensatedTime(for: date) / measureDuration : 0
            let angle = phase * .pi * 2.0 - .pi / 2.0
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
                        date: date,
                        bpm: bpm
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
                            date: date,
                            bpm: polyrhythmBPM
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
        date: Date,
        bpm: Double
    ) -> some View {
        let dotAngle = Double(index) / Double(max(count, 1)) * .pi * 2.0 - .pi / 2.0
        let point = CGPoint(
            x: center.x + cos(dotAngle) * radius,
            y: center.y + sin(dotAngle) * radius
        )
        let beatDuration = 60.0 / max(bpm, 1)
        let phase = isPlaying ? compensatedTime(for: date) / beatDuration : 0
        let activeIndex = Int(floor(phase)).modulo(max(count, 1))
        let active = isPlaying && activeIndex == index

        return Circle()
            .fill(color)
            .frame(width: active ? 26 : 16, height: active ? 26 : 16)
            .shadow(color: active ? color.opacity(0.65) : .clear, radius: 8)
            .position(point)
    }

    private func compensatedTime(for date: Date) -> TimeInterval {
        date.timeIntervalSinceReferenceDate - latencyCompensationMilliseconds / 1_000.0
    }
}

private extension Int {
    func modulo(_ divisor: Int) -> Int {
        guard divisor > 0 else { return 0 }
        let remainder = self % divisor
        return remainder >= 0 ? remainder : remainder + divisor
    }
}

private extension Color {
    static let appAccent = Color(red: 212.0 / 255.0, green: 87.0 / 255.0, blue: 15.0 / 255.0)
}

#Preview {
    MetronomeView()
        .frame(width: 640, height: 760)
}
