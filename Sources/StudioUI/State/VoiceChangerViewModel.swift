import Foundation
import SwiftUI
import Combine
import AppKit
import UniformTypeIdentifiers
import CoreModels
import AudioEngine
import Services

@MainActor
public final class VoiceChangerViewModel: ObservableObject {
    @Published public var builtInVoices: [VoiceProfile] = VoiceProfile.localDSPVoices
    @Published public var customPresets: [CustomVoicePreset] = []
    @Published public var voiceSearchText: String = ""
    @Published public var selectedCategory: VoiceCategory = .all
    @Published var clipped = false
    @Published var countdown = 0
    @Published var pending = false
    @Published var showExport = false
    @Published var lastExport: URL?
    @Published var saving = false
    var saveTask: Task<Void, Never>?
    @Published var comparing = false
    @Published var comparisonNames = ["Original", "Processed"]
    var inputUID: String { UserDefaults.standard.string(forKey: "micUID") ?? "" }
    @Published public var selectedVoiceID: String = VoiceProfile.localDSPVoices.first?.id ?? "" {
        didSet { if transformedURL != nil && oldValue != selectedVoiceID { pending = true } }
    }
    @Published public var params: VoiceChangerParameters = VoiceChangerParameters() {
        didSet { if transformedURL != nil && params != oldValue { pending = true } }
    }
    @Published public var newPresetNameDraft: String = ""
    @Published public var isSavePresetSheetPresented: Bool = false
    @Published public var waveformZoom: Double = 1.0

    // WP-3C: Audio Trim & Fade Editor
    @Published public var trimFadeInMs: Double = 40
    @Published public var trimFadeOutMs: Double = 60
    @Published public var untrimmedSourceURL: URL?
    @Published public var untrimmedDisplayName: String?

    // WP-2C: Custom 6-Band Visual EQ Drawer
    @Published public var isEQDrawerExpanded: Bool = false

    // WP-2D: Live Headphone Monitor
    @Published public var isLiveMonitoring: Bool = false
    @Published public var liveMonitorLevel: Float = 0

    // WP-4C: Export Loudness Normalization
    @Published public var loudnessTarget: LoudnessTarget = .off

    @Published public var sourceURL: URL?
    @Published public var sourceDisplayName: String = "No audio loaded"
    @Published public var sourceDuration: Double = 0
    @Published public var transformedURL: URL?
    @Published public var originalPeaks: [Float] = []
    @Published public var transformedPeaks: [Float] = []
    @Published public var liveMicPeaks: [Float] = []
    @Published public var originalLoudness: LoudnessMetrics?
    @Published public var transformedLoudness: LoudnessMetrics?

    @Published public var isRecording: Bool = false
    @Published public var isDropTargeted: Bool = false
    @Published public var recordingLevel: Float = 0
    @Published public var recordingElapsed: Double = 0
    @Published public var isProcessing: Bool = false
    @Published public var processingProgress: Double = 0
    @Published public var statusMessage: String = "Record from mic or drop an audio/video file — 100% local processing"

    @Published public var history: [ConversionRecord] = []

    public let playbackEngine = ABPlaybackEngine()

    private let recorder = AudioRecorder()
    private let importer = AudioImporter()
    private let trimmer = AudioTrimmer()
    private let liveMonitor = LiveMonitorEngine()
    private let waveform = WaveformAnalyzer()
    private let dspChain = StudioDSPChain()
    private let exporter = AudioExporter()
    private let historyStore: HistoryStore

    private var recordTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    public init(historyStore: HistoryStore) {
        self.historyStore = historyStore
        self.history = (try? historyStore.loadRecords()) ?? []
        self.customPresets = historyStore.loadCustomPresets()

        // Keep Live Headphone Monitor parameters synced in real time when sliders or voices change
        $params
            .dropFirst()
            .sink { [weak self] newParams in
                guard let self, self.isLiveMonitoring, let voice = self.selectedVoice else { return }
                self.liveMonitor.update(voice: voice, params: newParams)
            }
            .store(in: &cancellables)

        $selectedVoiceID
            .dropFirst()
            .sink { [weak self] _ in
                guard let self, self.isLiveMonitoring, let voice = self.selectedVoice else { return }
                self.liveMonitor.update(voice: voice, params: self.params)
            }
            .store(in: &cancellables)
    }

