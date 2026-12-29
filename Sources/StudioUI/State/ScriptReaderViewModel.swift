import Foundation
import SwiftUI
@preconcurrency import AVFoundation
import CoreBluetooth
import AppKit
import UniformTypeIdentifiers
import CoreModels
import AudioEngine
import Services

@MainActor
public final class ScriptReaderViewModel: NSObject, ObservableObject {
    @Published public var scriptText: String = SampleScripts.ashTraining {
        didSet {
            recomputeStats()
            invalidateAudio()
            if !scriptText.isEmpty && statusText == "Script cleared" { statusText = "Ready" }
        }
    }
    @Published public var systemVoices: [VoiceProfile] = []
    @Published public var selectedVoiceID: String = "" {
        didSet { if oldValue != selectedVoiceID { invalidateAudio() } }
    }
    @Published public var selectedPreset: ScriptPreset = .presentationMatch
    @Published public var params: SpeechParameters = ScriptPreset.presentationMatch.parameters {
        didSet { recomputeStats(); invalidateAudio() }
    }
    @Published public var exportFormat: ExportFormat = .m4a { didSet { scheduleRecovery() } }
    @Published public var loudnessTarget: LoudnessTarget = .off { didSet { scheduleRecovery() } }
    @Published public var pronunciationRules: [PronunciationRule] = []
    @Published public var isRulesSheetPresented: Bool = false
    @Published public var showCuePreview: Bool = false

