@preconcurrency import AppKit
import RMetronomeCore
import SwiftUI

struct MetronomeView: View {
    private enum FocusedField: Hashable {
        case grouping
        case pattern
    }

    private enum CollapsibleSection: Hashable {
        case pattern
        case practice
        case phases
        case mixer
        case output
        case playlists
        case exchange
    }

    private enum ActiveScreen {
        case main
        case settings
    }

    @StateObject private var viewModel = MetronomeViewModel()
    @State private var activeSection: CollapsibleSection? = .pattern
    @State private var activeScreen: ActiveScreen = .main
    @FocusState private var focusedField: FocusedField?
    // Measured natural heights; the window limits are derived from them so the
    // gaps stay identical in every tab.
    @State private var headerMeasuredHeight: CGFloat = 62
    @State private var tempoMeasuredHeight: CGFloat = 229
    @State private var footerMeasuredHeight: CGFloat = 74
    @State private var scrollContentMeasuredHeight: CGFloat = 400

    var body: some View {
        VStack(spacing: 0) {
            if activeScreen == .main {
                mainScreen()
            } else {
                settingsScreen
            }
        }
        .frame(width: 640)
        .frame(minHeight: minWindowHeight, idealHeight: windowHeight, maxHeight: windowHeight, alignment: .top)
        .background(WindowContentSizer(height: windowHeight))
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
        .modifier(AppThemeModifier(theme: viewModel.selectedTheme))
        .environment(\.locale, viewModel.currentLocale)
        .onAppear {
            viewModel.refreshDevices()
            viewModel.updater.startAutomaticChecks()
            DispatchQueue.main.async { clearFocus() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
            viewModel.refreshSystemLanguageIfNeeded()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L.appName)
                    .font(.system(size: 26, weight: .semibold))
            }

            Spacer()

            if let activePlaylist = viewModel.activePlaylist, let activeSong = viewModel.activeSong {
                nowPlayingCluster(playlist: activePlaylist, song: activeSong)
            }

            statusPill
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func nowPlayingCluster(playlist: Playlist, song: Song) -> some View {
        HStack(spacing: 8) {
            Button {
                viewModel.previousSong()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canGoToPreviousSong)

            VStack(alignment: .leading, spacing: 0) {
                Text(song.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(playlist.name)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: 130, alignment: .leading)

            Button {
                viewModel.nextSong()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canGoToNextSong)

            Button {
                viewModel.exitPlaylistMode()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(L.exitPlaylist)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(viewModel.isPlaying ? Color.green : Color.secondary.opacity(0.45))
                .frame(width: 10, height: 10)
            Text(viewModel.isPlaying ? L.playing : L.stopped)
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private var tempoPanel: some View {
        section(L.tempo) {
            TimelineView(.animation(minimumInterval: 1.0 / 15.0)) { _ in
                let timing = viewModel.currentPlaybackTiming()

                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int(timing.bpm.rounded()))")
                                .font(.system(size: 72, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .frame(minWidth: 142, alignment: .leading)

                            if rampIsActive {
                                Text(L.practiceBPM(Int(timing.bpm.rounded())))
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }

                        Text(L.bpm)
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
                            Button(LocalizedStringKey(preset.title)) {
                                viewModel.applyPreset(preset)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private var pendulumPanel: some View {
        section(L.pendulum) {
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

                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { _ in
                    BeatIndicator(
                        mode: viewModel.pendulumMode,
                        timing: viewModel.currentPlaybackTiming(),
                        beatsPerMeasure: viewModel.beatsPerMeasure,
                        polyrhythmBeats: viewModel.polyrhythmBeats,
                        showsPolyrhythm: viewModel.showPracticeSection && viewModel.polyrhythmEnabled,
                        isPlaying: viewModel.isPlaying
                    )
                    .frame(height: indicatorHeight)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var indicatorHeight: CGFloat {
        switch viewModel.pendulumMode {
        case .swing:
            viewModel.showPracticeSection && viewModel.polyrhythmEnabled ? 86 : 42
        case .blink:
            80
        case .clock:
            300
        }
    }

    private var patternPanel: some View {
        tabPanel {
            VStack(spacing: 12) {
                controlRow(L.meter) {
                    HStack(spacing: 14) {
                        Stepper(value: $viewModel.beatsPerMeasure, in: 1...16, step: 1) {
                            Text("\(viewModel.beatsPerMeasure)")
                                .monospacedDigit()
                                .frame(width: 28, alignment: .trailing)
                        }
                        .frame(width: 78)
                        .onChange(of: viewModel.beatsPerMeasure) { _, _ in viewModel.applyChangedTiming() }

                        Text("/")
                            .foregroundStyle(.secondary)

                        Stepper {
                            Text("\(viewModel.beatUnit)")
                                .monospacedDigit()
                        } onIncrement: {
                            adjustBeatUnit(by: 1)
                        } onDecrement: {
                            adjustBeatUnit(by: -1)
                        }
                        .frame(width: 78)
                        .onAppear { normalizeBeatUnitIfNeeded() }
                    }
                }

                controlRow(L.grouping) {
                    TextField(L.groupingPlaceholder, text: $viewModel.groupingText)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .grouping)
                        .onSubmit { viewModel.applyGroupingText() }
                        .onChange(of: viewModel.groupingText) { _, _ in
                            guard viewModel.groupingText.isEmpty else { return }
                            viewModel.applyChangedTiming()
                        }
                }

                controlRow(L.grid) {
                    TextField(L.patternPlaceholder, text: $viewModel.patternText)
                        .textFieldStyle(.roundedBorder)
                        .focused($focusedField, equals: .pattern)
                        .onSubmit { viewModel.applyPatternText() }
                        .onChange(of: viewModel.patternText) { _, _ in
                            guard viewModel.patternText.isEmpty else { return }
                            viewModel.applyChangedTiming()
                        }
                }

                controlRow(L.subdivision) {
                    Picker("", selection: $viewModel.subdivision) {
                        Text(L.none).tag(Subdivision.none)
                        Text(L.eighths).tag(Subdivision.eighths)
                        Text(L.triplets).tag(Subdivision.triplets)
                        Text(L.sixteenths).tag(Subdivision.sixteenths)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .onChange(of: viewModel.subdivision) { _, _ in viewModel.applyChangedTiming() }
                }
            }
        }
    }

    /// Phases take over the tempo, so Ramp is shown off and locked while they are on.
    private var rampBlockedByPhases: Bool {
        viewModel.activePhaseProgram != nil
    }

    private var rampIsActive: Bool {
        viewModel.tempoRampEnabled && !rampBlockedByPhases
    }

    private var rampToggleBinding: Binding<Bool> {
        Binding {
            rampIsActive
        } set: { newValue in
            viewModel.tempoRampEnabled = newValue
            viewModel.applyChangedTiming()
        }
    }

    private var practicePanel: some View {
        tabPanel {
            VStack(spacing: 12) {
                controlRow(L.muteEveryOtherMeasure) {
                    Toggle("", isOn: $viewModel.muteEveryOtherMeasure)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: viewModel.muteEveryOtherMeasure) { _, _ in viewModel.applyChangedTiming() }
                }

                controlRow(L.ramp) {
                    HStack(spacing: 12) {
                        Toggle("", isOn: rampToggleBinding)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(rampBlockedByPhases)

                        if rampBlockedByPhases {
                            Text(L.rampInactiveWithPhases)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                HStack(spacing: 14) {
                    smallStepper(L.step, value: $viewModel.rampStep, range: -20...20)
                    smallStepper(L.every, value: $viewModel.rampEveryMeasures, range: 1...32)
                    smallStepper(L.max, value: $viewModel.rampMaximumBPM, range: 20...300)
                }
                .padding(.leading, 116)
                .disabled(!rampIsActive)
                .foregroundStyle(rampIsActive ? .primary : .secondary)

                controlRow(L.polyrhythm) {
                    Toggle("", isOn: $viewModel.polyrhythmEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: viewModel.polyrhythmEnabled) { _, _ in viewModel.applyChangedTiming() }
                }

                HStack(spacing: 14) {
                    smallStepper(L.beatsOverMeasureTitle, value: $viewModel.polyrhythmBeats, range: 1...16)
                    Text(L.beatsOverMeasure(viewModel.polyrhythmBeats, viewModel.beatsPerMeasure))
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
        tabPanel {
            VStack(spacing: 10) {
                gainSlider(L.accent, value: $viewModel.accentGain, sound: $viewModel.accentSound)
                gainSlider(L.normal, value: $viewModel.normalGain, sound: $viewModel.normalSound)
                gainSlider(L.subdivision, value: $viewModel.subdivisionGain, sound: $viewModel.subdivisionSound)
                gainSlider(L.polyrhythm, value: $viewModel.polyrhythmGain, sound: $viewModel.polyrhythmSound)
            }
        }
    }

    private var outputPanel: some View {
        tabPanel {
            VStack(spacing: 12) {
                controlRow(L.device) {
                    PopupSelector(
                        selection: outputDeviceBinding,
                        options: outputDeviceOptions,
                        title: outputDeviceTitle(_:)
                    ) { title in
                        Text(title)
                    }
                }

                controlRow(L.channels) {
                    PopupSelector(
                        selection: channelPairBinding,
                        options: viewModel.availableChannelPairs,
                        title: \.displayName
                    ) { title in
                        Text(title)
                            .monospacedDigit()
                    }
                    .disabled(viewModel.selectedDevice == nil)
                }

                controlRow(L.autoCompensate) {
                    Toggle("", isOn: $viewModel.automaticLatencyCompensation)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: viewModel.automaticLatencyCompensation) { _, _ in
                            viewModel.applyChangedLatencyCompensation()
                        }
                }

                controlRow(L.latency) {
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
                }

                Text(viewModel.selectedDeviceLatencySummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Spacer()
                    Button(L.refreshDevices) {
                        viewModel.refreshDevices()
                    }
                }
            }
        }
    }

    private var phasesPanel: some View {
        tabPanel {
            PhasesPanel(viewModel: viewModel)
        }
    }

    private var exchangePanel: some View {
        tabPanel {
            ExchangePanel(viewModel: viewModel)
        }
    }

    private var playlistsPanel: some View {
        tabPanel {
            PlaylistsPanel(viewModel: viewModel)
        }
    }

    private var transportBar: some View {
        HStack(spacing: 12) {
            Button {
                viewModel.togglePlayback()
            } label: {
                Label(viewModel.isPlaying ? L.stop : L.play, systemImage: viewModel.isPlaying ? "stop.fill" : "play.fill")
                    .frame(minWidth: 112)
            }
            .buttonStyle(PrimaryTransportButtonStyle())

            Button {
                viewModel.tapTempo()
            } label: {
                Label(L.tap, systemImage: "hand.tap.fill")
            }
            .controlSize(.large)

            Button {
                reset()
            } label: {
                Label(L.reset, systemImage: "arrow.counterclockwise")
            }
            .controlSize(.large)

            Spacer()
            Button {
                activeScreen = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                if let update = viewModel.updater.availableUpdate {
                    Circle()
                        .fill(Color.appAccent)
                        .frame(width: 9, height: 9)
                        .offset(x: 3, y: -3)
                        .help(L.updateAvailable(update.version))
                }
            }
            .help(L.settings)
        }
        .padding(20)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var outputDeviceBinding: Binding<UInt32> {
        Binding {
            viewModel.selectedOutputDeviceID ?? 0
        } set: { id in
            viewModel.selectOutputDevice(id == 0 ? nil : id)
        }
    }

    private var outputDeviceOptions: [UInt32] {
        [0] + viewModel.outputDevices.map(\.id)
    }

    private func outputDeviceTitle(_ id: UInt32) -> String {
        guard id != 0, let device = viewModel.outputDevices.first(where: { $0.id == id }) else {
            return L.systemDefault
        }
        return viewModel.localizedDeviceName(device.name, channels: device.outputChannelCount)
    }

    private var channelPairBinding: Binding<ChannelPair> {
        Binding {
            viewModel.selectedChannelPair
        } set: { pair in
            viewModel.selectChannelPair(pair)
        }
    }

    private func mainScreen() -> some View {
        VStack(spacing: 0) {
            header
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerMeasuredHeight = $0 }

            tempoPanel
                .padding(.horizontal, 20)
                .padding(.vertical, contentSpacing)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tempoMeasuredHeight = $0 }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    if viewModel.showPendulumSection {
                        pendulumPanel
                            .padding(.horizontal, 20)
                            .padding(.bottom, contentSpacing)
                    }

                    if !visibleSections.isEmpty {
                        lowerSectionTabs
                            .padding(.horizontal, 20)
                            .padding(.top, 20)
                            .padding(.bottom, contentSpacing)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollContentMeasuredHeight = $0 }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .layoutPriority(1)

            transportBar
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerMeasuredHeight = $0 }
        }
    }

    private var settingsScreen: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    activeScreen = .main
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Text(L.settings)
                    .font(.system(size: 26, weight: .semibold))

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(Color(nsColor: .controlBackgroundColor))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    controlRow(L.language) {
                        PopupSelector(
                            selection: $viewModel.selectedLanguage,
                            options: AppLanguage.allCases,
                            title: \.title
                        ) { title in
                            Text(title)
                        }
                    }

                    controlRow(L.theme) {
                        PopupSelector(
                            selection: $viewModel.selectedTheme,
                            options: AppTheme.allCases,
                            title: \.title
                        ) { title in
                            Text(title)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        sectionHeader(L.sections, collapsible: nil, isExpanded: true)

                        controlRow(L.pendulum) {
                            Toggle("", isOn: $viewModel.showPendulumSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        controlRow(L.pattern) {
                            Toggle("", isOn: $viewModel.showPatternSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        controlRow(L.practice) {
                            Toggle("", isOn: $viewModel.showPracticeSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        controlRow(L.phases) {
                            Toggle("", isOn: $viewModel.showPhasesSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        controlRow(L.mixer) {
                            Toggle("", isOn: $viewModel.showMixerSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        controlRow(L.output) {
                            Toggle("", isOn: $viewModel.showOutputSection)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                    }
                    .padding(.top, 10)

                    updatesSection

                    HStack(spacing: 12) {
                        Button(L.saveSettings) {
                            viewModel.saveCurrentSettingsAsResetPoint()
                        }

                        Button(L.resetToFactorySettings) {
                            viewModel.resetToFactorySettings()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 8)
                }
                .padding(.horizontal, 30)
                .padding(.top, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Text(AppVersion.displayText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
        }
        .frame(height: settingsWindowHeight, alignment: .top)
        .onChange(of: viewModel.showPendulumSection) { _, _ in viewModel.applySectionVisibilityChange() }
        .onChange(of: viewModel.showPatternSection) { _, _ in viewModel.applySectionVisibilityChange() }
        .onChange(of: viewModel.showPracticeSection) { _, _ in viewModel.applySectionVisibilityChange() }
        .onChange(of: viewModel.showPhasesSection) { _, _ in viewModel.applySectionVisibilityChange() }
        .onChange(of: viewModel.showMixerSection) { _, _ in viewModel.applySectionVisibilityChange() }
        .onChange(of: viewModel.showOutputSection) { _, _ in viewModel.applySectionVisibilityChange() }
    }

    private var updatesSection: some View {
        let updater = viewModel.updater

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(L.updates, collapsible: nil, isExpanded: true)

            controlRow(L.autoCheck) {
                PopupSelector(
                    selection: Binding(get: { updater.frequency }, set: { updater.frequency = $0 }),
                    options: UpdateFrequency.allCases,
                    title: \.title
                ) { title in
                    Text(title)
                }
            }

            HStack(spacing: 12) {
                if let update = updater.availableUpdate {
                    Button(L.installAndRestart) {
                        Task { await updater.install() }
                    }
                    .buttonStyle(PrimaryTransportButtonStyle())
                    .help(L.updateAvailable(update.version))
                } else {
                    Button(L.checkForUpdates) {
                        Task { await updater.check() }
                    }
                    .disabled(updater.isBusy || !UpdateManager.isBundled)
                }

                if updater.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.leading, 131)

            if let text = updateStatusText(updater) {
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 131)
            }
        }
        .padding(.top, 10)
    }

    private func updateStatusText(_ updater: UpdateManager) -> String? {
        if !UpdateManager.isBundled {
            return L.updateNotBundled
        }
        switch updater.status {
        case .idle:
            return nil
        case .checking:
            return L.checkingForUpdates
        case .upToDate:
            return L.upToDate
        case let .available(cast):
            let headline = L.updateAvailable(cast.version)
            guard let notes = cast.notes, !notes.isEmpty else { return headline }
            return "\(headline)\n\(notes)"
        case .installing:
            return L.installingUpdate
        case let .failed(error):
            return error.message
        }
    }

    private var lowerSectionTabs: some View {
        VStack(spacing: 10) {
            Picker("", selection: lowerSectionBinding) {
                ForEach(visibleSections, id: \.self) { section in
                    Text(sectionTitle(section)).tag(Optional(section))
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            if let activeSection, visibleSections.contains(activeSection) {
                activeSectionPanel(activeSection)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var visibleSections: [CollapsibleSection] {
        var sections: [CollapsibleSection] = []

        if viewModel.showPatternSection {
            sections.append(.pattern)
        }
        if viewModel.showPracticeSection {
            sections.append(.practice)
        }
        if viewModel.showPhasesSection {
            sections.append(.phases)
        }
        if viewModel.showMixerSection {
            sections.append(.mixer)
        }
        if viewModel.showOutputSection {
            sections.append(.output)
        }
        sections.append(.playlists)
        sections.append(.exchange)

        return sections
    }

    private var lowerSectionBinding: Binding<CollapsibleSection?> {
        Binding {
            activeSection
        } set: { selectedSection in
            withAnimation(.easeInOut(duration: 0.16)) {
                activeSection = activeSection == selectedSection ? nil : selectedSection
            }
        }
    }

    @ViewBuilder
    private func activeSectionPanel(_ section: CollapsibleSection) -> some View {
        switch section {
        case .pattern:
            patternPanel
        case .practice:
            practicePanel
        case .phases:
            phasesPanel
        case .mixer:
            mixerPanel
        case .output:
            outputPanel
        case .playlists:
            playlistsPanel
        case .exchange:
            exchangePanel
        }
    }

    private func sectionTitle(_ section: CollapsibleSection) -> String {
        switch section {
        case .pattern:
            L.pattern
        case .practice:
            L.practice
        case .phases:
            L.phases
        case .mixer:
            L.mixer
        case .output:
            L.output
        case .playlists:
            L.playlists
        case .exchange:
            L.importExport
        }
    }

    private func tabPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func section<Content: View>(
        _ title: String,
        collapsible: CollapsibleSection? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isExpanded = collapsible.map { activeSection == $0 } ?? true

        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title, collapsible: collapsible, isExpanded: isExpanded)

            if isExpanded {
                content()
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
                    .font(.body)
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
        withAnimation(.easeInOut(duration: 0.16)) {
            activeSection = activeSection == section ? nil : section
        }
    }

    private var beatUnitOptions: [Int] {
        [1, 2, 4, 8, 16, 32]
    }

    private func adjustBeatUnit(by offset: Int) {
        let currentIndex = currentBeatUnitIndex()
        let nextIndex = min(max(currentIndex + offset, 0), beatUnitOptions.count - 1)
        setBeatUnit(beatUnitOptions[nextIndex])
    }

    private func normalizeBeatUnitIfNeeded() {
        setBeatUnit(beatUnitOptions[currentBeatUnitIndex()])
    }

    private func currentBeatUnitIndex() -> Int {
        if let currentIndex = beatUnitOptions.firstIndex(of: viewModel.beatUnit) {
            return currentIndex
        }

        return beatUnitOptions.enumerated().min { lhs, rhs in
            abs(lhs.element - viewModel.beatUnit) < abs(rhs.element - viewModel.beatUnit)
        }?.offset ?? 2
    }

    private func setBeatUnit(_ beatUnit: Int) {
        guard viewModel.beatUnit != beatUnit else { return }
        viewModel.beatUnit = beatUnit
        viewModel.applyChangedTiming()
    }

    private func controlRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 117, alignment: .trailing)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func gainSlider(_ title: String, value: Binding<Double>, sound: Binding<MetronomeSound>) -> some View {
        controlRow(title) {
            HStack(spacing: 12) {
                Slider(value: value, in: 0...1)
                    .onChange(of: value.wrappedValue) { _, _ in viewModel.applyChangedTiming() }
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
                PopupSelector(
                    selection: sound,
                    options: MetronomeSound.allCases,
                    title: \.title
                ) { title in
                    Text(title)
                }
                .frame(width: 170)
                .onChange(of: sound.wrappedValue) { _, _ in viewModel.applyChangedTiming() }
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
        viewModel.resetToSavedSettings()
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

    private static var maxWindowHeight: CGFloat {
        if let screenHeight = NSScreen.main?.visibleFrame.height {
            return screenHeight - 120
        }
        return 1024
    }

    /// Smallest allowed window: header, tempo and footer. Everything between
    /// them scrolls once the window is shorter than the full layout.
    private var minWindowHeight: CGFloat {
        switch activeScreen {
        case .main:
            min(mainWindowHeight, chromeHeight)
        case .settings:
            settingsWindowHeight
        }
    }

    private var windowHeight: CGFloat {
        switch activeScreen {
        case .main:
            mainWindowHeight
        case .settings:
            settingsWindowHeight
        }
    }

    /// Header, tempo block and footer: the fixed part of the main screen.
    private var chromeHeight: CGFloat {
        headerMeasuredHeight + tempoMeasuredHeight + footerMeasuredHeight
    }

    /// Everything visible at once, capped to the screen.
    private var mainWindowHeight: CGFloat {
        min(Self.maxWindowHeight, chromeHeight + scrollContentMeasuredHeight)
    }

    private var settingsWindowHeight: CGFloat {
        min(Self.maxWindowHeight, headerHeight + settingsContentHeight + versionFooterHeight)
    }

    private var headerHeight: CGFloat { 67 }
    private var contentSpacing: CGFloat { 16 }
    private var settingsContentHeight: CGFloat { 545 }
    private var versionFooterHeight: CGFloat { 42 }
}

#Preview {
    MetronomeView()
        .frame(width: 640, height: 760)
}
