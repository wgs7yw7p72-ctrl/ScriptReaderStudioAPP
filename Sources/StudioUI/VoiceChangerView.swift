import AudioEngine
import CoreModels
import SwiftUI
import UniformTypeIdentifiers

public struct VoiceChangerView: View {
    @ObservedObject public var vm: VoiceChangerViewModel
    @AppStorage("changerWidth") private var width = 320.0
    @State private var historyOpen = true
    @State private var restoreHistory = false
    @State private var confirmMonitor = false
    @State private var isolate = false
    public let showInspector: Bool

    public init(vm: VoiceChangerViewModel, showInspector: Bool = true) {
        self.vm = vm
        self.showInspector = showInspector
    }

    public var body: some View {
        HStack(spacing: 12) {
            // Main Column: Floating Glass Capture Bar, Waveform A/B & Trim, Action Bar, History Card
            VStack(spacing: 12) {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            vm.toggleRecording()
                        } label: {
                            Label(
                                vm.countdown > 0
                                    ? "Cancel (\(vm.countdown))"
                                    : vm.isRecording
                                        ? String(format: "Stop (%.1fs)", vm.recordingElapsed) : "Record Mic",
                                systemImage: vm.isRecording ? "stop.circle.fill" : "mic.fill"
                            )
                            .frame(minWidth: 112)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(vm.isRecording ? .red : .accentColor)
                        .disabled(vm.isProcessing)

                        if vm.isRecording {
                            ProgressView(value: Double(vm.recordingLevel))
                                .frame(width: 68)
                                .tint(.red)
                        }

                        Button {
                            if vm.isLiveMonitoring { vm.toggleLiveMonitor() } else { confirmMonitor = true }
                        } label: {
                            Label(
                                vm.isLiveMonitoring ? "Stop Monitor" : "Live Monitor",
                                systemImage: vm.isLiveMonitoring ? "headphones.circle.fill" : "headphones"
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(vm.isLiveMonitoring ? .green : .secondary)
                        .disabled(vm.isRecording || vm.isProcessing || vm.countdown > 0)
                        .help(
                            "Hear the active voice profile & 6-band EQ live while speaking (use headphones to avoid feedback)"
                        )

                        if vm.isLiveMonitoring {
                            ProgressView(value: Double(vm.liveMonitorLevel))
                                .frame(width: 54)
                                .tint(.green)
                        }

                        Button {
                            vm.openImportPanel()
                        } label: {
                            Label("Import…", systemImage: "folder.badge.plus")
                        }.disabled(vm.isRecording || vm.isProcessing || vm.countdown > 0)

                        Spacer()

                        Text(vm.sourceDisplayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }

                    if vm.clipped && vm.isRecording {
                        Label(
                            "Peak near full scale. Lower your microphone level.",
                            systemImage: "exclamationmark.triangle"
                        ).foregroundStyle(.orange)
                    }
                    if vm.isLiveMonitoring {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.caption2)
                            Text("Live Headphone Monitor active — wear headphones to avoid speaker feedback.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                }
                .padding(12)
                .glassSurface(cornerRadius: 16, prominent: true)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            vm.isDropTargeted
                                ? Color.accentColor : (vm.isLiveMonitoring ? Color.green.opacity(0.6) : Color.clear),
                            style: StrokeStyle(lineWidth: 2, dash: vm.isDropTargeted ? [6] : [])
                        )
                )
                .onDrop(of: [.fileURL], isTargeted: $vm.isDropTargeted) { providers in
                    guard !vm.isRecording, !vm.isProcessing, vm.countdown == 0, let provider = providers.first else {
                        return false
                    }
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                            Task { @MainActor in vm.importMediaFile(url) }
                        } else if let url = item as? URL {
                            Task { @MainActor in vm.importMediaFile(url) }
                        }
                    }
                    return true
                }

                // Waveform & Synced A/B Player with Zoom, Region Loop, and Trim & Fade
                WaveformABView(
                    originalPeaks: vm.originalPeaks,
                    transformedPeaks: vm.transformedPeaks,
                    liveMicPeaks: vm.liveMicPeaks,
                    isRecording: vm.isRecording,
                    originalLoudness: vm.originalLoudness,
                    transformedLoudness: vm.transformedLoudness,
                    zoom: $vm.waveformZoom,
                    fadeInMs: $vm.trimFadeInMs,
                    fadeOutMs: $vm.trimFadeOutMs,
                    canUndoTrim: vm.canUndoTrim,
                    onTrimToRegion: { vm.trimToLoopRegion() },
                    onUndoTrim: { vm.undoTrim() },
                    comparing: vm.comparing, playback: vm.playbackEngine
                )
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )

                // Floating Glass Render & Export Action Bar
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Button {
                            vm.runVoiceTransform()
                        } label: {
                            Label(
                                vm.isProcessing ? "Rendering…" : "Apply Voice Change",
                                systemImage: "waveform.and.magnifyingglass"
                            )
                            .frame(minWidth: 164)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.sourceURL == nil || vm.isProcessing || vm.isRecording || vm.saving)

                        Button {
                            isolate = true
                        } label: {
                            Label("Voice Isolator", systemImage: "sparkles")
                        }
                        .help("100% Local Offline Voice Isolation (noise gate + speech-band focus)")
                        .disabled(vm.sourceURL == nil || vm.isProcessing || vm.isRecording || vm.saving)

                        Spacer()

                        Button("Export audio…") { vm.showExport = true }
                            .disabled(vm.sourceURL == nil || vm.isProcessing || vm.isRecording || vm.saving)
                    }
                    if vm.pending {
                        Label(
                            "Unapplied changes. Render again to update the processed take.",
                            systemImage: "exclamationmark.triangle")
                    }

