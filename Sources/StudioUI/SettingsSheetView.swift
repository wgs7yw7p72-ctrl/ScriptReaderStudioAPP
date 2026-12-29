import AVFoundation
import AppKit
import CoreModels
import SwiftUI

public struct SettingsSheetView: View {
    @ObservedObject public var appState: AppState

    @AppStorage("recoverDrafts") private var recovery = false
    @AppStorage("fontSize") private var size = 16.0
    @AppStorage("lineNumbers") private var numbers = false
    @AppStorage("cueColor") private var color = true
    @AppStorage("defaultVoice") private var voice = ""
    @AppStorage("micUID") private var mic = ""
    @AppStorage("countIn") private var countIn = false
    @AppStorage("exportKey") private var exportKey = "e"
    @AppStorage("playKey") private var shortcut = "p"
    @AppStorage("startupTab") private var startup = "Script Reader"
    @AppStorage("defaultFormat") private var format = "m4a"
    @AppStorage("defaultTarget") private var target = "Off"
    @State private var message = ""
    @State private var devices: [AVCaptureDevice] = []
    @ObservedObject var changer: VoiceChangerViewModel

    public init(appState: AppState) {
        self.appState = appState
        self.changer = appState.voiceChangerVM
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Studio Preferences")
                .font(.headline)

            Text(
                "Script Reader Studio runs 100% locally on your Mac with zero internet connections and zero cloud uploads. Audio duration is bounded only by available local disk space and memory."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Form {
                        Section("General") {
                            Picker("Appearance", selection: $appState.theme) {
                                ForEach(StudioTheme.allCases) { Text($0.rawValue).tag($0) }
                            }
                            Picker("Open at launch", selection: $startup) {
                                ForEach(StudioTab.allCases) { Text($0.rawValue).tag($0.rawValue) }
                            }
                            Picker("Play / pause shortcut", selection: $shortcut) {
                                ForEach(["p", "r", "l", "k"], id: \.self) { Text("⌘⌥" + $0.uppercased()).tag($0) }
                            }
                        }
                        Picker("Export shortcut", selection: $exportKey) {
                            ForEach(["e", "x", "u", "j"], id: \.self) { Text("⌘⌥" + $0.uppercased()).tag($0) }
                        }
                        Section("Editor & accessibility") {
                            Stepper("Script size · \(Int(size)) pt", value: $size, in: 12...36)
                            Toggle("Line numbers", isOn: $numbers)
                            Toggle("Distinguish cues with color", isOn: $color)
                            Toggle("Recover open scripts on this Mac", isOn: $recovery).onChange(of: recovery) {
                                enabled in
                                if enabled {
                                    appState.scriptReaderVM.saveDrafts()
                                } else {
                                    do { try appState.historyStore.clearDrafts() } catch {
                                        message = error.localizedDescription
                                    }
                                }
                            }
                            Text(
                                "Recovery keeps all open scripts and their revisions locally until disabled or cleared. Project files include up to 20 saved versions."
                            ).font(.callout)
                        }
                        Section("Voice & audio") {
                            Picker("Default voice", selection: $voice) {
                                Text("First available").tag("")
                                ForEach(appState.scriptReaderVM.systemVoices) { Text($0.name).tag($0.id) }
                            }
                            Picker("Microphone", selection: $mic) {
                                Text("System default").tag("")
                                ForEach(devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                            }.onAppear {
                                devices =
                                    AVCaptureDevice.DiscoverySession(
                                        deviceTypes: [.builtInMicrophone, .externalUnknown], mediaType: .audio,
                                        position: .unspecified
                                    ).devices
                            }
                            Toggle("Three-second recording countdown", isOn: $countIn)
                            Button("Sound output settings…") { appState.scriptReaderVM.openSoundOutputSettings() }
                            Button("Pronunciation dictionary…") {
                                appState.isSettingsPresented = false
                                appState.selectedTab = .scriptReader
                                appState.scriptReaderVM.isRulesSheetPresented = true
                            }
                        }
                        Section("Export defaults") {
                            Picker("Format", selection: $format) {
                                ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0.rawValue) }
                            }.onChange(of: format) {
                                appState.scriptReaderVM.exportFormat = ExportFormat(rawValue: $0) ?? .m4a
                            }
                            Picker("Loudness", selection: $target) {
                                ForEach(LoudnessTarget.allCases) { Text($0.label).tag($0.rawValue) }
                            }.onChange(of: target) {
                                appState.scriptReaderVM.loudnessTarget = LoudnessTarget(rawValue: $0) ?? .off
                            }
                        }
                    }.formStyle(.columns).padding(12)
                    GroupBox("Custom Voice Presets (\(changer.customPresets.count))") {
                        if changer.customPresets.isEmpty {
                            Text("No custom presets saved yet. Use 'Save as Preset…' in the Voice Changer tab.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                        } else {
                            List(changer.customPresets) { preset in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name).font(.callout.weight(.medium))
                                        Text("Base: \(preset.basePreset.displayName)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        changer.deleteCustomPreset(preset)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Delete preset \(preset.name)")
                                }
                            }
                            .frame(height: 110)
                        }
                    }

                    GroupBox("Local Storage & Privacy") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(appState.historyStore.baseDirectory.path)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button("Reveal in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([appState.historyStore.baseDirectory]
                                    )
                                }
                                .controlSize(.small)
                            }
                            Text(
                                "Takes · \(usage(appState.historyStore.audioCacheDirectory))     Temporary previews · \(usage(appState.historyStore.previewDirectory))"
                            )
                            Button("Clear temporary previews") {
                                let reader = appState.scriptReaderVM
                                reader.stopPlayback()
                                reader.previewCache = nil
                                reader.rawCache = nil
                                reader.invalidateAudio()
                                do {
                                    try appState.historyStore.clearPreviews()
                                    message = "Temporary previews cleared."
                                } catch { message = error.localizedDescription }
                            }
                            Text(message)
                            Text(ComplianceInfo.nonPHINotice)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(6)
                    }

                    Text(
                        "Script Reader Studio · "
                            + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
                                ?? "Development build"))
                }
            }
            HStack {
                Button {
                    appState.isSettingsPresented = false
                    appState.isLegalCenterPresented = true
                } label: {
                    Label("Open Legal & Privacy Center…", systemImage: "hand.raised.fill")
                }
                Spacer()
                Button("Done") {
                    appState.isSettingsPresented = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 590, height: 596)
    }

    private func usage(_ directory: URL) -> String {
        let files =
            (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]))
            ?? []
        let total = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
    }
}
