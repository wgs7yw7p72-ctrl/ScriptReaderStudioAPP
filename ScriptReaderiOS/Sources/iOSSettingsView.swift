import SwiftUI
import UIKit

struct iOSSettingsView: View {
    @AppStorage("appearance") private var appearance = "System"
    @ObservedObject var studio: iOSStudioController

    @State private var newWrittenTerm: String = ""
    @State private var newSpokenForm: String = ""
    @State private var editingRule: iOSPronunciationRule?
    @State private var showResetConfirm: Bool = false
    @FocusState private var focusedField: SettingsField?

    private enum SettingsField: Hashable {
        case written, spoken
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Appearance", selection: $appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0).tag($0) }
                }
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "person.wave.2.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Apple Personal Voice")
                                .font(.subheadline.weight(.semibold))
                            Text(studio.personalVoiceStatusLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(studio.personalVoices.isEmpty ? "Set Up" : "Use") {
                            if !studio.personalVoices.isEmpty {
                                studio.voiceMode = .personal
                                studio.statusText = "Switched to your Personal Voice."
                            } else if studio.personalVoiceAuthorized {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } else {
                                studio.requestPersonalVoiceAccess()
                            }
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Configure or switch to your Apple Personal Voice")
                    }
                } header: {
                    Text("My Own Voice (100% On-Device)")
                } footer: {
                    Text("Your Personal Voice is trained and stored encrypted on your iPhone in Settings → Accessibility → Personal Voice. Script Reader Studio never copies or uploads your voice.")
                }

                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "wave.3.right.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Active Output: \(studio.activeAudioRouteName)")
                                .font(.subheadline.weight(.semibold))
                            Text("Routes narration & mic recording through AirPods, Bluetooth headphones, or speakers.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        iOSAudioRoutePicker()
                            .frame(width: 36, height: 36)
                            .accessibilityLabel("Choose Bluetooth or AirPlay audio device")
                    }

                    Button {
                        studio.requestBluetoothPermission()
                    } label: {
                        Label(studio.bluetoothPermissionLabel, systemImage: "dot.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    }
                    .accessibilityLabel("Request Bluetooth device permission")
                } header: {
                    Text("Bluetooth & Audio Output")
                }

                Section {
                    Picker("Default Engine", selection: $studio.voiceMode) {
                        ForEach(iOSVoiceMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .accessibilityLabel("Default voice synthesis engine")

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Neural Speed")
                            Spacer()
                            Text(String(format: "%.2fx", studio.neuralSpeed))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $studio.neuralSpeed, in: 0.75...1.35, step: 0.05)
                            .accessibilityLabel("Kokoro neural voice speed")
                            .accessibilityValue(String(format: "%.2f times", studio.neuralSpeed))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Apple & My Voice Rate")
                            Spacer()
                            Text(String(format: "%.2fx", studio.speakingRate / 0.50))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $studio.speakingRate, in: 0.30...0.65)
                            .accessibilityLabel("Apple and Personal Voice speaking rate")
                            .accessibilityValue(String(format: "%.2f times", studio.speakingRate / 0.50))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Voice Pitch / Warmth")
                            Spacer()
                            Text(String(format: "%.2f", studio.voicePitch))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $studio.voicePitch, in: 0.75...1.25, step: 0.02)
                            .accessibilityLabel("Apple and Personal Voice pitch")
                            .accessibilityValue(String(format: "%.2f", studio.voicePitch))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Sentence Pause")
                            Spacer()
                            Text("\(studio.sentencePauseMs) ms")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(studio.sentencePauseMs) },
                                set: { studio.sentencePauseMs = Int($0.rounded()) }
                            ),
                            in: 0...1500,
                            step: 50
                        )
                        .accessibilityLabel("Sentence pause duration")
                        .accessibilityValue("\(studio.sentencePauseMs) milliseconds")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Paragraph Pause")
                            Spacer()
                            Text("\(studio.paragraphPauseMs) ms")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(studio.paragraphPauseMs) },
                                set: { studio.paragraphPauseMs = Int($0.rounded()) }
                            ),
                            in: 0...3000,
                            step: 100
                        )
                        .accessibilityLabel("Paragraph pause duration")
                        .accessibilityValue("\(studio.paragraphPauseMs) milliseconds")
                    }
                } header: {
                    Text("Speech & Delivery")
                }

                Section {
                    Toggle("Apply Pronunciation Rules", isOn: $studio.applyASHRules)

                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Written term (e.g., eMAR)", text: $newWrittenTerm)
                            .focused($focusedField, equals: .written)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Written term to replace")
                        TextField("Spoken form (e.g., E Mar)", text: $newSpokenForm)
                            .focused($focusedField, equals: .spoken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Spoken pronunciation form")
                        Button {
                            focusedField = nil
                            studio.addPronunciationRule(written: newWrittenTerm, spoken: newSpokenForm)
                            newWrittenTerm = ""
                            newSpokenForm = ""
                        } label: {
                            Label("Add Pronunciation Rule", systemImage: "plus.circle.fill")
                                .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(
                            newWrittenTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                            newSpokenForm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                    .padding(.vertical, 4)

                    ForEach(studio.pronunciationRules) { rule in
                        Button {
                            focusedField = nil
                            editingRule = rule
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rule.written)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("→ \(rule.spoken)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "pencil")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 40)
                        }
                        .accessibilityLabel("Edit rule \(rule.written), pronounced \(rule.spoken)")
                    }
                    .onDelete(perform: studio.deletePronunciationRules)

                    Button(role: .destructive) {
                        focusedField = nil
                        showResetConfirm = true
                    } label: {
                        Label("Reset Rules to Defaults", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Pronunciation Rules (\(studio.pronunciationRules.count))")
                } footer: {
                    Text("Tap any rule to edit, swipe left to delete. Saved locally on your iPhone.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
            }
            .sheet(item: $editingRule) { rule in
                iOSEditRuleSheet(rule: rule) { updated in
                    studio.updatePronunciationRule(updated)
                }
            }
            .alert("Reset Pronunciation Rules?", isPresented: $showResetConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Reset to Defaults", role: .destructive) {
                    studio.resetPronunciationRules()
                }
            } message: {
                Text("This replaces your custom list with the default pronunciation rules.")
            }
        }
    }
}

private struct iOSEditRuleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var written: String
    @State private var spoken: String
    private let ruleID: UUID
    private let onSave: (iOSPronunciationRule) -> Void

    init(rule: iOSPronunciationRule, onSave: @escaping (iOSPronunciationRule) -> Void) {
        self.ruleID = rule.id
        self._written = State(initialValue: rule.written)
        self._spoken = State(initialValue: rule.spoken)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Written Term") {
                    TextField("Written term", text: $written)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Spoken Form") {
                    TextField("Spoken form", text: $spoken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle("Edit Rule")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(iOSPronunciationRule(id: ruleID, written: written, spoken: spoken))
                        dismiss()
                    }
                    .disabled(
                        written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