                    if vm.isProcessing {
                        ProgressView(value: vm.processingProgress)
                    }

                    if vm.saving {
                        HStack { ProgressView().controlSize(.small); Button("Cancel export") { vm.saveTask?.cancel() } }
                    }
                    ExportStatus(status: vm.statusMessage, url: vm.lastExport)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .glassSurface(cornerRadius: 16)

                DisclosureGroup("Take history (\(vm.history.count))", isExpanded: $historyOpen) {
                    TakeList(vm: vm).frame(minHeight: 48, idealHeight: 112, maxHeight: 152)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Seamless Liquid Glass Voice Library, DSP Controls & 6-Band Visual EQ Drawer
            if showInspector {
                InspectorHandle(width: $width)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        GlassSection("Voice Library (\(vm.filteredVoices.count))") {
                            TextField("Search voices…", text: $vm.voiceSearchText)
                                .textFieldStyle(.roundedBorder)

                            HStack {
                                Text("Category").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Picker("Category", selection: $vm.selectedCategory) {
                                    ForEach(VoiceCategory.allCases) { cat in
                                        Text(cat.rawValue).tag(cat)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 178)
                            }

                            HStack {
                                Text("Profile").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Picker(
                                    "Voice Profile",
                                    selection: Binding(
                                        get: { vm.selectedVoiceID },
                                        set: { newID in
                                            if let match = vm.allVoices.first(where: { $0.id == newID }) {
                                                vm.selectVoice(match)
                                            }
                                        }
                                    )
                                ) {
                                    ForEach(vm.filteredVoices) { voice in
                                        Text(voice.name).tag(voice.id)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 178)
                            }

                            if let voice = vm.selectedVoice, let desc = voice.category {
                                Text(desc)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            HStack {
                                Button("Save Preset…") {
                                    vm.newPresetNameDraft = ""
                                    vm.isSavePresetSheetPresented = true
                                }
                                .controlSize(.small)
                                Spacer()
                                Button("Reset") {
                                    vm.resetSliders()
                                }
                                .controlSize(.small)
                            }
                        }

                        GlassSection("Processing Mode") {
                            Picker("Mode", selection: $vm.params.mode) {
                                ForEach(VoiceChangerMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)

                            Toggle("Remove Background Noise", isOn: $vm.params.removeBackgroundNoise)
                            Toggle("Speaker / Studio Boost", isOn: $vm.params.speakerBoost)
                        }

                        GlassSection("Voice Shaping") {
                            sliderRow(
                                title: "Pitch Shift",
                                valueText: String(format: "%+.1f st", vm.params.pitchShiftSemitones),
                                value: $vm.params.pitchShiftSemitones,
                                reset: VoiceChangerParameters().pitchShiftSemitones,
                                range: -12...12
                            )

                            sliderRow(
                                title: "Timbre / Formant Tilt",
                                valueText: vm.params.timbreTilt == 0
                                    ? "Neutral" : String(format: "%+.0f%%", vm.params.timbreTilt * 100),
                                value: $vm.params.timbreTilt, reset: VoiceChangerParameters().timbreTilt,
                                range: -1...1
                            )

                            sliderRow(
                                title: "Clarity + Presence",
                                valueText: "\(Int(vm.params.clarityPresence * 100))%",
                                value: $vm.params.clarityPresence, reset: VoiceChangerParameters().clarityPresence,
                                range: 0...1
                            )

                            sliderRow(
                                title: "Stability (Leveling)",
                                valueText: "\(Int(vm.params.stability * 100))%",
                                value: $vm.params.stability, reset: VoiceChangerParameters().stability,
                                range: 0...1
                            )

                            sliderRow(
                                title: "Style / Room Space",
                                valueText: "\(Int(vm.params.styleIntensity * 100))%",
                                value: $vm.params.styleIntensity, reset: VoiceChangerParameters().styleIntensity,
                                range: 0...1
                            )

                            sliderRow(
                                title: "Speed / Cadence",
                                valueText: String(format: "%.2fx", vm.params.rateMultiplier),
                                value: $vm.params.rateMultiplier, reset: VoiceChangerParameters().rateMultiplier,
                                range: 0.75...1.35
                            )
                        }

                        GlassSection("Equalizer") {
                            DisclosureGroup("6-Band Visual EQ", isExpanded: $vm.isEQDrawerExpanded) {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Toggle("Enable Custom EQ", isOn: $vm.params.customEQ.isEnabled)
                                            .font(.caption.weight(.medium))
                                        Spacer()
                                        Button("Flat") {
                                            vm.resetCustomEQ()
                                        }
                                        .controlSize(.small)
                                    }

                                    EQCurvePreview(
                                        gains: vm.params.customEQ.gainsArray, isEnabled: vm.params.customEQ.isEnabled
                                    )
                                    .frame(height: 54)

                                    Group {
                                        eqSliderRow(label: "95 Hz (Sub/Warmth)", value: $vm.params.customEQ.band95Hz)
                                        eqSliderRow(label: "180 Hz (Body)", value: $vm.params.customEQ.band180Hz)
                                        eqSliderRow(
                                            label: "320 Hz (Mud/Boxiness)", value: $vm.params.customEQ.band320Hz)
                                        eqSliderRow(label: "2.8 kHz (Presence)", value: $vm.params.customEQ.band2800Hz)
                                        eqSliderRow(
                                            label: "5.5 kHz (Articulation)", value: $vm.params.customEQ.band5500Hz)
                                        eqSliderRow(label: "8.5 kHz (Air/Sheen)", value: $vm.params.customEQ.band8500Hz)
                                    }
                                    .disabled(!vm.params.customEQ.isEnabled)
                                    .opacity(vm.params.customEQ.isEnabled ? 1.0 : 0.45)
                                }
                                .padding(.top, 8)
                            }
                        }
                    }
                    .padding(14)
                }
                .glassSurface(cornerRadius: 16)
                .frame(width: width)
                .disabled(vm.isProcessing)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onReceive(vm.playbackEngine.$isRegionLoopEnabled.removeDuplicates()) { trimming in
            if trimming && historyOpen { restoreHistory = true; historyOpen = false }
            if !trimming && restoreHistory { historyOpen = true; restoreHistory = false }
        }
        .alert("Use headphones before monitoring", isPresented: $confirmMonitor) {
            Button("Start monitoring") { vm.toggleLiveMonitor() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Speaker output can feed back into the microphone.")
        }
        .alert("Isolate speech?", isPresented: $isolate) {
            Button("Isolate speech") { vm.runLocalVoiceIsolator() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Reduce background noise and focus on speech. Compare the result with the original before exporting.")
        }
        .sheet(isPresented: $vm.showExport) { TakeExport(vm: vm, original: vm.transformedURL == nil) }
        .sheet(isPresented: $vm.isSavePresetSheetPresented) {
            SavePresetSheet(vm: vm)
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        reset: Double, range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.medium))
                Spacer()
                Text(valueText).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            preciseSlider(title, value, range, reset)
        }
    }

    private func preciseSlider(
        _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ reset: Double, step: Double = 0.01
    ) -> some View {
        HStack {
            Slider(value: value, in: range)
                .accessibilityLabel(label)
                .accessibilityValue(String(format: "%.2f", value.wrappedValue))
            TextField(
                label,
                value: Binding(
                    get: { value.wrappedValue },
                    set: {
                        if $0.isFinite { value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) }
                    }), format: .number.precision(.fractionLength(2))
            ).frame(width: 58)
            Button {
                value.wrappedValue = reset
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .accessibilityLabel("Reset " + label)
        }
    }

    private func eqSliderRow(label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.caption2.weight(.medium))
                Spacer()
                Text(String(format: "%+.1f dB", value.wrappedValue))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(abs(value.wrappedValue) > 0.1 ? Color.accentColor : Color.secondary)
            }
            preciseSlider(label, value, -12...12, 0, step: 0.5)
        }
    }
}

