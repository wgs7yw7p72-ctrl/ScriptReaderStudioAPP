import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreModels
import Services

public struct LegalPrivacyCenterView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Legal & Privacy Center")
                        .font(.title3.weight(.semibold))
                    Text("\(ComplianceInfo.appName) · Policy v\(ComplianceInfo.policyVersion) · Effective \(ComplianceInfo.effectiveDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close Legal and Privacy Center")
            }

            Picker("Legal Section", selection: $appState.legalCenterTab) {
                ForEach(LegalCenterTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Legal and Privacy Center sections")

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch appState.legalCenterTab {
                    case .privacy:
                        privacyTabContent
                    case .terms:
                        termsTabContent
                    case .accessibility:
                        accessibilityTabContent
                    case .licenses:
                        licensesTabContent
                    }
                }
                .padding(.vertical, 4)
            }

            if !appState.legalStatusMessage.isEmpty {
                Text(appState.legalStatusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Status: \(appState.legalStatusMessage)")
            }
        }
        .padding(20)
        .frame(width: 640, height: 540)
        .alert("Permanently Delete All Local Data?", isPresented: $appState.showDeleteAllDataConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Everything", role: .destructive) {
                performPermanentDeletion()
            }
        } message: {
            Text("This permanently deletes your conversion history, custom pronunciation rules, custom voice presets, saved audio takes, temporary previews, favorites and recovery drafts from this Mac. Files you saved separately and open scripts remain. This action cannot be undone.")
        }
    }

    private var privacyTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoBox(title: "Zero-Cloud Architecture", text: ComplianceInfo.architectureSummary)
            infoBox(title: "Non-PHI / Clinical Training Notice", text: ComplianceInfo.nonPHINotice)
            infoBox(title: "Privacy Policy Summary", text: ComplianceInfo.privacySummary)

            GroupBox("Your Local Data Controls") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Storage Directory: \(appState.historyStore.baseDirectory.path)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)

                    HStack(spacing: 10) {
                        Button {
                            exportLocalData()
                        } label: {
                            Label("Export Local Data (JSON)", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityHint("Saves your local history, pronunciation rules, and presets as a JSON file")

                        Button {
                            do {
                                let reader = appState.scriptReaderVM
                                reader.stopPlayback()
                                reader.invalidateAudio()
                                reader.previewCache = nil
                                reader.rawCache = nil
                                try appState.historyStore.clearPreviews()
                            } catch { appState.legalStatusMessage = error.localizedDescription; return }
                            let removed = appState.historyStore.cleanupTemporaryFiles(olderThanSeconds: nil)
                            appState.legalStatusMessage = "Cleared previews and \(removed) other temporary audio file(s)."
                        } label: {
                            Label("Clean Temp Files", systemImage: "sparkles")
                        }
                        .accessibilityHint("Deletes temporary audio buffers created by Script Reader Studio")

                        Spacer()

                        Button(role: .destructive) {
                            appState.showDeleteAllDataConfirmation = true
                        } label: {
                            Label("Delete All Local Data…", systemImage: "trash")
                        }
                        .accessibilityHint("Opens confirmation to permanently delete all local app data")
                    }
                }
                .padding(8)
            }
        }
    }

    private var termsTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoBox(title: "Terms of Service Summary", text: ComplianceInfo.termsSummary)
            infoBox(title: "Refund, Cookie, Email & Review Disclosures", text: ComplianceInfo.nonApplicableDisclosures)
        }
    }

    private var accessibilityTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoBox(title: "Accessibility Statement (WCAG 2.2 AA Target)", text: ComplianceInfo.accessibilityStatement)
        }
    }

    private var licensesTabContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("Business & Contact Information") {
                VStack(alignment: .leading, spacing: 6) {
                    labeledRow("Legal Entity", ComplianceInfo.legalEntityName)
                    labeledRow("Trading Name", ComplianceInfo.tradingName)
                    labeledRow("Address", ComplianceInfo.businessAddress)
                    labeledRow("Support Email", ComplianceInfo.supportEmail)
                    labeledRow("Privacy / Accessibility", ComplianceInfo.privacyContact)
                    labeledRow("Distribution & Pricing", ComplianceInfo.distributionModel)
                    labeledRow("Governing Law", ComplianceInfo.governingLaw)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            infoBox(title: "Third-Party Open-Source Licenses & Attributions", text: ComplianceInfo.thirdPartyNotices)
        }
    }

    private func infoBox(title: String, text: String) -> some View {
        GroupBox(title) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .textSelection(.enabled)
        }
    }

    private func labeledRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label + ":")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 140, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
    }

    private func exportLocalData() {
        let panel = NSSavePanel()
        panel.title = "Export Script Reader Studio Local Data"
        panel.nameFieldStringValue = "ScriptReaderStudio_DataExport_\(ComplianceInfo.effectiveDate).json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try appState.historyStore.exportAllUserDataJSON(to: url)
                appState.legalStatusMessage = "Exported local data to \(url.lastPathComponent)."
            } catch {
                appState.legalStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func performPermanentDeletion() {
        do {
            let summary = try appState.deleteAllLocalData()
            appState.legalStatusMessage = "Deleted local data (takes: \(summary.removedTakeFilesCount), temp files: \(summary.removedTempFilesCount))."
        } catch {
            appState.legalStatusMessage = "Deletion failed: \(error.localizedDescription)"
        }
    }
}
