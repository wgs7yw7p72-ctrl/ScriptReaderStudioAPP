import CoreModels
import SwiftUI

public struct ScriptReaderView: View {
    @ObservedObject public var vm: ScriptReaderViewModel
    @State private var focus = false
    @AppStorage("readerWidth") private var width = 316.0
    public let showInspector: Bool

    public init(vm: ScriptReaderViewModel, showInspector: Bool = true) {
        self.vm = vm
        self.showInspector = showInspector
    }

    public var body: some View {
        HStack(spacing: 12) {
            // Main Column: Script Toolbar, Editor, Cue Preview & Floating Glass Transport Dock
            VStack(spacing: 12) {
                ReaderTools(vm: vm, focus: $focus)
                HStack(spacing: 8) {
                    Menu {
                        Section("Pause Tags") {
                            Button("[pause 0.5s]") { vm.insertTag("[pause 0.5s]") }
                            Button("[pause 1.0s]") { vm.insertTag("[pause 1.0s]") }
                            Button("[pause 1.5s]") { vm.insertTag("[pause 1.5s]") }
                            Button("[pause 2.5s]") { vm.insertTag("[pause 2.5s]") }
                        }
                        Section("Delivery Tone") {
                            Button("[tone: warm]") { vm.insertTag("[tone: warm]") }
                            Button("[tone: calm]") { vm.insertTag("[tone: calm]") }
                            Button("[tone: urgent]") { vm.insertTag("[tone: urgent]") }
                            Button("[tone: emphasis]") { vm.insertTag("[tone: emphasis]") }
                            Button("[tone: neutral]") { vm.insertTag("[tone: neutral]") }
                            Button("*Emphasize Word*") { vm.insertTag("*key point*") }
                        }
                        Section("Rate Modifiers") {
                            Button("[rate: 0.85] (Slower emphasis)") { vm.insertTag("[rate: 0.85]") }
                            Button("[rate: 1.0] (Normal speed)") { vm.insertTag("[rate: 1.0]") }
                            Button("[rate: 1.15] (Brisk)") { vm.insertTag("[rate: 1.15]") }
                        }
                        Section("Multi-Voice Dialogue") {
                            ForEach(vm.systemVoices.filter { $0.engine == vm.selectedVoice?.engine }) { voice in
                                Button(voice.name) { vm.insertTag("[voice: \(voice.name)]") }
                            }
                            Button("[voice: default]") { vm.insertTag("[voice: default]") }
                        }
                    } label: {
                        Label("Insert cue", systemImage: "timer")
                    }
                    .fixedSize()

                    Button {
                        vm.isRulesSheetPresented = true
                    } label: {
                        Label("Rules (\(vm.pronunciationRules.count))", systemImage: "text.book.closed")
                    }

                    Toggle(isOn: $vm.showCuePreview) {
                        Label("Cues (\(vm.parsedSegments.count))", systemImage: "list.bullet.rectangle")
                    }
                    .toggleStyle(.button)

                    Spacer()

                    Text(
                        "\(vm.stats.wordCount) \(vm.stats.wordCount == 1 ? "word" : "words") · Est. \(vm.stats.formattedHumanRuntime)"
                    )
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                ScriptEditor(vm: vm).frame(minHeight: 88).clipShape(RoundedRectangle(cornerRadius: 8))
                if let warning = vm.cueWarnings.first {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).lineLimit(1)
                }
                if vm.showCuePreview {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cues · Select to play from here")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .tracking(0.4)
                        List(vm.parsedSegments) { seg in
                            Button {
                                vm.locate(seg.index)
                                vm.playFromSegment(seg.index)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Text("#\(seg.index + 1)")
                                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                        .foregroundStyle(
                                            vm.activeSegmentIndex == seg.index ? Color.accentColor : .secondary
                                        )
                                        .frame(width: 28, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(seg.spoken)
                                            .font(.caption)
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        HStack(spacing: 8) {
                                            Text("Pause: \(seg.pauseAfterMs) ms")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                            if seg.tone != .neutral {
                                                Text("Tone: \(seg.tone.rawValue)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.purple)
                                            }
                                            if let r = seg.rateMultiplier {
                                                Text(String(format: "Rate: %.2fx", r))
                                                    .font(.caption2)
                                                    .foregroundStyle(.orange)
                                            }
                                            if let v = seg.voiceNameOverride {
                                                Text("Voice: \(v)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.teal)
                                            }
                                        }
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 2)
                        }
                        .listStyle(.inset)
                        .frame(height: 136)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(
                                Color.primary.opacity(0.08)))
                    }
                }

                // Floating Glass Transport & Export Dock
                VStack(spacing: 8) {
                    if vm.isExporting {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(vm.operation) (\(Int((vm.progress * 100).rounded()))%)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("Working on this Mac")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Cancel") {
                                vm.stopPlayback()
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Cancel " + vm.operation)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityElement(children: .contain)
                    }

                    ReaderTimeline(vm: vm)
                    HStack(spacing: 8) {
                        Button {
                            vm.togglePlayPause()
                        } label: {
                            if vm.isExporting {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Working…")
                                }
                                .frame(minWidth: 96)
                            } else {
                                Label(
                                    vm.isPlaying ? (vm.isPaused ? "Resume" : "Pause") : "Play raw",
                                    systemImage: vm.isPlaying && !vm.isPaused ? "pause.fill" : "play.fill"
                                )
                                .frame(minWidth: 48)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(vm.isExporting)

                        Button {
                            vm.playMasteredPreview()
                        } label: {
                            Label(
                                vm.isMasteredPreviewPlaying ? "Stop preview" : "Preview finish",
                                systemImage: vm.isMasteredPreviewPlaying ? "stop.circle.fill" : "sparkles"
                            )
                        }
                        .disabled(vm.isExporting)
                        .help("Render and audition with Vocal Warmth & Natural Prosody mastering")

                        Button {
                            vm.stopPlayback()
                        } label: {
                            Image(systemName: "stop.fill")
                        }
                        .accessibilityLabel("Stop playback")

                        Spacer()

                        Menu("More") {
                            Button("Send to Voice Changer") { vm.sendToVoiceChanger() }
                            Button("Batch export…") { vm.exportBatchScripts() }.disabled(vm.batchRunning)
                            Button("Export queue") { vm.panel = .queue }
                        }.fixedSize().disabled(vm.isExporting)
                        Button {
                            vm.panel = .export
                        } label: {
                            Label("Export…", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(vm.isExporting)
                    }

                    if vm.batchRunning {
                        Button("Exporting \(vm.batchResults.count + 1) of \(vm.batchFiles.count) · View queue") {
                            vm.panel = .queue
                        }
                    }
                    ExportStatus(status: vm.statusText, url: vm.lastExport)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .glassSurface(cornerRadius: 16, prominent: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Liquid Glass Voice & Mastering Inspector (seamless, no HSplitView seam)
            if showInspector && !focus {
                InspectorHandle(width: $width)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        GlassSection("Voice") {
                            Picker("Voice", selection: $vm.selectedVoiceID) {
                                ForEach(vm.systemVoices) { voice in
                                    Text(voice.name.components(separatedBy: " — ").first ?? voice.name).tag(voice.id)
                                }
                            }
                            .labelsHidden()

                            HStack(spacing: 6) {
                                if let voice = vm.selectedVoice {
                                    Text(
                                        voice.category == "Personal Voice" ? "Playback only" : voice.engine.displayName
                                    )
                                    .font(.callout).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    vm.auditionSelectedVoice()
                                } label: {
                                    Label("Test", systemImage: "speaker.wave.2")
                                }
                                .controlSize(.small)
                                .help("Audition the selected voice")

                                Button("Refresh") {
                                    vm.refreshVoices()
                                }
                                .controlSize(.small)
                            }

                            DisclosureGroup("Personal Voice & audio output") {

                                HStack(spacing: 8) {
                                    Image(systemName: "person.wave.2.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("My Own Voice (Personal Voice)")
                                            .font(.caption.weight(.semibold))
                                        Text("Read scripts aloud in your own on-device Apple Personal Voice.")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(vm.personalVoiceStatusLabel) {
                                        vm.requestOrSelectPersonalVoice()
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Use my own Apple Personal Voice")
                                    .accessibilityHint(
                                        "Requests permission to use your on-device Apple Personal Voice or opens Accessibility Settings."
                                    )
                                }

                                HStack(spacing: 8) {
                                    Image(systemName: "headphones")
                                        .foregroundStyle(Color.accentColor)
                                        .accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Bluetooth & Audio Output")
                                            .font(.caption.weight(.semibold))
                                        Text("Use connected AirPods, headphones, or speakers.")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(vm.bluetoothStatusLabel) {
                                        vm.requestBluetoothAccess()
                                    }
                                    .controlSize(.small)
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("Request Bluetooth permission for connected audio devices")

                                    Button("Sound…") {
                                        vm.openSoundOutputSettings()
                                    }
                                    .controlSize(.small)
                                    .help("Open macOS Sound output settings")
                                }
                            }

                        }
                        GlassSection("Voice finish") {
                            HStack {
                                Text("Preset").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Picker(
                                    "Preset",
                                    selection: Binding(
                                        get: { vm.selectedPreset },
                                        set: { vm.applyPreset($0) }
                                    )
                                ) {
                                    ForEach(ScriptPreset.allCases) { preset in
                                        Text(preset.rawValue).tag(preset)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 175)
                            }

                            HStack {
                                Text("Voice Finish").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Picker("Voice Finish", selection: $vm.params.masteringProfile) {
                                    ForEach(TTSMasteringProfile.allCases) { profile in
                                        Text(profile.rawValue).tag(profile)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 175)
                                .disabled(!vm.params.studioEQEnabled)
                            }

                            HStack {
                                Text("Loudness").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Picker("Loudness", selection: $vm.loudnessTarget) {
                                    ForEach(LoudnessTarget.allCases) { target in
                                        Text(target.label).tag(target)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 175)
                            }

                            Toggle("Natural Prosody & SSML Pauses", isOn: $vm.params.naturalProsodyEnabled)
                            Toggle("Vocal Warmth & De-Sibilance", isOn: $vm.params.studioEQEnabled)
                            Toggle("ASH Pronunciation Rules", isOn: $vm.params.usePronunciationRules)
                        }

                        GlassSection("Delivery & Pauses") {
                            sliderRow(
                                title: "Speaking Rate",
                                valueText: String(format: "%.2fx", vm.params.rate / 0.50),
                                value: Binding(
                                    get: { Double(vm.params.rate) },
                                    set: { vm.params.rate = Float($0) }
                                ),
                                range: 0.32...0.65
                            )

                            sliderRow(
                                title: "Voice Warmth (Pitch)",
                                valueText: String(format: "%.2f", vm.params.pitchMultiplier),
                                value: Binding(
                                    get: { Double(vm.params.pitchMultiplier) },
                                    set: { vm.params.pitchMultiplier = Float($0) }
                                ),
                                range: 0.78...1.25
                            )

                            sliderRow(
                                title: "Sentence Pause",
                                valueText: "\(vm.params.sentencePauseMs) ms",
                                value: Binding(
                                    get: { Double(vm.params.sentencePauseMs) },
                                    set: { vm.params.sentencePauseMs = Int($0.rounded()) }
                                ),
                                range: 0...1500
                            )

                            sliderRow(
                                title: "Paragraph / Slide Pause",
                                valueText: "\(vm.params.paragraphPauseMs) ms",
                                value: Binding(
                                    get: { Double(vm.params.paragraphPauseMs) },
                                    set: { vm.params.paragraphPauseMs = Int($0.rounded()) }
                                ),
                                range: 0...3000
                            )
                        }
                    }
                    .padding(14)
                }
                .glassSurface(cornerRadius: 16)
                .frame(width: width)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .sheet(item: $vm.panel) { ReaderPanelView(vm: vm, panel: $0) }
        .sheet(isPresented: $vm.isRulesSheetPresented) {
            DictionarySheet(vm: vm, rules: vm.pronunciationRules)
        }
    }

    private func sliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.medium))
                Spacer()
                Text(valueText).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
                .accessibilityLabel(title)
                .accessibilityValue(valueText)
        }
    }
}