private struct EQCurvePreview: View {
    let gains: [Double]
    let isEnabled: Bool

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: 6, y: midY))
            zeroLine.addLine(to: CGPoint(x: size.width - 6, y: midY))
            context.stroke(
                zeroLine, with: .color(.secondary.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3]))

            guard gains.count == 6 else { return }
            let usableW = size.width - 16
            let stepX = usableW / 5.0
            let points: [CGPoint] = gains.enumerated().map { idx, gain in
                let x = 8 + CGFloat(idx) * stepX
                let norm = CGFloat(max(-12.0, min(12.0, gain)) / 12.0)
                let y = midY - norm * (midY - 7)
                return CGPoint(x: x, y: y)
            }

            var curve = Path()
            curve.move(to: points[0])
            for i in 1..<points.count {
                let prev = points[i - 1]
                let curr = points[i]
                let midX = (prev.x + curr.x) / 2
                curve.addCurve(
                    to: curr,
                    control1: CGPoint(x: midX, y: prev.y),
                    control2: CGPoint(x: midX, y: curr.y)
                )
            }

            let tint: Color = isEnabled ? .accentColor : .secondary.opacity(0.4)
            context.stroke(curve, with: .color(tint), lineWidth: 2)

            for pt in points {
                let dot = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(tint))
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct SavePresetSheet: View {
    @ObservedObject var vm: VoiceChangerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(vm.statusMessage).foregroundStyle(.secondary).lineLimit(2)
            Text("Save Custom Voice Preset")
                .font(.headline)
            Text("Saves your current sliders, 6-band EQ, and base profile locally for instant reuse.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Preset name (e.g., ASH Training Deep)", text: $vm.newPresetNameDraft)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Cancel") {
                    vm.isSavePresetSheetPresented = false
                }
                Button("Save Preset") {
                    vm.saveCurrentAsCustomPreset()
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.newPresetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

private struct TakeList: View {
    @ObservedObject var vm: VoiceChangerViewModel
    @State private var filter = ""
    @State private var a: ConversionRecord?
    @State private var rename: ConversionRecord?
    @State private var name = ""
    var body: some View {
        VStack {
            HStack {
                TextField("Find a take or profile", text: $filter)
                if let a { Button("Clear A · \(a.sourceName)") { self.a = nil }.lineLimit(1) }
            }
            if vm.history.isEmpty {
                Text("Processed recordings and isolated speech appear here.").foregroundStyle(.secondary)
            }
            List(
                vm.history.filter {
                    filter.isEmpty || ($0.sourceName + " " + $0.voiceName).localizedCaseInsensitiveContains(filter)
                }
            ) { record in
                HStack {
                    VStack(alignment: .leading) {
                        Text(record.sourceName).lineLimit(1)
                        Text(
                            "\(record.voiceName) · \(record.durationSeconds, specifier: "%.1f")s · \(record.createdAt.formatted())"
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Load") { vm.loadHistoryRecord(record) }
                    Button(a == nil ? "Set A" : "Compare B") {
                        if let a { vm.compare(a, record) } else { a = record }
                    }.disabled(a?.id == record.id)
                    Menu {
                        Button("Rename…") {
                            name = record.sourceName
                            rename = record
                        }
                        Button("Reveal in Finder") { vm.revealHistoryRecordInFinder(record) }
                        Button("Remove from history", role: .destructive) { vm.deleteHistoryRecord(record) }
                    } label: {
                        Label("Take actions", systemImage: "ellipsis").labelStyle(.iconOnly)
                    }.fixedSize()
                }
            }
        }.disabled(vm.isProcessing || vm.isRecording)
            .sheet(item: $rename) { item in
                VStack {
                    TextField("Take name", text: $name)
                    HStack {
                        Button("Cancel") { rename = nil }
                        Button("Rename") {
                            vm.rename(item, to: name)
                            rename = nil
                        }.keyboardShortcut(.defaultAction)
                    }
                }.padding(20).frame(width: 340)
            }
    }
}

private struct TakeExport: View {
    @ObservedObject var vm: VoiceChangerViewModel
    @State var original: Bool
    @State private var format = ExportFormat.wav
    @State private var seconds = 0.0
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Source", selection: $original) {
                if vm.sourceURL != vm.transformedURL {
                    Text(vm.comparing ? vm.comparisonNames[0] : "Original").tag(true)
                }
                if vm.transformedURL != nil { Text(vm.comparing ? vm.comparisonNames[1] : "Processed").tag(false) }
            }
            ExportOptions(
                title: vm.sourceDisplayName,
                source: vm.comparing ? (original ? "Take A" : "Take B") : (original ? "Original" : "Processed"),
                seconds: seconds, format: $format, target: $vm.loudnessTarget)
            if let levels = original ? vm.originalLoudness : vm.transformedLoudness {
                Text("Source quality · \(levels.formattedSummary) dBFS").monospacedDigit()
                Text(levels.peakDBFS >= -0.01 ? "Possible clipping at full scale" : "Peak below full scale")
            }
            if !original && vm.pending {
                Text("Last rendered take only. Unapplied edits are excluded.").foregroundStyle(.orange)
            }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Choose destination…") {
                    dismiss()
                    vm.exportTransformed(format: format, original: original)
                }.buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(width: 500)
            .task(id: original) {
                if let url = original ? vm.sourceURL : vm.transformedURL {
                    seconds = (try? await WaveformAnalyzer().durationSeconds(of: url)) ?? vm.sourceDuration
                }
            }
    }
}