    public var canUndoTrim: Bool {
        untrimmedSourceURL != nil
    }

    public var allVoices: [VoiceProfile] {
        builtInVoices + customPresets.map(\.asVoiceProfile)
    }

    public var filteredVoices: [VoiceProfile] {
        let q = voiceSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return allVoices.filter { voice in
            let matchesCategory = (selectedCategory == .all) || (voice.voiceCategory == selectedCategory)
            let matchesSearch = q.isEmpty
                || voice.name.localizedCaseInsensitiveContains(q)
                || (voice.category?.localizedCaseInsensitiveContains(q) ?? false)
            return matchesCategory && matchesSearch
        }
    }

    public var selectedVoice: VoiceProfile? {
        allVoices.first { $0.id == selectedVoiceID }
    }

    public func selectVoice(_ voice: VoiceProfile) {
        selectedVoiceID = voice.id
        if let customParams = voice.customParameters {
            params = customParams
        }
    }

    public func saveCurrentAsCustomPreset() {
        let name = newPresetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let base = selectedVoice?.localPreset ?? .studioNarrator
        let preset = CustomVoicePreset(name: name, basePreset: base, parameters: params)
        do { try historyStore.saveCustomPresets([preset] + customPresets) }
        catch { statusMessage = "Preset not saved. \(error.localizedDescription)"; return }
        customPresets.insert(preset, at: 0)
        selectedVoiceID = preset.asVoiceProfile.id
        newPresetNameDraft = ""
        isSavePresetSheetPresented = false
        statusMessage = "Saved custom voice preset '\(name)' (including 6-band EQ)"
    }

    public func deleteCustomPreset(_ preset: CustomVoicePreset) {
        let remaining = customPresets.filter { $0.id != preset.id }
        do { try historyStore.saveCustomPresets(remaining) }
        catch { statusMessage = error.localizedDescription; return }
        customPresets = remaining
        if selectedVoiceID == preset.asVoiceProfile.id {
            selectedVoiceID = builtInVoices.first?.id ?? ""
        }
    }

    public func resetSliders() {
        params = VoiceChangerParameters()
        statusMessage = "Reset voice sliders and 6-band EQ to neutral studio defaults"
    }

    public func resetCustomEQ() {
        let wasEnabled = params.customEQ.isEnabled
        params.customEQ = CustomEQBands(isEnabled: wasEnabled)
        statusMessage = "Flattened 6-band visual EQ to 0 dB"
    }

    // MARK: - Live Headphone Monitor (WP-2D)

    public func toggleLiveMonitor() {
        if isLiveMonitoring {
            stopLiveMonitor()
        } else {
            Task { await startLiveMonitor() }
        }
    }

