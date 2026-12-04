import AppKit
import RMetronomeCore
import SwiftUI
import UniformTypeIdentifiers

struct ExchangePanel: View {
    var viewModel: MetronomeViewModel

    @State private var bars = 8
    @State private var secondsText = ""
    @State private var message: String?
    @State private var messageIsError = false
    @State private var warnings: [String] = []
    @State private var isWorking = false
    @State private var isDropTargeted = false
    @FocusState private var secondsFocused: Bool

    private var state: MetronomeState? {
        viewModel.exportState()
    }

    /// Bars to export: the whole program when phases are on, else the typed length.
    private var exportBars: Int {
        viewModel.activePhaseProgram?.totalBars ?? bars
    }

    private static func secondsText(_ seconds: Double) -> String {
        String(format: "%.2f", seconds) + " " + L.seconds.lowercased()
    }

    /// Without a program the length is capped at an hour (a 24-bit stereo WAV
    /// of that is about 1 GB).
    private static let maximumSeconds = 3_600.0

    private var maximumBars: Int {
        guard let state else { return 1 }
        if let programBars = ExportLength.maximumBars(for: state) { return programBars }
        return ExportLength.bars(forSeconds: Self.maximumSeconds, state: state)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let program = viewModel.activePhaseProgram {
                Text(L.wholeProgramExport(program.totalBars, Self.secondsText(program.totalSeconds)))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                lengthRow

                Text(L.roundedUpToBars)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 131)
            }

            HStack(spacing: 10) {
                Button(L.exportWAV) { exportWAV() }
                Button(L.exportMIDI) { exportMIDI() }
                Button(L.importMIDI) { chooseMIDIToImport() }
                if isWorking {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }
            .disabled(isWorking)

            dropArea

            if let message {
                VStack(alignment: .leading, spacing: 3) {
                    Text(message)
                        .foregroundStyle(messageIsError ? Color.red : Color.primary)
                    ForEach(warnings, id: \.self) { warning in
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            bars = viewModel.activePhaseProgram?.totalBars ?? bars
            clampBars()
            syncSeconds()
        }
        .onChange(of: bars) { _, _ in
            clampBars()
            syncSeconds()
        }
        .onChange(of: state) { _, _ in
            clampBars()
            syncSeconds()
        }
        .onChange(of: secondsFocused) { _, focused in
            if !focused { commitSeconds() }
        }
    }

    // MARK: - Pieces

    private var lengthRow: some View {
        HStack(alignment: .center, spacing: 14) {
            Text(L.exportLength)
                .foregroundStyle(.secondary)
                .frame(width: 117, alignment: .trailing)

            Stepper(value: $bars, in: 1...maximumBars, step: 1) {
                HStack(spacing: 6) {
                    TextField("", value: $bars, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                    Text(L.bars)
                        .foregroundStyle(.secondary)
                }
            }

            Text("=")
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                TextField("", text: $secondsText)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 84)
                    .monospacedDigit()
                    .focused($secondsFocused)
                    .onSubmit { commitSeconds() }
                Text(L.seconds)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)
        }
    }

    private var dropArea: some View {
        Text(L.dropMIDIHint)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(
                        isDropTargeted ? Color.appAccent : Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                    )
            )
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { isMIDI($0) }) else { return false }
                importMIDI(at: url)
                return true
            } isTargeted: { isDropTargeted = $0 }
    }

    // MARK: - Length

    private func clampBars() {
        let clamped = min(max(bars, 1), maximumBars)
        if clamped != bars { bars = clamped }
    }

    private func syncSeconds() {
        guard let state else { return }
        let seconds = ExportLength.seconds(forBars: bars, state: state)
        let text = String(format: "%.2f", seconds)
        if secondsText != text, !secondsFocused { secondsText = text }
    }

    private func commitSeconds() {
        guard let state else { return }
        let normalized = secondsText.replacingOccurrences(of: ",", with: ".")
        if let seconds = Double(normalized.trimmingCharacters(in: .whitespaces)), seconds > 0 {
            bars = min(ExportLength.bars(forSeconds: seconds, state: state), maximumBars)
        }
        secondsText = String(format: "%.2f", ExportLength.seconds(forBars: bars, state: state))
    }

    // MARK: - Export

    private var baseFileName: String {
        if let program = viewModel.activePhaseProgram {
            return "metronome_program_\(program.totalBars)bars"
        }
        let signature = "\(viewModel.beatsPerMeasure)-\(viewModel.beatUnit)"
        return "metronome_\(Int(viewModel.bpm.rounded()))bpm_\(signature)_\(bars)bars"
    }

    private func exportWAV() {
        guard let state else { return }
        guard let url = askForSaveLocation(name: "\(baseFileName).wav", type: .wav) else { return }
        let bars = exportBars

        isWorking = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try OfflineRenderer.writeWAV(bars: bars, state: state, to: url) }
            }.value
            isWorking = false
            switch result {
            case .success:
                show(L.savedFile(url.lastPathComponent))
            case let .failure(error):
                show(L.exportFailed(error.localizedDescription), isError: true)
            }
        }
    }

    private func exportMIDI() {
        guard let state else { return }
        guard let url = askForSaveLocation(name: "\(baseFileName).mid", type: Self.midiType) else { return }

        do {
            let data = try StandardMIDIFile.export(state: state, bars: exportBars)
            try data.write(to: url, options: .atomic)
            show(L.savedFile(url.lastPathComponent))
        } catch {
            show(L.exportFailed(MetronomeViewModel.describeMIDIError(error)), isError: true)
        }
    }

    private func askForSaveLocation(name: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: - Import

    private static var midiType: UTType {
        UTType(filenameExtension: "mid") ?? .midi
    }

    private func isMIDI(_ url: URL) -> Bool {
        ["mid", "midi", "smf"].contains(url.pathExtension.lowercased())
    }

    private func chooseMIDIToImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.midiType, .midi]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importMIDI(at: url)
    }

    private func importMIDI(at url: URL) {
        do {
            let result = try viewModel.readMIDI(from: url)
            var choice = MIDISingleChoice.setTempoAndMeter

            if case let .single(bpm: tempo, timeSignature: signature) = result.content {
                guard let picked = askSingleImportChoice(bpm: tempo, signature: signature) else { return }
                choice = picked
            }

            let outcome = viewModel.applyMIDI(result, choice: choice)
            show(outcome.message, warnings: outcome.warnings)
        } catch {
            show(L.importFailed(MetronomeViewModel.describeMIDIError(error)), isError: true)
        }
    }

    /// A file without tempo changes: one new phase, or just the tempo and meter.
    private func askSingleImportChoice(bpm: Double, signature: TimeSignature) -> MIDISingleChoice? {
        let alert = NSAlert()
        alert.messageText = L.importSingleTitle(Int(bpm.rounded()), signature.beatsPerMeasure, signature.beatUnit)
        alert.informativeText = L.importSingleQuestion
        alert.addButton(withTitle: L.addAsPhase)
        alert.addButton(withTitle: L.setTempoAndMeter)
        alert.addButton(withTitle: L.cancel)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return .addAsPhase
        case .alertSecondButtonReturn:
            return .setTempoAndMeter
        default:
            return nil
        }
    }

    private func show(_ text: String, isError: Bool = false, warnings: [String] = []) {
        message = text
        messageIsError = isError
        self.warnings = warnings
    }
}
