import SwiftUI

struct iOSVoiceChangerView: View {
    @ObservedObject var studio: iOSStudioController
    @State private var started = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("MICROPHONE TAKE")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)

                        Button {
                            started = Date()
                            studio.toggleRecording()
                        } label: {
                            Label(
                                studio.isRecording ? "Stop Recording" : "Record Voice",
                                systemImage: studio.isRecording ? "stop.circle.fill" : "mic.fill"
                            )
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(studio.isRecording ? .red : .blue)
                        .disabled(studio.isRenderingTake)
                        .accessibilityHint("Records audio locally on your iPhone microphone")
                        if studio.isRecording {
                            HStack { Text("Recording"); Text(started, style: .timer).monospacedDigit() }.foregroundStyle(.red)
                        }
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("STUDIO DSP PRESET")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 10) {
                            ForEach(iOSVoicePreset.allCases) { preset in
                                let isSelected = studio.selectedPreset == preset
                                Button {
                                    if !studio.isRenderingTake { studio.selectedPreset = preset }
                                } label: {
                                    Text(preset.rawValue)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .padding(.horizontal, 6)
                                        .background(
                                            isSelected
                                                ? Color.blue.opacity(0.32)
                                                : Color.secondary.opacity(0.1),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                            }
                        }

                        Button {
                            studio.applyVoicePreset()
                        } label: {
                            Label("Apply Voice Change", systemImage: "wand.and.stars")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(studio.recordedURL == nil || studio.isRecording || studio.isRenderingTake)
                    }
                    .padding()
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    HStack(spacing: 10) {
                        Button("Play Original") {
                            studio.playAudio(url: studio.recordedURL)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(studio.recordedURL == nil || studio.isRecording || studio.isRenderingTake)

                        Button("Play Processed") {
                            studio.playAudio(url: studio.processedURL)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                        .disabled(studio.processedURL == nil)

                        if let url = studio.processedURL {
                            ShareLink(item: url) {
                                Image(systemName: "square.and.arrow.up")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Share processed voice clip")
                        }
                    }

                    if studio.isRenderingTake { ProgressView("Processing take…") }
                    Text(studio.changerStatus)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Status: \(studio.changerStatus)")
                }
                .padding()
            }
            .frame(maxWidth: 780)
            .navigationTitle("Voice Changer")
        }
    }
}