    @Published public var parsedSegments: [ScriptSegment] = []
    @Published public var activeSegmentIndex: Int? = nil
    @Published public var stats: ScriptStats = ScriptStats(wordCount: 0, lineCount: 0, estimatedSeconds: 0)
    @Published public var isPlaying: Bool = false
    @Published public var isPaused: Bool = false
    @Published public var isMasteredPreviewPlaying: Bool = false
    @Published public var isExporting: Bool = false
    @Published public var progress: Double = 0.0 {
        didSet {
            guard isExporting, progress >= oldValue, progress <= 1 else { return }
            if Int(oldValue * 4) != Int(progress * 4), NSWorkspace.shared.isVoiceOverEnabled {
                NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                    userInfo: [.announcement: "\(operation) · \(Int(progress * 100)) percent", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
            }
        }
    }
    @Published public var statusText: String = "100% Local · Zero Internet · Ready"
    @Published public var personalVoiceCount: Int = 0
    @Published public var personalVoiceStatusLabel: String = "Enable My Voice"
    @Published public var bluetoothStatusLabel: String = "Allow Bluetooth"

    public var onSendToVoiceChanger: ((URL, String) -> Void)?

    private let parser = ScriptParser()
    private let tts = SystemTTSSynthesizer()
    private let exporter = AudioExporter()
    private let batchQueue = BatchExportQueue()
    @Published var panel: ReaderPanel?
    @Published var documentURL: URL?
    @Published var versions: [Revision] = []
    @Published var otherDocuments: [OpenScript] = []
    @Published var operation = ""
    @Published var captions: [Caption] = []
    @Published var sectionAudio: URL?
    @Published var lastExport: URL?
    @Published var batchFiles: [URL] = []
    @Published var batchResults: [BatchExportItemResult] = []
    @Published var batchIndex = 0
    @Published var fileProgress = 0.0
    @Published var batchRunning = false
    @Published var batchFolder: URL?
    @Published var reference: String?
    @Published var recentVoices: [String] = []
    @Published var favorites = UserDefaults.standard.stringArray(forKey: "favoriteVoices") ?? [] {
        didSet { UserDefaults.standard.set(favorites, forKey: "favoriteVoices") }
    }
    weak var editor: NSTextView?
    var draftTask: Task<Void, Never>?
    var batchTask: Task<Void, Never>?
    var batchSettings: StudioProject?
    var rawCache: (StudioProject, URL)?
    var previewCache: (StudioProject, URL)?
    lazy var renderer = SectionRenderer(folder: historyStore.previewDirectory)
    let historyStore: HistoryStore

    private let liveSynthesizer = AVSpeechSynthesizer()
    private let kokoro = KokoroNeuralTTS()
    var masteredPlayer: AVAudioPlayer?
    private var activeSegments: [ScriptSegment] = []
    private var currentSegmentIndex: Int = 0
    private var pauseTask: Task<Void, Never>?
    var neuralPlayTask: Task<Void, Never>?
    private var voicesObserver: NSObjectProtocol?
    private var bluetoothManager: CBCentralManager?

    public init(historyStore: HistoryStore) {
        self.historyStore = historyStore
        super.init()
        exportFormat = ExportFormat(rawValue: UserDefaults.standard.string(forKey: "defaultFormat") ?? "") ?? .m4a
        loudnessTarget = LoudnessTarget(rawValue: UserDefaults.standard.string(forKey: "defaultTarget") ?? "") ?? .off
        self.liveSynthesizer.delegate = self
        self.pronunciationRules = historyStore.loadPronunciationRules()
        if #available(macOS 14.0, *) {
            voicesObserver = NotificationCenter.default.addObserver(
                forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshVoices()
                }
            }
        }
        selectedVoiceID = UserDefaults.standard.string(forKey: "defaultVoice") ?? ""
        refreshVoices()
        recomputeStats()
        recoverDrafts()
    }

    deinit {
        if let voicesObserver {
            NotificationCenter.default.removeObserver(voicesObserver)
        }
    }

    public var selectedVoice: VoiceProfile? {
        systemVoices.first { $0.id == selectedVoiceID }
    }

    public func refreshVoices() {
        let voices = tts.availableVoices(includeNovelty: false)
        systemVoices = voices
        let personalVoices = voices.filter { $0.category == "Personal Voice" }
        personalVoiceCount = personalVoices.count
        updatePersonalVoiceStatusLabel()

        if selectedVoiceID.isEmpty || !voices.contains(where: { $0.id == selectedVoiceID }), let first = voices.first {
            selectedVoiceID = first.id
        }
        let neuralCount = voices.filter { $0.engine == .neuralKokoro }.count
        if personalVoiceCount > 0 {
            statusText = "\(personalVoiceCount) Personal + \(neuralCount) Neural + \(voices.count - neuralCount - personalVoiceCount) macOS voices · 100% Local"
        } else if neuralCount > 0 {
            statusText = "\(neuralCount) Neural + \(voices.count - neuralCount) macOS voices · 100% Local"
        } else {
            statusText = "\(voices.count) studio-ready local macOS voices"
        }
    }

    private func updatePersonalVoiceStatusLabel() {
        if #available(macOS 14.0, *) {
            switch AVSpeechSynthesizer.personalVoiceAuthorizationStatus {
            case .authorized:
                personalVoiceStatusLabel = personalVoiceCount > 0 ? "Use My Voice (\(personalVoiceCount))" : "Set Up in Settings"
            case .denied:
                personalVoiceStatusLabel = "Denied in Settings"
            case .unsupported:
                personalVoiceStatusLabel = "Requires macOS 14+"
            case .notDetermined:
                personalVoiceStatusLabel = "Enable My Voice"
            @unknown default:
                personalVoiceStatusLabel = "Enable My Voice"
            }
        } else {
            personalVoiceStatusLabel = "Requires macOS 14+"
        }
    }

    public func requestOrSelectPersonalVoice() {
        guard #available(macOS 14.0, *) else {
            statusText = "Personal Voice requires macOS 14 Sonoma or later."
            return
        }
        if let existing = systemVoices.first(where: { $0.category == "Personal Voice" }) {
            selectedVoiceID = existing.id
            statusText = "Selected your Personal Voice: \(existing.name). Press Play to hear your own voice."
            return
        }
        let current = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
        if current == .authorized {
            openPersonalVoiceSettings()
            statusText = "No Personal Voice found yet. Create yours in System Settings → Accessibility → Personal Voice, then click Refresh."
            return
        }
        if current == .denied {
            openPersonalVoiceSettings()
            statusText = "Personal Voice access was denied. Enable Script Reader in System Settings → Privacy & Security → Personal Voice."
            return
        }
        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshVoices()
                if status == .authorized {
                    if let firstPersonal = self.systemVoices.first(where: { $0.category == "Personal Voice" }) {
                        self.selectedVoiceID = firstPersonal.id
                        self.statusText = "Personal Voice authorized and selected! Press Play to hear your own voice."
                    } else {
                        self.openPersonalVoiceSettings()
                        self.statusText = "Authorized! Create your voice in System Settings → Accessibility → Personal Voice, then click Refresh."
                    }
                } else {
                    self.statusText = "Personal Voice permission was not granted."
                }
            }
        }
    }

    public func openPersonalVoiceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public func refreshBluetoothStatus() {
        switch CBManager.authorization {
        case .allowedAlways:
            bluetoothStatusLabel = "Bluetooth Ready"
        case .denied:
            bluetoothStatusLabel = "Open Settings"
        case .restricted:
            bluetoothStatusLabel = "Restricted"
        case .notDetermined:
            bluetoothStatusLabel = "Allow Bluetooth"
        @unknown default:
            bluetoothStatusLabel = "Allow Bluetooth"
        }
    }

    public func requestBluetoothAccess() {
        if CBManager.authorization == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        bluetoothManager = CBCentralManager(delegate: self, queue: nil)
        refreshBluetoothStatus()
        statusText = "Checking Bluetooth permission — audio routes automatically to connected Bluetooth devices."
    }

    public func openSoundOutputSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public func pasteScriptFromClipboard() {
        if let pasted = NSPasteboard.general.string(forType: .string),
           !pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            replaceScript(pasted)
            statusText = "Pasted \(pasted.count) characters from clipboard"
        } else {
            statusText = "Clipboard has no text to paste"
        }
    }

    public func copyScriptToClipboard() {
        let trimmed = scriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusText = "Nothing to copy"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(scriptText, forType: .string)
        statusText = "Copied script to clipboard"
    }

    public func clearScript() {
        replaceScript("")
        statusText = "Script cleared"
    }

    public func auditionSelectedVoice() {
        stopPlayback()
        let sampleText = "Welcome to Austin State Hospital. Clear, natural studio narration."
        if let sid = VoiceProfile.kokoroSpeakerID(for: selectedVoiceID) {
            auditionNeural(text: sampleText, speakerID: sid, label: selectedVoice?.name ?? "Neural Voice")
            return
        }
        let voice = AVSpeechSynthesisVoice(identifier: selectedVoiceID)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        let sampleSegment = ScriptSegment(
            index: 0,
            display: sampleText,
            spoken: sampleText,
            pauseAfterMs: 0
        )
        let utterance = SystemTTSSynthesizer.makeUtterance(
            for: sampleSegment,
            defaultVoice: voice,
            allVoices: AVSpeechSynthesisVoice.speechVoices(),
            params: params
        )
        statusText = "Auditioning \(selectedVoice?.name ?? "voice")..."
        liveSynthesizer.speak(utterance)
    }

    public func auditionText(_ text: String, with candidate: VoiceProfile? = nil) {
        let selectedVoiceID = candidate?.id ?? self.selectedVoiceID
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stopPlayback()
        if let sid = VoiceProfile.kokoroSpeakerID(for: selectedVoiceID) {
            auditionNeural(text: trimmed, speakerID: sid, label: candidate?.name ?? selectedVoice?.name ?? "Neural Voice")
            return
        }
        let voice = AVSpeechSynthesisVoice(identifier: selectedVoiceID)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voice
        utterance.rate = max(0.25, min(0.75, params.rate))
        utterance.pitchMultiplier = params.pitchMultiplier
        liveSynthesizer.speak(utterance)
    }

    private func auditionNeural(text: String, speakerID: Int, label: String) {
        let speed = params.rate / 0.50
        statusText = "Synthesizing \(label)..."
        neuralPlayTask = Task {
            do {
                let url = historyStore.previewDirectory.appendingPathComponent("\(UUID()).wav")
                try await kokoro.synthesizeSegment(text: text, speakerID: speakerID, speed: speed, outputURL: url)
                guard !Task.isCancelled else { return }
                let player = try AVAudioPlayer(contentsOf: url)
                player.delegate = self
                player.prepareToPlay()
                player.play()
                self.masteredPlayer = player
                self.statusText = "Auditioning \(label) (Neural)"
            } catch {
                guard !Task.isCancelled else { return }
                self.statusText = error.localizedDescription
            }
        }
    }

    public func applyPreset(_ preset: ScriptPreset) {
        selectedPreset = preset
        var updated = preset.parameters
        updated.usePronunciationRules = params.usePronunciationRules
        params = updated
    }

    public func insertTag(_ tag: String) {
        insertAtSelection(tag)
    }

    @discardableResult
    public func savePronunciationRules(_ newRules: [PronunciationRule]) -> Bool {
        guard StudioProject.validRules(newRules) else {
            statusText = "Check for empty or duplicate terms."
            return false
        }
        do { try historyStore.savePronunciationRules(newRules) }
        catch { statusText = "Rules not saved. \(error.localizedDescription)"; return false }
        pronunciationRules = newRules
        recomputeStats()
        invalidateAudio()
        statusText = "Saved \(newRules.count) pronunciation rules"
        return true
    }

    public func exportPronunciationRulesJSON() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ASH_Pronunciation_Rules.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(pronunciationRules)
            try data.write(to: url, options: .atomic)
            statusText = "Exported \(pronunciationRules.count) rules to \(url.lastPathComponent)"
        } catch {
            statusText = "Failed to export rules: \(error.localizedDescription)"
        }
    }

    public func openScriptFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text, .rtf, .json, UTType(filenameExtension: "srstudio") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        openDocument(url)
    }

    public func togglePlayPause() {
        guard !isExporting else { return }
        if isPlaying {
            if let player = masteredPlayer {
                if isPaused {
                    player.play()
                    isPaused = false
                    statusText = "Resumed Neural playback"
                } else {
                    player.pause()
                    isPaused = true
                    statusText = "Paused"
                }
                return
            }
            if isPaused {
                liveSynthesizer.continueSpeaking()
                isPaused = false
                statusText = "Resumed playback"
            } else {
                liveSynthesizer.pauseSpeaking(at: .word)
                isPaused = true
                statusText = "Paused"
            }
            return
        }

        playFromSegment(0)
    }

    public func playFromSegment(_ startIndex: Int) {
        stopPlayback()
        recomputeStats()
        playParsed(startIndex)
    }

    func readSelection(fromCursor: Bool) {
        guard let editor else { return }
        let selected = editor.selectedRange()
        let text = fromCursor ? (scriptText as NSString).substring(from: selected.location) : selection
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            statusText = "Select text or place the cursor before a sentence."
            return
        }
        stopPlayback()
        let parts = parser.parse(text, defaultSentencePauseMs: params.sentencePauseMs, defaultParagraphPauseMs: params.paragraphPauseMs,
                                 pronunciationRules: params.usePronunciationRules ? pronunciationRules : [])
        playParsed(0, selection: parts)
    }

    private func playParsed(_ startIndex: Int, selection: [ScriptSegment]? = nil) {
        let parsedSegments = selection ?? self.parsedSegments
        guard !parsedSegments.isEmpty else {
            statusText = "Paste a script first"
            return
        }

        let safeStart = max(0, min(startIndex, parsedSegments.count - 1))
        if VoiceProfile.kokoroSpeakerID(for: selectedVoiceID) != nil {
            let snapshot = project
            if selection == nil, safeStart == 0, let cached = rawCache, cached.0 == snapshot, FileManager.default.fileExists(atPath: cached.1.path) {
                playFile(cached.1)
                statusText = "Playing raw narration"
                return
            }
            let slice = Array(parsedSegments[safeStart...])
            let voiceID = selectedVoiceID
            let voiceName = selectedVoice?.name ?? "Neural Voice"
            var raw = params
            raw.studioEQEnabled = false
            let currentParams = raw
            operation = "Generating narration"
            isExporting = true
            progress = 0.05
            statusText = "Synthesizing \(voiceName) (Neural)..."

            neuralPlayTask = Task {
                do {
                    let playURL = historyStore.previewDirectory.appendingPathComponent("\(UUID()).wav")
                    _ = try await tts.renderToFile(
                        segments: slice,
                        voiceID: voiceID,
                        params: currentParams,
                        outputURL: playURL,
                        format: .wav
                    ) { p in
                        Task { @MainActor in self.progress = p }
                    }
                    guard !Task.isCancelled else { return }
                    if selection == nil, safeStart == 0 { rawCache = (snapshot, playURL) }
                    let player = try AVAudioPlayer(contentsOf: playURL)
                    player.delegate = self
                    player.prepareToPlay()
                    player.play()
                    self.masteredPlayer = player
                    self.isExporting = false
                    self.isPlaying = true
                    self.isPaused = false
                    self.progress = 1.0
                    self.statusText = "Raw narration · \(voiceName)"
                } catch {
                    guard !Task.isCancelled else { return }
                    self.isExporting = false
                    self.isPlaying = false
                    self.statusText = error.localizedDescription
                }
            }
            return
        }

        activeSegments = parsedSegments
        currentSegmentIndex = safeStart
        isPlaying = true
        isPaused = false
        progress = Double(safeStart) / Double(max(1, activeSegments.count))
        speakCurrentSegment()
    }

    public func stopPlayback() {
        pauseTask?.cancel()
        pauseTask = nil
        neuralPlayTask?.cancel()
        neuralPlayTask = nil
        let cancelled = isExporting
        isExporting = false
        operation = ""
        liveSynthesizer.stopSpeaking(at: .immediate)
        masteredPlayer?.stop()
        masteredPlayer = nil
        isPlaying = false
        isPaused = false
        isMasteredPreviewPlaying = false
        activeSegmentIndex = nil
        progress = 0
        statusText = cancelled ? "Operation cancelled" : "Stopped"
    }

    /// Renders the script through the full Natural Prosody + Vocal Warmth DSP mastering chain
    /// and plays the studio-mastered result right inside Script Reader.
    public func playMasteredPreview() {
        if isMasteredPreviewPlaying {
            stopPlayback()
            return
        }
        stopPlayback()
        recomputeStats()
        let segments = parsedSegments
        guard !segments.isEmpty else {
            statusText = "Paste a script before previewing"
            return
        }

        operation = "Previewing finish"
        isExporting = true
        progress = 0.05
        let voiceID = selectedVoiceID
        let currentParams = params
        let snapshot = project
        if let cached = previewCache, cached.0 == snapshot, FileManager.default.fileExists(atPath: cached.1.path) {
            isExporting = false
            playFile(cached.1)
            isMasteredPreviewPlaying = isPlaying
            return
        }
        let profileName = currentParams.studioEQEnabled ? currentParams.masteringProfile.rawValue : "Raw"
        statusText = "Rendering Studio Preview (\(profileName))..."

        neuralPlayTask = Task {
            do {
                let previewURL = historyStore.previewDirectory.appendingPathComponent("\(UUID()).wav")
                _ = try await tts.renderToFile(
                    segments: segments,
                    voiceID: voiceID,
                    params: currentParams,
                    outputURL: previewURL,
                    format: .wav
                ) { p in
                    Task { @MainActor in self.progress = p }
                }
                guard !Task.isCancelled else { return }
                previewCache = (snapshot, previewURL)
                let player = try AVAudioPlayer(contentsOf: previewURL)
                player.delegate = self
                player.prepareToPlay()
                player.play()
                self.masteredPlayer = player
                self.isExporting = false
                self.isMasteredPreviewPlaying = true
                self.isPlaying = true
                self.progress = 1.0
                self.statusText = "Playing Studio Mastered Preview (\(profileName))"
            } catch {
                guard !Task.isCancelled else { return }
                self.isExporting = false
                self.isMasteredPreviewPlaying = false
                self.statusText = error.localizedDescription
            }
        }
    }

    /// Renders the current script with ASH rules & prosody and hands it directly to Voice Changer Studio.
    public func sendToVoiceChanger() {
        stopPlayback()
        recomputeStats()
        let segments = parsedSegments
        guard !segments.isEmpty else {
            statusText = "Paste a script before sending to Voice Changer"
            return
        }

        operation = "Preparing Voice Changer take"
        isExporting = true
        progress = 0.05
        let voiceID = selectedVoiceID
        let currentParams = params
        let voiceName = selectedVoice?.name ?? "Narration"
        statusText = "Rendering narration for Voice Changer Studio..."

        neuralPlayTask = Task {
            do {
                let dest = historyStore.audioCacheDirectory
                    .appendingPathComponent("ScriptTake_\(UUID()).wav")
                _ = try await tts.renderToFile(
                    segments: segments,
                    voiceID: voiceID,
                    params: currentParams,
                    outputURL: dest,
                    format: .wav
                ) { p in
                    Task { @MainActor in self.progress = p }
                }
                guard !Task.isCancelled else { return }
                self.isExporting = false
                self.progress = 1.0
                self.statusText = "Sent '\(voiceName)' take to Voice Changer Studio"
                self.onSendToVoiceChanger?(dest, "Script (\(voiceName))")
            } catch {
                guard !Task.isCancelled else { return }
                self.isExporting = false
                self.statusText = error.localizedDescription
            }
        }
    }

    public func exportAudio() {
        recomputeStats()
        let segments = parsedSegments
        guard !segments.isEmpty else {
            statusText = "Paste a script before exporting"
            return
        }

        guard let destinationURL = exportDestination(title, exportFormat) else { return }
        stopPlayback()
        operation = "Exporting narration"

        isExporting = true
        progress = 0
        statusText = loudnessTarget == .off
            ? "Rendering & mastering audio locally..."
            : "Rendering & normalizing to \(loudnessTarget.rawValue)..."

        let voiceID = selectedVoiceID
        let currentParams = params
        let currentFormat = exportFormat
        let target = loudnessTarget
        let snapshot = project
        let cached = params.studioEQEnabled ? previewCache : (rawCache ?? previewCache)

        neuralPlayTask = Task {
            do {
                if let cached, cached.0 == snapshot, FileManager.default.fileExists(atPath: cached.1.path) {
                    _ = try await exporter.export(sourceURL: cached.1, to: destinationURL, format: currentFormat, loudnessTarget: target)
                    progress = 1
                } else if target == .off {
                    _ = try await tts.renderToFile(
                        segments: segments,
                        voiceID: voiceID,
                        params: currentParams,
                        outputURL: destinationURL,
                        format: currentFormat
                    ) { p in
                        Task { @MainActor in self.progress = p }
                    }
                } else {
                    let tempWav = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ScriptRaw_\(UUID().uuidString).wav")
                    defer { try? FileManager.default.removeItem(at: tempWav) }
                    _ = try await tts.renderToFile(
                        segments: segments,
                        voiceID: voiceID,
                        params: currentParams,
                        outputURL: tempWav,
                        format: .wav
                    ) { p in
                        Task { @MainActor in self.progress = p * 0.85 }
                    }
                    _ = try await exporter.export(
                        sourceURL: tempWav,
                        to: destinationURL,
                        format: currentFormat,
                        loudnessTarget: target
                    )
                    self.progress = 1.0
                }

                guard !Task.isCancelled else { return }
                isExporting = false
                lastExport = destinationURL
                statusText = "Exported \(destinationURL.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
            } catch {
                guard !Task.isCancelled else { return }
                isExporting = false
                statusText = error.localizedDescription
            }
        }
    }

    // WP-1C: Batch Multi-Script Export Queue
    public func exportBatchScripts() {
        guard !batchRunning else { return }
        let pickScripts = NSOpenPanel()
        pickScripts.title = "Select Scripts to Batch Export"
        pickScripts.allowedContentTypes = [.plainText, .text, .rtf]
        pickScripts.allowsMultipleSelection = true
        pickScripts.canChooseDirectories = false
        guard pickScripts.runModal() == .OK, !pickScripts.urls.isEmpty else { return }

        let pickFolder = NSOpenPanel()
        pickFolder.title = "Choose Output Folder"
        pickFolder.canChooseFiles = false
        pickFolder.canChooseDirectories = true
        pickFolder.canCreateDirectories = true
        guard pickFolder.runModal() == .OK, let outputDir = pickFolder.url else { return }

        batchFolder = outputDir
        batchSettings = project
        runBatch(pickScripts.urls)
    }

    func runBatch(_ urls: [URL]) {
        guard !batchRunning, let folder = batchFolder, let settings = batchSettings else { return }
        batchFiles = urls
        batchIndex = 0
        fileProgress = 0
        batchResults = []
        batchRunning = true
        panel = .queue
        batchTask = Task {
            let results = await batchQueue.exportBatch(scriptURLs: urls, outputDirectory: folder,
                voiceID: settings.voice, params: settings.parameters, pronunciationRules: settings.rules,
                format: settings.format, loudnessTarget: settings.loudness, fileProgress: { i, p in
                    Task { @MainActor in if self.batchIndex == i { self.fileProgress = p } }
                }, onResult: { item in
                    Task { @MainActor in if self.batchRunning { self.batchResults.append(item) } }
                }) { done, _, _ in
                    Task { @MainActor in self.batchIndex = done; self.fileProgress = 0 }
                }
            batchResults = results
            batchRunning = false
            statusText = "Batch \(Task.isCancelled ? "cancelled" : "finished") · \(results.filter(\.succeeded).count) of \(urls.count) exported"
        }
    }

    private func speakCurrentSegment() {
        guard isPlaying, currentSegmentIndex < activeSegments.count else {
            isPlaying = false
            isPaused = false
            activeSegmentIndex = nil
            progress = 1.0
            statusText = "Playback finished"
            return
        }

        let segment = activeSegments[currentSegmentIndex]
        activeSegmentIndex = currentSegmentIndex
        if activeSegments == parsedSegments { locate(currentSegmentIndex) }
        let defaultVoice = AVSpeechSynthesisVoice(identifier: selectedVoiceID)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        let utterance = SystemTTSSynthesizer.makeUtterance(
            for: segment,
            defaultVoice: defaultVoice,
            allVoices: AVSpeechSynthesisVoice.speechVoices(),
            params: params
        )

        progress = Double(currentSegmentIndex) / Double(max(1, activeSegments.count))
        statusText = "Speaking cue \(currentSegmentIndex + 1) of \(activeSegments.count)..."
        liveSynthesizer.speak(utterance)
    }

    private func handleSegmentFinished() {
        guard isPlaying, currentSegmentIndex < activeSegments.count else { return }
        let pauseMs = activeSegments[currentSegmentIndex].pauseAfterMs
        currentSegmentIndex += 1

        if currentSegmentIndex >= activeSegments.count {
            isPlaying = false
            isPaused = false
            activeSegmentIndex = nil
            progress = 1.0
            statusText = "Playback finished"
            return
        }

        if pauseMs > 0 {
            pauseTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(pauseMs) * 1_000_000)
                guard !Task.isCancelled else { return }
                self?.speakCurrentSegment()
            }
        } else {
            speakCurrentSegment()
        }
    }

    func recomputeStats() {
        let rules = params.usePronunciationRules ? pronunciationRules : []
        let segments = parser.parse(
            scriptText,
            defaultSentencePauseMs: params.sentencePauseMs,
            defaultParagraphPauseMs: params.paragraphPauseMs,
            pronunciationRules: rules
        )
        parsedSegments = segments
        let extraPauseMs = segments.reduce(0) { $0 + $1.pauseAfterMs }
        let wpm = 150.0 * Double(params.rate / 0.50)
        stats = ScriptStats.compute(text: segments.map(\.display).joined(separator: "\n"), wordsPerMinute: max(60, wpm), extraPauseMs: extraPauseMs)
    }
}

extension ScriptReaderViewModel: AVSpeechSynthesizerDelegate {
    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            self?.handleSegmentFinished()
        }
    }
}

extension ScriptReaderViewModel: AVAudioPlayerDelegate {
    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.masteredPlayer === player else { return }
            self.masteredPlayer = nil
            self.activeSegmentIndex = nil
            self.isPlaying = false
            self.isPaused = false
            self.isMasteredPreviewPlaying = false
            self.statusText = "Playback finished"
        }
    }
}

extension ScriptReaderViewModel: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.refreshBluetoothStatus()
            if central.state == .poweredOn {
                self.statusText = "Bluetooth ready — audio routes automatically to connected Bluetooth devices."
            }
        }
    }
}
