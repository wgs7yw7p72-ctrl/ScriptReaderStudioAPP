import AVFoundation
import AVKit
import SwiftUI
import UIKit

struct iOSAudioRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = .systemCyan
        picker.activeTintColor = .systemGreen
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct iOSScriptReaderView: View {
    @ObservedObject var studio: iOSStudioController
    @FocusState private var isScriptFocused: Bool
    @State private var voices = false
    @State private var expanded = false
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.dynamicTypeSize) var typeSize

    @ViewBuilder private var cueButtons: some View {
        if studio.voiceMode == .neural {
            Menu("Pause") {
                ForEach(["0.5", "1.0", "1.5", "2.5"], id: \.self) { seconds in
                    Button("\(seconds)s") {
                        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(
                            where: { $0.activationState == .foregroundActive }),
                            let editor = scene.keyWindow?.activeScriptInput
                        {
                            editor.insertText(" [pause \(seconds)s] ")
                        }
                    }
                }
            }
        }
    }

    private var voiceTitle: String {
        if studio.voiceMode == .neural { return iOSKokoroCatalog.voice(for: studio.selectedNeuralVoiceID).displayName }
        if studio.voiceMode == .personal { return "Personal Voice" }
        return studio.availableVoices.first { $0.identifier == studio.selectedVoiceID }?.name ?? "Apple voices"
    }

    private var voiceSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("On this device")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if studio.voiceMode == .neural {
                            Text("24 kHz Neural")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        } else if studio.voiceMode == .personal {
                            Text("My Own Voice")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.green.opacity(0.2), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }

                    Picker("Engine", selection: $studio.voiceMode) {
                        ForEach(iOSVoiceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityLabel("Voice synthesis engine")

                    if studio.voiceMode == .personal {
                        if studio.personalVoices.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Use your own voice via Apple Personal Voice (100% on-device).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 10) {
                                    Button(studio.personalVoiceStatusLabel) {
                                        if studio.personalVoiceAuthorized {
                                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                                UIApplication.shared.open(url)
                                            }
                                        } else {
                                            studio.requestPersonalVoiceAccess()
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .frame(minHeight: 44)
                                    .accessibilityLabel("Authorize or configure Apple Personal Voice")

                                    Button("Refresh") {
                                        studio.loadVoices()
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)
                                }
                                Text(
                                    "Create your voice once in iPhone Settings → Accessibility → Personal Voice, then tap Refresh."
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        } else {
                            HStack(spacing: 10) {
                                Picker("Personal Voice", selection: $studio.selectedPersonalVoiceID) {
                                    ForEach(studio.personalVoices, id: \.identifier) { voice in
                                        Text("\(voice.name) (My Voice)").tag(voice.identifier)
                                    }
                                }
                                .pickerStyle(.menu)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .accessibilityLabel("Personal voice selector")

                                Button("Test") {
                                    studio.testSelectedVoice()
                                }
                                .buttonStyle(.bordered)
                                .frame(minWidth: 56, minHeight: 44)
                                .accessibilityLabel("Test your personal voice")
                                .disabled(studio.isGenerating)
                            }
                        }
                    } else {
                        VStack(spacing: 10) {
                            VStack(alignment: .leading) {
                                TextField("Search voices", text: $query).textFieldStyle(.roundedBorder)
                                if studio.voiceMode == .neural {
                                    ForEach(
                                        iOSKokoroCatalog.voices.filter {
                                            query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query)
                                        }
                                    ) { voice in
                                        Button {
                                            studio.selectedNeuralVoiceID = voice.id
                                        } label: {
                                            HStack {
                                                Text(voice.displayName)
                                                Spacer()
                                                if studio.selectedNeuralVoiceID == voice.id {
                                                    Image(systemName: "checkmark")
                                                }
                                            }.frame(minHeight: 44)
                                        }
                                    }
                                } else {
                                    ForEach(
                                        studio.availableVoices.filter {
                                            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                                        }, id: \.identifier
                                    ) { voice in
                                        Button {
                                            studio.selectedVoiceID = voice.identifier
                                        } label: {
                                            HStack {
                                                Text("\(voice.name) · \(voice.language)")
                                                Spacer()
                                                if studio.selectedVoiceID == voice.identifier {
                                                    Image(systemName: "checkmark")
                                                }
                                            }.frame(minHeight: 44)
                                        }
                                    }
                                }
                            }
                            Button("Test") {
                                studio.testSelectedVoice()
                            }
                            .buttonStyle(.bordered)
                            .frame(minWidth: 56, minHeight: 44)
                            .accessibilityLabel("Test selected voice")
                            .disabled(studio.isGenerating)
                        }
                    }
                }
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            }
            .navigationTitle("Choose a voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { voices = false } }
        }
    }

    private var transport: some View {
        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())) {
            if studio.isSpeaking || studio.isPaused {
                Button {
                    isScriptFocused = false
                    studio.stopSpeaking()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "stop.fill")
                        Text("Stop")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .accessibilityLabel("Stop playback")

                Button {
                    isScriptFocused = false
                    studio.togglePauseResume()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: studio.isPaused ? "play.fill" : "pause.fill")
                        Text(studio.isPaused ? "Resume" : "Pause")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(studio.isPaused ? "Resume playback" : "Pause playback")
            } else {
                Button {
                    isScriptFocused = false
                    if studio.isGenerating {
                        studio.stopSpeaking()
                    } else {
                        studio.speakScript()
                    }
                } label: {
                    HStack(spacing: 8) {
                        if studio.isGenerating {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "play.fill")
                        }
                        Text(studio.isGenerating ? "Cancel generation" : "Play Script")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(studio.isGenerating ? "Cancel generation" : "Play script")
            }

            if let wavURL = studio.lastRenderedURL, studio.currentAudio {
                ShareLink(item: wavURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.headline)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Share synthesized audio file")
            }
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82),
            value: studio.isSpeaking || studio.isPaused)

    }
    @ViewBuilder private var generationStatus: some View {
        if studio.isGenerating {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Generating Speech On-Device…")
                            .font(.subheadline.weight(.semibold))
                        Text(
                            studio.generationDetail.isEmpty ? "Preparing local neural voice…" : studio.generationDetail
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(Int((studio.generationProgress * 100).rounded()))%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                ProgressView(value: max(0.02, studio.generationProgress), total: 1.0)
                    .tint(.accentColor)
            }
            .padding(14)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "Generating speech on device, \(Int((studio.generationProgress * 100).rounded())) percent complete")
        }

    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button {
                        voices = true
                    } label: {
                        HStack {
                            Image(systemName: "waveform")
                            Text(voiceTitle).multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.frame(minHeight: 44)
                    }.accessibilityHint("Choose and test a voice")
                    VStack(alignment: .leading, spacing: 10) {
                        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())) {
                            Text("Script")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            if isScriptFocused {
                                Button {
                                    isScriptFocused = false
                                } label: {
                                    Image(systemName: "keyboard.chevron.compact.down")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .accessibilityLabel("Dismiss keyboard")
                            }

                            PasteButton(payloadType: String.self) { strings in
                                isScriptFocused = false
                                if let pasted = strings.first {
                                    studio.applyPastedText(pasted)
                                }
                            }
                            .labelStyle(.iconOnly)
                            .buttonBorderShape(.roundedRectangle)
                            .controlSize(.small)
                            .accessibilityLabel("Paste text from clipboard")

                            Button {
                                isScriptFocused = false
                                studio.copyScriptToClipboard()
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Copy script text to clipboard")

                            Button("Clear") {
                                isScriptFocused = false
                                studio.clearScript()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Clear script text")
                        }
                        if let previous = studio.previousScript {
                            Button("Undo clear or paste") {
                                studio.scriptText = previous
                                studio.previousScript = nil
                            }
                        }
                        TextEditor(text: $studio.scriptText)
                            .focused($isScriptFocused)
                            .frame(minHeight: 240)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(
                                Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14)
                            )
                            .accessibilityLabel("Script text editor")

                        HStack(spacing: 10) {
                            Label(
                                "\(studio.scriptWordCount) \(studio.scriptWordCount == 1 ? "word" : "words")",
                                systemImage: "text.word.spacing"
                            )
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundStyle(.secondary)

                            Spacer()

                            Label(
                                "Est. \(studio.formattedEstimatedDuration)",
                                systemImage: "clock"
                            )
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(studio.scriptWordCount > 0 ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                (studio.scriptWordCount > 0
                                    ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.12)),
                                in: Capsule()
                            )
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            "\(studio.scriptWordCount) words, estimated reading time \(studio.formattedEstimatedDuration)"
                        )

                        DisclosureGroup("Delivery settings") {
                            Toggle(
                                "Pronunciation Rules (\(studio.pronunciationRules.count))", isOn: $studio.applyASHRules
                            )
                            .font(.subheadline)

                            HStack {
                                Text("Speed")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if studio.voiceMode == .neural {
                                    Slider(value: $studio.neuralSpeed, in: 0.75...1.35, step: 0.05)
                                        .accessibilityLabel("Neural speech speed")
                                        .accessibilityValue(String(format: "%.2f times", studio.neuralSpeed))
                                    Text(String(format: "%.2fx", studio.neuralSpeed))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 42, alignment: .trailing)
                                } else {
                                    Slider(value: $studio.speakingRate, in: 0.30...0.65)
                                        .accessibilityLabel("Apple and personal voice speaking rate")
                                    Text(String(format: "%.2fx", studio.speakingRate / 0.50))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 42, alignment: .trailing)
                                }
                            }
                        }
                    }.padding(.vertical, 4)

                    generationStatus
                    HStack(spacing: 8) {
                        Image(systemName: "headphones")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text("Output: \(studio.activeAudioRouteName)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        iOSAudioRoutePicker()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Choose Bluetooth or AirPlay audio output")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    if studio.lastRenderedURL != nil && !studio.currentAudio {
                        Text("Audio is out of date. Play the current neural script to share it.").font(.callout)
                    }
                    Text(studio.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Status: \(studio.statusText)")
                }
                .padding()
            }
            .frame(maxWidth: 780)
            .safeAreaInset(edge: .bottom) {
                transport
                    .padding(.horizontal).padding(.vertical, 6).background(.bar)
            }
            .sheet(isPresented: $voices) { voiceSheet }
            .fullScreenCover(isPresented: $expanded) {
                NavigationStack {
                    TextEditor(text: $studio.scriptText).padding().accessibilityLabel("Full script")
                        .navigationTitle("Edit script").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { expanded = false } }
                            ToolbarItemGroup(placement: .keyboard) { cueButtons }
                        }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                if isScriptFocused {
                    isScriptFocused = false
                }
            }
            .navigationTitle("Script Reader")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        expanded = true
                    } label: {
                        Label("Full screen", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    cueButtons
                    Spacer()
                    Button("Done") {
                        isScriptFocused = false
                    }
                }
            }
        }
    }
}

extension UIView {
    fileprivate var activeScriptInput: UITextView? {
        if let text = self as? UITextView, text.isFirstResponder { return text }
        return subviews.lazy.compactMap { $0.activeScriptInput }.first
    }
}