    private func startLiveMonitor() async {
        guard let voice = selectedVoice else { return }
        if isRecording {
            stopRecording()
        }
        playbackEngine.stop()

        let granted = await AudioRecorder.requestMicrophonePermission()
        guard granted else {
            statusMessage = AudioRecorderError.permissionDenied.localizedDescription
            return
        }

        do {
            try liveMonitor.start(inputUID: inputUID,
                voice: voice,
                params: params,
                onLevelUpdate: { [weak self] level in
                    Task { @MainActor [weak self] in
                        self?.liveMonitorLevel = level
                    }
                },
                onRouteInterrupted: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.isLiveMonitoring else { return }
                        self.isLiveMonitoring = false
                        self.liveMonitorLevel = 0
                        self.statusMessage = "Audio device changed — Live Monitor paused to prevent speaker feedback"
                    }
                }
            )
            isLiveMonitoring = true
            statusMessage = "Live Headphone Monitor active — wear headphones to avoid speaker feedback"
        } catch {
            isLiveMonitoring = false
            statusMessage = error.localizedDescription
        }
    }

    public func stopLiveMonitor() {
        guard isLiveMonitoring else { return }
        liveMonitor.stop()
        isLiveMonitoring = false
        liveMonitorLevel = 0
        statusMessage = "Live Headphone Monitor stopped"
    }

    // MARK: - Recording & Import

    public func toggleRecording() {
        if countdown > 0 { countdown = 0; return }
        if isRecording {
            stopRecording()
        } else {
            Task { await startRecording() }
        }
    }

    private func startRecording() async {
        stopLiveMonitor()
        let granted = await AudioRecorder.requestMicrophonePermission()
        guard granted else {
            statusMessage = AudioRecorderError.permissionDenied.localizedDescription
            return
        }

        playbackEngine.stop()
        if UserDefaults.standard.bool(forKey: "countIn") {
            for count in (1...3).reversed() {
                countdown = count
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard countdown != 0 else { return }
            }
            countdown = 0
        }
        clipped = false
        liveMicPeaks = []
        let filename = "MicTake_\(UUID().uuidString).wav"
        let dest = historyStore.audioCacheDirectory.appendingPathComponent(filename)

        do {
            try recorder.startRecording(inputUID: inputUID, clipped: { [weak self] in Task { @MainActor in self?.clipped = true } }, to: dest) { [weak self] level in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.recordingLevel = level
                    self.liveMicPeaks.append(level)
                    if self.liveMicPeaks.count > 160 {
                        self.liveMicPeaks.removeFirst(self.liveMicPeaks.count - 160)
                    }
                }
            }
            isRecording = true
            recordingElapsed = 0
            statusMessage = "Recording from microphone..."
            recordTimer?.invalidate()
            recordTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.recordingElapsed += 0.1
                }
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func stopRecording() {
        recordTimer?.invalidate()
        recordTimer = nil
        isRecording = false
        recordingLevel = 0

        do {
            let recordedURL = try recorder.stopRecording()
            Task { await loadSourceAudio(url: recordedURL, displayName: recordedURL.lastPathComponent, clearTrimBackup: true) }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    public func openImportPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Movie, .quickTimeMovie, .wav, .mp3]
        if panel.runModal() == .OK, let url = panel.url {
            importMediaFile(url)
        }
    }

    public func importMediaFile(_ url: URL) {
        statusMessage = "Importing \(url.lastPathComponent)..."
        Task {
            do {
                let prepared = try await importer.prepareAudio(from: url, workingDirectory: historyStore.audioCacheDirectory)
                await loadSourceAudio(url: prepared, displayName: url.lastPathComponent, clearTrimBackup: true)
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    public func loadSourceAudio(url: URL, displayName: String, clearTrimBackup: Bool = true) async {
        do {
            let dur = try await waveform.durationSeconds(of: url)
            let peaks = try await waveform.peaks(from: url, targetSampleCount: 220)
            let loudness = try await waveform.loudnessMetrics(of: url)
            if clearTrimBackup {
                untrimmedSourceURL = nil
                untrimmedDisplayName = nil
            }
            comparing = false
            pending = false
            sourceURL = url
            sourceDisplayName = displayName
            sourceDuration = dur
            originalPeaks = peaks
            originalLoudness = loudness
            transformedURL = nil
            transformedPeaks = []
            transformedLoudness = nil
            playbackEngine.loopStartFraction = 0.0
            playbackEngine.loopEndFraction = 1.0
            try playbackEngine.load(originalURL: url, transformedURL: nil)
            statusMessage = String(format: "Loaded %@ (%.1fs)", displayName, dur)
        } catch {
            statusMessage = "Could not load audio: \(error.localizedDescription)"
        }
    }

    // MARK: - Trim & Fade Editor (WP-3C)

    public func trimToLoopRegion() {
        guard let inputURL = sourceURL else {
            statusMessage = "Load or record audio before trimming."
            return
        }
        let startFrac = playbackEngine.loopStartFraction
        let endFrac = playbackEngine.loopEndFraction
        guard endFrac > startFrac else {
            statusMessage = "Selected A–B region is too short to trim."
            return
        }

        playbackEngine.stop()
        if untrimmedSourceURL == nil {
            untrimmedSourceURL = inputURL
            untrimmedDisplayName = sourceDisplayName
        }

        let fadeIn = trimFadeInMs
        let fadeOut = trimFadeOutMs
        let currentName = untrimmedDisplayName ?? sourceDisplayName
        isProcessing = true
        statusMessage = "Trimming clip with \(Int(fadeIn)) ms fade-in / \(Int(fadeOut)) ms fade-out..."

        Task {
            do {
                let dest = historyStore.audioCacheDirectory
                    .appendingPathComponent("Trimmed_\(UUID().uuidString).wav")
                let trimmed = try await trimmer.trim(
                    sourceURL: inputURL,
                    startFraction: startFrac,
                    endFraction: endFrac,
                    fadeInMs: fadeIn,
                    fadeOutMs: fadeOut,
                    outputURL: dest
                )
                await loadSourceAudio(url: trimmed, displayName: "\(currentName) (Trimmed)", clearTrimBackup: false)
                playbackEngine.isRegionLoopEnabled = false
                isProcessing = false
                statusMessage = String(format: "Trimmed to %.1fs (fade in %dms / out %dms)", sourceDuration, Int(fadeIn), Int(fadeOut))
            } catch {
                isProcessing = false
                statusMessage = error.localizedDescription
            }
        }
    }

    public func undoTrim() {
        guard let original = untrimmedSourceURL else { return }
        let name = untrimmedDisplayName ?? original.lastPathComponent
        Task {
            await loadSourceAudio(url: original, displayName: name, clearTrimBackup: true)
            statusMessage = "Restored untrimmed clip: \(name)"
        }
    }

    // MARK: - Voice Transform & Isolator

    public func runVoiceTransform() {
        if comparing { comparing = false; sourceDisplayName = comparisonNames[0] }
        guard let inputURL = sourceURL, let voice = selectedVoice else {
            statusMessage = "Record or import an audio clip first."
            return
        }

        stopLiveMonitor()
        playbackEngine.stop()
        isProcessing = true
        processingProgress = 0.05
        statusMessage = "Rendering '\(voice.name)' locally..."

        let currentParams = params
        let currentSourceName = sourceDisplayName

        Task {
            do {
                let dest = historyStore.audioCacheDirectory
                    .appendingPathComponent("Transformed_\(UUID().uuidString).wav")

                let resultURL = try await dspChain.transform(
                    inputURL: inputURL,
                    voice: voice,
                    params: currentParams,
                    outputURL: dest
                ) { p in
                    Task { @MainActor in self.processingProgress = p }
                }

                let newPeaks = try await waveform.peaks(from: resultURL, targetSampleCount: 220)
                let newDuration = try await waveform.durationSeconds(of: resultURL)
                let newLoudness = try await waveform.loudnessMetrics(of: resultURL)

                transformedURL = resultURL
                pending = params != currentParams || selectedVoiceID != voice.id
                transformedPeaks = newPeaks
                transformedLoudness = newLoudness
                try playbackEngine.load(originalURL: inputURL, transformedURL: resultURL)

                let record = ConversionRecord(
                    sourceName: currentSourceName,
                    voiceName: voice.name,
                    engine: voice.engine,
                    durationSeconds: newDuration,
                    originalFilePath: inputURL.path,
                    transformedFilePath: resultURL.path
                )
                try historyStore.append(record)
                history = (try? historyStore.loadRecords()) ?? history

                isProcessing = false
                statusMessage = "Ready — toggle Original / Processed to A/B compare"
            } catch {
                isProcessing = false
                statusMessage = error.localizedDescription
            }
        }
    }

    public func runLocalVoiceIsolator() {
        if comparing { comparing = false; sourceDisplayName = comparisonNames[0] }
        guard let inputURL = sourceURL else {
            statusMessage = "Record or import an audio clip first."
            return
        }

        stopLiveMonitor()
        playbackEngine.stop()
        isProcessing = true
        processingProgress = 0.05
        statusMessage = "Isolating vocals locally (noise gate + speech band focus)..."

        let currentSourceName = sourceDisplayName

        Task {
            do {
                let dest = historyStore.audioCacheDirectory
                    .appendingPathComponent("Isolated_\(UUID().uuidString).wav")
                let resultURL = try await dspChain.isolateVoice(inputURL: inputURL, outputURL: dest) { p in
                    Task { @MainActor in self.processingProgress = p }
                }

                let peaks = try await waveform.peaks(from: resultURL, targetSampleCount: 220)
                let dur = try await waveform.durationSeconds(of: resultURL)
                let loudness = try await waveform.loudnessMetrics(of: resultURL)

                transformedURL = resultURL
                pending = false
                transformedPeaks = peaks
                transformedLoudness = loudness
                try playbackEngine.load(originalURL: inputURL, transformedURL: resultURL)

                let record = ConversionRecord(
                    sourceName: currentSourceName,
                    voiceName: "Local Voice Isolator",
                    engine: .localDSP,
                    durationSeconds: dur,
                    originalFilePath: inputURL.path,
                    transformedFilePath: resultURL.path
                )
                try historyStore.append(record)
                history = (try? historyStore.loadRecords()) ?? history

                isProcessing = false
                statusMessage = "Local voice isolation complete — compare Original vs. Transformed"
            } catch {
                isProcessing = false
                statusMessage = error.localizedDescription
            }
        }
    }

    public func loadHistoryRecord(_ record: ConversionRecord) {
        Task {
            let origExists = FileManager.default.fileExists(atPath: record.originalURL.path)
            let transExists = FileManager.default.fileExists(atPath: record.transformedURL.path)
            guard transExists else {
                statusMessage = "Audio file for this take is no longer on disk."
                return
            }

            untrimmedSourceURL = nil
            untrimmedDisplayName = nil
            comparing = false
            pending = false
            sourceDuration = record.durationSeconds
            sourceURL = origExists ? record.originalURL : record.transformedURL
            sourceDisplayName = record.sourceName
            transformedURL = record.transformedURL
            originalPeaks = origExists ? ((try? await waveform.peaks(from: record.originalURL, targetSampleCount: 220)) ?? []) : []
            transformedPeaks = (try? await waveform.peaks(from: record.transformedURL, targetSampleCount: 220)) ?? []
            originalLoudness = origExists ? (try? await waveform.loudnessMetrics(of: record.originalURL)) : nil
            transformedLoudness = try? await waveform.loudnessMetrics(of: record.transformedURL)
            try? playbackEngine.load(originalURL: origExists ? record.originalURL : nil, transformedURL: record.transformedURL)
            statusMessage = "Loaded take: \(record.voiceName)"
        }
    }

    public func revealHistoryRecordInFinder(_ record: ConversionRecord) {
        if FileManager.default.fileExists(atPath: record.transformedURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([record.transformedURL])
        }
    }

    public func deleteHistoryRecord(_ record: ConversionRecord) {
        do { try historyStore.delete(id: record.id) } catch { statusMessage = error.localizedDescription; return }
        history = (try? historyStore.loadRecords()) ?? []
    }

    func rename(_ record: ConversionRecord, to name: String) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try historyStore.rename(record.id, to: name)
            history = try historyStore.loadRecords()
        } catch { statusMessage = error.localizedDescription }
    }

    func compare(_ a: ConversionRecord, _ b: ConversionRecord) {
        Task {
            do {
                let first = a.transformedURL, second = b.transformedURL
                let left = try await waveform.peaks(from: first, targetSampleCount: 220)
                let right = try await waveform.peaks(from: second, targetSampleCount: 220)
                let metricsA = try await waveform.loudnessMetrics(of: first)
                let metricsB = try await waveform.loudnessMetrics(of: second)
                try playbackEngine.load(originalURL: first, transformedURL: second)
                sourceURL = first
                transformedURL = second
                originalPeaks = left
                transformedPeaks = right
                originalLoudness = metricsA
                transformedLoudness = metricsB
                sourceDuration = playbackEngine.duration
                comparisonNames = ["A · " + a.sourceName, "B · " + b.sourceName]
                sourceDisplayName = comparisonNames.joined(separator: " / ")
                untrimmedSourceURL = nil
                pending = false
                comparing = true
                statusMessage = "Compare takes A and B with the channel switch."
            } catch { statusMessage = error.localizedDescription }
        }
    }

    public func exportTransformed(format: ExportFormat, original: Bool = false) {
        guard let target = original ? sourceURL : transformedURL else {
            statusMessage = "Choose a rendered take or export the original."
            return
        }
        let title = comparing ? comparisonNames[original ? 0 : 1] : sourceDisplayName
        guard let dest = exportDestination((title as NSString).deletingPathExtension + (original ? " Original" : " Processed"), format) else { return }

        let targetLoudness = loudnessTarget
        saving = true
        statusMessage = "Saving \(dest.lastPathComponent)…"
        saveTask = Task {
            defer { saving = false }
            do {
                _ = try await exporter.export(sourceURL: target, to: dest, format: format, loudnessTarget: targetLoudness)
                lastExport = dest
                statusMessage = targetLoudness == .off
                    ? "Exported \(dest.lastPathComponent)"
                    : "Exported \(dest.lastPathComponent) (\(targetLoudness.rawValue))"
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }
}
