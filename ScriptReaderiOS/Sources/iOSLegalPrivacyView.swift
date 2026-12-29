import SwiftUI

struct iOSLegalPrivacyView: View {
    @ObservedObject var studio: iOSStudioController
    @State private var showDeleteConfirm = false
    @State private var exportURL: URL?
    @State private var feedbackMessage = ""

    private let policyVersion = "1.0.1"
    private let effectiveDate = "2026-12-28"

    var body: some View {
        NavigationStack {
            List {
                Section("Architecture & Safety") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("100% On-Device · Zero Internet")
                            .font(.headline)
                        Text("Script Reader Studio for iOS synthesizes Kokoro v1.0 Neural audio and processes microphone recordings entirely on your device. Free permanently — zero analytics, zero cookies, zero accounts, and zero cloud uploads.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Training & Non-PHI Notice")
                            .font(.subheadline.weight(.semibold))
                        Text("Intended for general narration and non-PHI clinical training scripts. Do not enter Protected Health Information (PHI) or real patient identifiers unless your organization has formally authorized device controls.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Your Local Data Controls") {
                    Button {
                        if let url = studio.exportLocalDataJSON() {
                            exportURL = url
                            feedbackMessage = "Prepared local data export (JSON)."
                        } else {
                            feedbackMessage = "Could not create export file."
                        }
                    } label: {
                        Label("Prepare Local Data Export (JSON)", systemImage: "doc.text")
                    }
                    .accessibilityHint("Generates a JSON summary of your local app settings and temporary audio files")

                    if let url = exportURL {
                        ShareLink(item: url) {
                            Label("Share Exported JSON", systemImage: "square.and.arrow.up")
                        }
                    }

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete All Local Audio & Temp Files", systemImage: "trash")
                    }
                    .accessibilityHint("Permanently removes recorded takes, processed clips, and neural audio caches from this device")

                    if !feedbackMessage.isEmpty {
                        Text(feedbackMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Policies (v\(policyVersion) · Effective \(effectiveDate))") {
                    DisclosureGroup("Privacy Policy Summary") {
                        Text("We collect no personal data, crash logs, or telemetry. Microphone access is used solely when you tap Record Voice, and temporary audio files are stored with iOS CompleteUnlessOpen file protection inside the app sandbox.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    DisclosureGroup("Terms of Service Summary [Legal Review Required]") {
                        Text("Provided free permanently via Apple App Store and direct download. You retain ownership of scripts you author and audio you record. Do not use voice processing for impersonation, fraud, or unauthorized handling of regulated personal data. Provided \"as is\" under Texas law to the maximum extent permitted by law.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    DisclosureGroup("Refund, Cookie, Email & Children's Disclosures") {
                        Text("Not applicable: this app is free permanently with zero purchases or subscriptions, zero cookies or web trackers, zero email collection or marketing lists, zero embedded reviews, and zero online personal data collection.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    DisclosureGroup("Accessibility Statement (WCAG 2.2 AA Target)") {
                        Text("Supports VoiceOver labels and hints, Dynamic Type, high-contrast system settings, and minimum 44pt touch targets. Contact: alexsmarthelp@gmail.com.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Developer & Third-Party Licenses") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Developer: Alejandro Lopez (Individual Developer)")
                        Text("Location: Austin, Texas, USA")
                        Text("Support & Privacy: alexsmarthelp@gmail.com")
                        Text("Pricing: Free Permanently (Zero IAPs / Ads)")
                        Text("Governing Law: State of Texas, USA [Legal Review Required]")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    DisclosureGroup("Open-Source Licenses & Attributions") {
                        Text("""
                        • sherpa-onnx v2.0.4 (Apache-2.0; GPL-free, espeak-ng removed).
                        • ONNX Runtime v1.28.2 (MIT License).
                        • Kokoro-82M v1.0 (Apache-2.0 weights; CC BY 3.0 / 4.0 attribution for Koniwa tnc and ff_siwis voice embeddings).
                        • Apple Frameworks & SF Symbols (Apple SDKs Agreement).
                        """)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Legal & Privacy")
            .alert("Delete All Local Audio?", isPresented: $showDeleteConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Delete All", role: .destructive) {
                    let count = studio.deleteAllLocalAudio()
                    feedbackMessage = "Permanently deleted \(count) local audio file(s)."
                }
            } message: {
                Text("This permanently deletes your recorded voice take, processed DSP clips, and synthesized neural audio files from this device.")
            }
        }
    }
}
