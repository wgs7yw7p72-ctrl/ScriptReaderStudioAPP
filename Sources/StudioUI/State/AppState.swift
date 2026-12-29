import Foundation
import SwiftUI
import CoreModels
import AudioEngine
import Services

public enum StudioTab: String, CaseIterable, Identifiable, Sendable {
    case scriptReader = "Script Reader"
    case voiceChanger = "Voice Changer"

    public var id: String { rawValue }
}

public enum StudioTheme: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public enum LegalCenterTab: String, CaseIterable, Identifiable, Sendable {
    case privacy = "Privacy & Data"
    case terms = "Terms & Disclosures"
    case accessibility = "Accessibility"
    case licenses = "Licenses & Business"

    public var id: String { rawValue }
}

@MainActor
public final class AppState: ObservableObject {
    @Published public var selectedTab = StudioTab(rawValue: UserDefaults.standard.string(forKey: "startupTab") ?? "") ?? .scriptReader
    @Published public var theme = StudioTheme(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "appearance") }
    }
    @Published public var isInspectorVisible = !UserDefaults.standard.bool(forKey: "hideInspector") {
        didSet { UserDefaults.standard.set(!isInspectorVisible, forKey: "hideInspector") }
    }
    @Published public var isSettingsPresented: Bool = false
    @Published public var isShortcutsPresented: Bool = false
    @Published public var isLegalCenterPresented: Bool = false
    @Published public var legalCenterTab: LegalCenterTab = .privacy
    @Published public var legalStatusMessage: String = ""
    @Published public var showDeleteAllDataConfirmation: Bool = false
    @Published public var studioBadgeText: String = "100% Local · Zero Internet · On-Device DSP"

    public let historyStore: HistoryStore

    public var scriptReaderVM: ScriptReaderViewModel
    public var voiceChangerVM: VoiceChangerViewModel

    public init(historyStore: HistoryStore = HistoryStore()) {
        self.historyStore = historyStore
        try? historyStore.clearPreviews(olderThan: Date().addingTimeInterval(-86400))
        _ = historyStore.cleanupTemporaryFiles(olderThanSeconds: 86_400)
        let srVM = ScriptReaderViewModel(historyStore: historyStore)
        let vcVM = VoiceChangerViewModel(historyStore: historyStore)
        self.scriptReaderVM = srVM
        self.voiceChangerVM = vcVM

        srVM.onSendToVoiceChanger = { [weak self] audioURL, displayName in
            guard let self else { return }
            self.selectedTab = .voiceChanger
            Task {
                await self.voiceChangerVM.loadSourceAudio(
                    url: audioURL,
                    displayName: displayName,
                    clearTrimBackup: true
                )
            }
        }
    }

    @discardableResult
    public func deleteAllLocalData() throws -> DataDeletionSummary {
        guard !voiceChangerVM.saving, !voiceChangerVM.isProcessing, !voiceChangerVM.isRecording, !scriptReaderVM.batchRunning,
              !scriptReaderVM.isExporting else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSLocalizedDescriptionKey:"Stop recording and finish or cancel active jobs before deleting data."]) }
        scriptReaderVM.stopPlayback()
        scriptReaderVM.draftTask?.cancel()
        UserDefaults.standard.set(false, forKey: "recoverDrafts")
        scriptReaderVM.favorites = []
        NSDocumentController.shared.clearRecentDocuments(nil)
        for key in ["lastOutput","defaultVoice","micUID"] { UserDefaults.standard.removeObject(forKey: key) }
        let summary = try historyStore.deleteAllLocalData()
        scriptReaderVM.previewCache = nil
        scriptReaderVM.rawCache = nil
        scriptReaderVM.lastExport = nil
        voiceChangerVM.lastExport = nil
        scriptReaderVM.invalidateAudio()
        scriptReaderVM.pronunciationRules = historyStore.loadPronunciationRules()
        scriptReaderVM.recomputeStats()
        scriptReaderVM.recentVoices = []
        scriptReaderVM.batchFiles = []
        scriptReaderVM.batchResults = []
        scriptReaderVM.batchFolder = nil
        scriptReaderVM.batchSettings = nil
        voiceChangerVM.stopLiveMonitor()
        voiceChangerVM.countdown = 0
        voiceChangerVM.playbackEngine.stop()
        try voiceChangerVM.playbackEngine.load(originalURL: nil, transformedURL: nil)
        voiceChangerVM.sourceURL = nil
        voiceChangerVM.transformedURL = nil
        voiceChangerVM.untrimmedSourceURL = nil
        voiceChangerVM.sourceDisplayName = "No audio loaded"
        voiceChangerVM.originalPeaks = []
        voiceChangerVM.transformedPeaks = []
        voiceChangerVM.originalLoudness = nil
        voiceChangerVM.transformedLoudness = nil
        voiceChangerVM.history = (try? historyStore.loadRecords()) ?? []
        voiceChangerVM.customPresets = historyStore.loadCustomPresets()
        return summary
    }
}
