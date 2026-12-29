import Foundation
import AVFoundation
import CoreBluetooth
import UIKit

public enum iOSVoicePreset: String, CaseIterable, Identifiable, Sendable {
    case deepBroadcast = "Deep Broadcast"
    case studioNarrator = "Studio Narrator"
    case warmAudiobook = "Warm Audiobook"
    case brightCrisp = "Bright & Crisp"
    case deeperMale = "Deeper Male Shift"
    case higherFemale = "Higher Female Shift"
    case movieTrailer = "Movie Trailer"
    case radioComms = "Radio / Comms"

    public var id: String { rawValue }

    var pitchCents: Float {
        switch self {
        case .deepBroadcast: return -180
        case .studioNarrator: return 0
        case .warmAudiobook: return -60
        case .brightCrisp: return 80
        case .deeperMale: return -350
        case .higherFemale: return 350
        case .movieTrailer: return -280
        case .radioComms: return 0
        }
    }

    var lowGain: Float {
        switch self {
        case .deepBroadcast, .movieTrailer: return 5.5
        case .warmAudiobook, .deeperMale: return 4.0
        case .studioNarrator: return 2.0
        case .brightCrisp: return -1.0
        case .higherFemale: return -3.0
        case .radioComms: return -14.0
        }
    }

    var presenceGain: Float {
        switch self {
        case .studioNarrator, .brightCrisp: return 3.5
        case .deepBroadcast: return 2.5
        case .radioComms: return 6.0
        default: return 1.0
        }
    }

    var wetReverb: Float {
        switch self {
        case .movieTrailer: return 18
        case .warmAudiobook: return 8
        default: return 0
        }
    }
}

public enum iOSVoiceMode: String, CaseIterable, Identifiable, Sendable {
    case neural = "Neural (28)"
    case personal = "My Voice"
    case apple = "Apple"

    public var id: String { rawValue }
}

public struct iOSPronunciationRule: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var written: String
    public var spoken: String

    public init(id: UUID = UUID(), written: String, spoken: String) {
        self.id = id
        self.written = written
        self.spoken = spoken
    }

    public static let defaultASHRules: [iOSPronunciationRule] = [
        iOSPronunciationRule(written: "myAvatar NX", spoken: "my Avatar N X"),
        iOSPronunciationRule(written: "myAvatar", spoken: "my Avatar"),
        iOSPronunciationRule(written: "IAMOnline", spoken: "I A M Online"),
        iOSPronunciationRule(written: "myDay", spoken: "my Day"),
        iOSPronunciationRule(written: "eMAR", spoken: "E Mar"),
        iOSPronunciationRule(written: "PRN", spoken: "P R N"),
        iOSPronunciationRule(written: "ASH", spoken: "Austin State Hospital"),
        iOSPronunciationRule(written: "CPOE", spoken: "C P O E"),
        iOSPronunciationRule(written: "EHR", spoken: "E H R")
    ]
}

@MainActor
public final class iOSStudioController: NSObject, ObservableObject {
    @Published public var previousScript: String?
    @Published public var renderedScript = ""
    @Published public var renderedVoice: Int32?
    @Published public var renderedSpeed: Float?
    public var currentAudio: Bool {
        voiceMode == .neural && renderedScript == preprocess(scriptText) &&
            renderedVoice == selectedNeuralVoiceID && renderedSpeed == neuralSpeed
    }
    @Published public var scriptText: String = """
    Welcome to Script Reader Studio, your private, offline voice studio. Everything runs right on your device with zero cloud uploads and no internet required.

    To get started, clear this box and type or paste anything you want read aloud. Choose from 28 neural voices, Apple system voices, or your own Personal Voice. [pause 0.8s]

    Adjust the speed anytime, pause and resume without starting over, route audio to Bluetooth headphones, or customize pronunciation rules in Settings. You can also record and shape your voice in the Voice Changer tab. Tap Play Script whenever you're ready to listen.
    """
    @Published public var voiceMode: iOSVoiceMode = .neural {
        didSet {
            useNeuralEngine = (voiceMode == .neural)
        }
    }
    @Published public var useNeuralEngine: Bool = true
    @Published public var selectedNeuralVoiceID: Int32 = 19 // Orus-Style Blend
    @Published public var neuralSpeed: Float = 1.0

    @Published public var availableVoices: [AVSpeechSynthesisVoice] = []
    @Published public var selectedVoiceID: String = ""
    @Published public var personalVoices: [AVSpeechSynthesisVoice] = []
    @Published public var selectedPersonalVoiceID: String = ""
    @Published public var personalVoiceStatusLabel: String = "Allow My Personal Voice"
    @Published public var personalVoiceAuthorized: Bool = false

    @Published public var speakingRate: Float = 0.49
    @Published public var voicePitch: Float = 1.0
    @Published public var sentencePauseMs: Int = 350
    @Published public var paragraphPauseMs: Int = 750

    @Published public var applyASHRules: Bool = true
    @Published public var pronunciationRules: [iOSPronunciationRule] = []
    @Published public var isGenerating: Bool = false
    @Published public var generationProgress: Double = 0
    @Published public var generationDetail: String = ""
    @Published public var isSpeaking: Bool = false
    @Published public var isPaused: Bool = false
    @Published public var lastRenderedURL: URL?

    // MARK: - Live Word Count & Estimated Reading Time

    public var scriptWordCount: Int {
        let stripped = Self.stripCueTags(scriptText)
        return stripped.split { $0.isWhitespace || $0.isNewline }.count
    }

    public var estimatedReadSeconds: Int {
        let words = scriptWordCount
        guard words > 0 else { return 0 }
        let speedMultiplier: Double = voiceMode == .neural
            ? max(0.5, Double(neuralSpeed))
            : max(0.5, Double(speakingRate / 0.50))
        let effectiveWPM = 150.0 * speedMultiplier
        let speechSec = (Double(words) / effectiveWPM) * 60.0
        let cuePauseSec = Self.totalPauseCueSeconds(in: scriptText)
        return max(1, Int((speechSec + cuePauseSec).rounded()))
    }

    public var formattedEstimatedDuration: String {
        let total = estimatedReadSeconds
        guard total > 0 else { return "0s" }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        } else if minutes > 0 {
            return seconds > 0 ? "\(minutes)m \(seconds)s" : "\(minutes)m"
        } else {
            return "\(seconds)s"
        }
    }

    private static func stripCueTags(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\[[^\]]+\]"#) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: " "
        )
    }

    private static func totalPauseCueSeconds(in text: String) -> Double {
        guard let regex = try? NSRegularExpression(pattern: #"\[pause\s+([0-9]+(?:\.[0-9]+)?)s?\]"#, options: .caseInsensitive) else {
            return 0
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var total = 0.0
        for match in matches where match.numberOfRanges >= 2 {
            if let secs = Double(ns.substring(with: match.range(at: 1))) {
                total += max(0, min(10, secs))
            }
        }
        return total
    }
    @Published public var statusText: String = "Kokoro v1.0 Neural · 100% On-Device"
    @Published public var activeAudioRouteName: String = "iPhone Speaker"
    @Published public var bluetoothPermissionLabel: String = "Allow Bluetooth"

    // Voice Changer state
    @Published public var isRenderingTake = false
    @Published public var selectedPreset: iOSVoicePreset = .deepBroadcast {
        didSet { if oldValue != selectedPreset { processedURL = nil } }
    }
    @Published public var isRecording: Bool = false
    @Published public var recordedURL: URL?
    @Published public var processedURL: URL?
    @Published public var changerStatus: String = "Record your voice to apply local DSP"

    private let synthesizer = AVSpeechSynthesizer()
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var generationTask: Task<Void, Never>?
    private var cancelFlag = AtomicCancelFlag()
    private var voicesObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var bluetoothManager: CBCentralManager?

    private static let rulesStorageKey = "ScriptReaderiOS.pronunciationRules.v1"

    public override init() {
        super.init()
        synthesizer.delegate = self
        configureAudioSession()
        loadPronunciationRules()
        loadVoices()
        refreshAudioRouteName()
        refreshBluetoothPermissionLabel()
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAudioRouteName()
            }
        }
        if #available(iOS 17.0, *) {
            voicesObserver = NotificationCenter.default.addObserver(
                forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.loadVoices()
                }
            }
        }
    }

    deinit {
        if let voicesObserver {
            NotificationCenter.default.removeObserver(voicesObserver)
        }
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
    }

    private func configureAudioSession() {
        DispatchQueue.global(qos: .utility).async {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(
                .playAndRecord,
                mode: .spokenAudio,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP]
            )
            try? session.setActive(true)
            DispatchQueue.main.async {
                self.refreshAudioRouteName()
            }
        }
    }

    public func refreshAudioRouteName() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        activeAudioRouteName = outputs.first?.portName ?? "iPhone Speaker"
    }

    public func refreshBluetoothPermissionLabel() {
        switch CBManager.authorization {
        case .allowedAlways:
            bluetoothPermissionLabel = "Bluetooth Allowed"
        case .denied:
            bluetoothPermissionLabel = "Enable in Settings"
        case .restricted:
            bluetoothPermissionLabel = "Restricted"
        case .notDetermined:
            bluetoothPermissionLabel = "Allow Bluetooth"
        @unknown default:
            bluetoothPermissionLabel = "Allow Bluetooth"
        }
    }

    public func requestBluetoothPermission() {
        if CBManager.authorization == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
            return
        }
        bluetoothManager = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: true])
        statusText = "Checking Bluetooth permission & audio devices..."
        refreshBluetoothPermissionLabel()
        refreshAudioRouteName()
    }

    public func applyPastedText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusText = "Clipboard has no text to paste"
            return
        }
        previousScript = scriptText
        scriptText = text
        statusText = "Pasted \(text.count) characters from clipboard"
    }

    public func pasteScriptFromClipboard() {
        if let text = UIPasteboard.general.string {
            applyPastedText(text)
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
        UIPasteboard.general.string = scriptText
        statusText = "Copied script to clipboard"
    }

    public func clearScript() {
        previousScript = scriptText
        scriptText = ""
        statusText = "Script cleared"
    }

    // MARK: - Pronunciation Rules Persistence (100% On-Device)

    public func loadPronunciationRules() {
        if let data = UserDefaults.standard.data(forKey: Self.rulesStorageKey),
           let decoded = try? JSONDecoder().decode([iOSPronunciationRule].self, from: data) {
            pronunciationRules = decoded
        } else {
            pronunciationRules = iOSPronunciationRule.defaultASHRules
        }
    }

    private func persistPronunciationRules() {
        if let data = try? JSONEncoder().encode(pronunciationRules) {
            UserDefaults.standard.set(data, forKey: Self.rulesStorageKey)
        }
    }

    public func addPronunciationRule(written: String, spoken: String) {
        let w = written.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !s.isEmpty else { return }
        if let idx = pronunciationRules.firstIndex(where: { $0.written.caseInsensitiveCompare(w) == .orderedSame }) {
            pronunciationRules[idx].written = w
            pronunciationRules[idx].spoken = s
        } else {
            pronunciationRules.insert(iOSPronunciationRule(written: w, spoken: s), at: 0)
        }
        persistPronunciationRules()
    }

    public func updatePronunciationRule(_ rule: iOSPronunciationRule) {
        let w = rule.written.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = rule.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty, !s.isEmpty else { return }
        if let idx = pronunciationRules.firstIndex(where: { $0.id == rule.id }) {
            pronunciationRules[idx].written = w
            pronunciationRules[idx].spoken = s
            persistPronunciationRules()
        }
    }

    public func deletePronunciationRules(at offsets: IndexSet) {
        pronunciationRules.remove(atOffsets: offsets)
        persistPronunciationRules()
    }

    public func resetPronunciationRules() {
        pronunciationRules = iOSPronunciationRule.defaultASHRules
        persistPronunciationRules()
    }

    // MARK: - Voices & Apple Personal Voice (iOS 17+)

    public func loadVoices() {
        let all = AVSpeechSynthesisVoice.speechVoices()
        var foundPersonal: [AVSpeechSynthesisVoice] = []
        var foundApple: [AVSpeechSynthesisVoice] = []

        for voice in all {
            if #available(iOS 17.0, *), voice.voiceTraits.contains(.isPersonalVoice) {
                foundPersonal.append(voice)
            } else if voice.language.hasPrefix("en") {
                foundApple.append(voice)
            }
        }

        personalVoices = foundPersonal.sorted { $0.name < $1.name }
        if selectedPersonalVoiceID.isEmpty || !personalVoices.contains(where: { $0.identifier == selectedPersonalVoiceID }) {
            selectedPersonalVoiceID = personalVoices.first?.identifier ?? ""
        }

        availableVoices = foundApple.sorted { lhs, rhs in
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }
            return lhs.name < rhs.name
        }
        if selectedVoiceID.isEmpty || !availableVoices.contains(where: { $0.identifier == selectedVoiceID }) {
            selectedVoiceID = availableVoices.first?.identifier ?? ""
        }

        updatePersonalVoiceStatus()
    }

    private func updatePersonalVoiceStatus() {
        if #available(iOS 17.0, *) {
            let status = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
            personalVoiceAuthorized = (status == .authorized)
            switch status {
            case .authorized:
                personalVoiceStatusLabel = personalVoices.isEmpty
                    ? "Create in iPhone Settings"
                    : "Ready (\(personalVoices.count) Personal Voice)"
            case .denied:
                personalVoiceStatusLabel = "Enable in iPhone Settings"
            case .unsupported:
                personalVoiceStatusLabel = "Requires iOS 17+"
            case .notDetermined:
                personalVoiceStatusLabel = "Allow My Personal Voice"
            @unknown default:
                personalVoiceStatusLabel = "Allow My Personal Voice"
            }
        } else {
            personalVoiceAuthorized = false
            personalVoiceStatusLabel = "Requires iOS 17+"
        }
    }

    public func requestPersonalVoiceAccess() {
        guard #available(iOS 17.0, *) else {
            statusText = "Personal Voice requires iOS 17 or later."
            return
        }
        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.loadVoices()
                if status == .authorized {
                    if !self.personalVoices.isEmpty {
                        self.voiceMode = .personal
                        self.statusText = "Your Personal Voice is ready! Tap Play Script."
                    } else {
                        self.statusText = "Authorized! Create your voice in Settings → Accessibility → Personal Voice."
                    }
                } else {
                    self.statusText = "Personal Voice access was not granted."
                }
            }
        }
    }

    private func preprocess(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if applyASHRules {
            let sortedRules = pronunciationRules.sorted { $0.written.count > $1.written.count }
            for rule in sortedRules {
                guard !rule.written.isEmpty else { continue }
                text = text.replacingOccurrences(of: rule.written, with: rule.spoken, options: .caseInsensitive)
            }
        }
        return text
    }

    public func testSelectedVoice() {
        let sample = "Welcome to Austin State Hospital. This is a natural studio voice preview running completely offline on your iPhone."
        speak(customText: sample, audition: true)
    }

    public func speakScript() {
        speak(customText: scriptText)
    }

    private func speak(customText: String, audition: Bool = false) {
        stopSpeaking()
        let prepared = preprocess(customText)
        guard !prepared.isEmpty else { return }

        if voiceMode == .neural {
            let voice = iOSKokoroCatalog.voice(for: selectedNeuralVoiceID)
            let speed = neuralSpeed
            let flag = AtomicCancelFlag()
            cancelFlag = flag
            isGenerating = true
            generationProgress = 0.02
            generationDetail = "Warming up \(voice.name) on-device…"
            statusText = "Generating \(voice.name) on-device…"

            let progressHandler: @Sendable (Double, Int, Int) -> Void = { [weak self] progress, done, total in
                guard let strongSelf = self else { return }
                Task { @MainActor in
                    guard !flag.isCancelled, strongSelf.isGenerating else { return }
                    strongSelf.generationProgress = progress
                    if done == 0 {
                        strongSelf.generationDetail = "Synthesizing \(voice.name) (\(total) \(total == 1 ? "part" : "parts"))…"
                    } else {
                        strongSelf.generationDetail = "Part \(done) of \(total) · \(voice.name)"
                    }
                    strongSelf.statusText = "Generating \(voice.name) (\(Int((progress * 100).rounded()))%)…"
                }
            }

            generationTask = Task { [weak self] in
                let start = Date()
                do {
                    let wavURL = try await iOSKokoroEngine.shared.synthesize(
                        text: prepared,
                        voice: voice,
                        speed: speed,
                        isCancelled: { flag.isCancelled },
                        onProgress: progressHandler
                    )
                    guard !Task.isCancelled && !flag.isCancelled, let self else { return }
                    try? FileManager.default.setAttributes(
                        [.protectionKey: FileProtectionType.completeUnlessOpen],
                        ofItemAtPath: wavURL.path
                    )
                    let elapsed = String(format: "%.1fs", Date().timeIntervalSince(start))
                    self.isGenerating = false
                    self.generationProgress = 1.0
                    self.generationDetail = ""
                    if !audition {
                        self.renderedScript = prepared
                        self.renderedVoice = voice.id
                        self.renderedSpeed = speed
                        self.lastRenderedURL = wavURL
                    }
                    self.playNeuralAudio(url: wavURL, label: "\(voice.name) · Ready in \(elapsed)")
                } catch is CancellationError {
                    guard let self, self.cancelFlag === flag else { return }
                    self.isGenerating = false
                    self.generationProgress = 0
                    self.generationDetail = ""
                    self.isSpeaking = false
                    self.statusText = "Generation cancelled"
                } catch {
                    guard !Task.isCancelled && !flag.isCancelled, let self else { return }
                    self.isGenerating = false
                    self.generationProgress = 0
                    self.generationDetail = ""
                    self.isSpeaking = false
                    self.statusText = "Neural error: \(error.localizedDescription)"
                }
            }
            return
        }

        // Apple Personal Voice or Apple System Voice on-device playback
        var cleaned = prepared
        if let regex = try? NSRegularExpression(pattern: #"\[[^\]]+\]"#) {
            cleaned = regex.stringByReplacingMatches(
                in: cleaned,
                range: NSRange(cleaned.startIndex..., in: cleaned),
                withTemplate: " "
            )
        }

        let targetVoice: AVSpeechSynthesisVoice?
        if voiceMode == .personal {
            guard let pv = personalVoices.first(where: { $0.identifier == selectedPersonalVoiceID }) ?? personalVoices.first else {
                statusText = "Tap Allow My Personal Voice or create one in Settings → Accessibility → Personal Voice."
                return
            }
            targetVoice = pv
            statusText = "Speaking with your Personal Voice (\(pv.name))..."
        } else {
            targetVoice = AVSpeechSynthesisVoice(identifier: selectedVoiceID) ?? AVSpeechSynthesisVoice(language: "en-US")
            statusText = "Speaking with Apple Voice..."
        }

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.voice = targetVoice
        utterance.rate = max(0.30, min(0.65, speakingRate))
        utterance.pitchMultiplier = max(0.75, min(1.25, voicePitch))
        utterance.postUtteranceDelay = Double(sentencePauseMs) / 1000.0
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    private func playNeuralAudio(url: URL, label: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let audioPlayer = try AVAudioPlayer(contentsOf: url)
                audioPlayer.delegate = self
                audioPlayer.prepareToPlay()
                audioPlayer.play()
                DispatchQueue.main.async {
                    self.player = audioPlayer
                    self.isSpeaking = true
                    self.statusText = "Playing \(label)"
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSpeaking = false
                    self.statusText = "Playback error: \(error.localizedDescription)"
                }
            }
        }
    }

    public func togglePauseResume() {
        if let activePlayer = player, voiceMode == .neural {
            if isPaused {
                activePlayer.play()
                isPaused = false
                isSpeaking = true
                statusText = "Resumed playback"
            } else if activePlayer.isPlaying {
                activePlayer.pause()
                isPaused = true
                statusText = "Paused · Tap Resume to continue"
            }
            return
        }

        if isPaused {
            synthesizer.continueSpeaking()
            isPaused = false
            isSpeaking = true
            statusText = "Resumed playback"
        } else if synthesizer.isSpeaking {
            synthesizer.pauseSpeaking(at: .immediate)
            isPaused = true
            statusText = "Paused · Tap Resume to continue"
        }
    }

    public func stopSpeaking() {
        cancelFlag.cancel()
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        generationProgress = 0
        generationDetail = ""
        synthesizer.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        isSpeaking = false
        isPaused = false
        statusText = useNeuralEngine ? "Kokoro v1.0 Neural · Ready" : "Apple Voices · Ready"
    }

    // MARK: - On-Device Voice Changer
    public func toggleRecording() {
        if isRecording {
            recorder?.stop()
            isRecording = false
            if let recordedURL {
                try? FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.completeUnlessOpen],
                    ofItemAtPath: recordedURL.path
                )
            }
            changerStatus = "Take captured — tap Apply Preset"
            return
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iOS_MicTake.m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            recorder = try AVAudioRecorder(url: url, settings: settings)
            guard recorder?.record() == true else { throw CocoaError(.fileWriteUnknown) }
            recordedURL = url
            processedURL = nil
            isRecording = true
            changerStatus = "Recording on iPhone microphone..."
        } catch {
            changerStatus = "Mic error: \(error.localizedDescription)"
        }
    }

    public func applyVoicePreset() {
        guard let inputURL = recordedURL else {
            changerStatus = "Record a voice take first"
            return
        }
        changerStatus = "Rendering \(selectedPreset.rawValue)..."
        let preset = selectedPreset
        isRenderingTake = true

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let outURL = try Self.renderVoicePresetSync(inputURL: inputURL, preset: preset)
                DispatchQueue.main.async {
                    self.isRenderingTake = false
                    guard self.recordedURL == inputURL && self.selectedPreset == preset else { return }
                    self.processedURL = outURL
                    self.changerStatus = "Ready · \(preset.rawValue) applied"
                }
            } catch {
                DispatchQueue.main.async {
                    self.isRenderingTake = false
                    self.changerStatus = "DSP failed: \(error.localizedDescription)"
                }
            }
        }
    }

    nonisolated private static func renderVoicePresetSync(inputURL: URL, preset: iOSVoicePreset) throws -> URL {
        let sourceFile = try AVAudioFile(forReading: inputURL)
        let format = sourceFile.processingFormat
        let engine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        let pitchNode = AVAudioUnitTimePitch()
        let eqNode = AVAudioUnitEQ(numberOfBands: 3)
        let reverbNode = AVAudioUnitReverb()

        pitchNode.pitch = preset.pitchCents
        eqNode.bands[0].filterType = .lowShelf
        eqNode.bands[0].frequency = 180
        eqNode.bands[0].gain = preset.lowGain
        eqNode.bands[0].bypass = false

        eqNode.bands[1].filterType = .parametric
        eqNode.bands[1].frequency = 2800
        eqNode.bands[1].bandwidth = 1.0
        eqNode.bands[1].gain = preset.presenceGain
        eqNode.bands[1].bypass = false

        eqNode.bands[2].filterType = .highShelf
        eqNode.bands[2].frequency = 7500
        eqNode.bands[2].gain = preset == .radioComms ? -12 : 1.0
        eqNode.bands[2].bypass = false

        reverbNode.loadFactoryPreset(.smallRoom)
        reverbNode.wetDryMix = preset.wetReverb

        engine.attach(playerNode)
        engine.attach(pitchNode)
        engine.attach(eqNode)
        engine.attach(reverbNode)

        engine.connect(playerNode, to: pitchNode, format: format)
        engine.connect(pitchNode, to: eqNode, format: format)
        engine.connect(eqNode, to: reverbNode, format: format)
        engine.connect(reverbNode, to: engine.mainMixerNode, format: format)

        let maxFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: maxFrames)
        try engine.start()
        playerNode.scheduleFile(sourceFile, at: nil, completionHandler: nil)
        playerNode.play()

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptReader_\(preset.rawValue.replacingOccurrences(of: " ", with: "_")).wav")
        let outSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let outFile = try AVAudioFile(forWriting: outURL, settings: outSettings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: maxFrames)!

        while engine.manualRenderingSampleTime < sourceFile.length {
            let remaining = AVAudioFrameCount(sourceFile.length - engine.manualRenderingSampleTime)
            let framesToRender = min(maxFrames, remaining)
            let status = try engine.renderOffline(framesToRender, to: buffer)
            if status == .success {
                try outFile.write(from: buffer)
            } else {
                break
            }
        }
        engine.stop()
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: outURL.path
        )
        return outURL
    }

    public func playAudio(url: URL?) {
        guard let url else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let audioPlayer = try AVAudioPlayer(contentsOf: url)
                audioPlayer.delegate = self
                audioPlayer.prepareToPlay()
                audioPlayer.play()
                DispatchQueue.main.async {
                    self.player = audioPlayer
                }
            } catch {
                DispatchQueue.main.async {
                    self.changerStatus = "Playback error: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Privacy: Local Data Export & Permanent Deletion

    public func exportLocalDataJSON() -> URL? {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        let audioFiles = ((try? fm.contentsOfDirectory(atPath: tempDir.path)) ?? [])
            .filter { $0.hasSuffix(".wav") || $0.hasSuffix(".m4a") }
            .sorted()

        let payload: [String: Any] = [
            "appName": "Script Reader Studio (iOS)",
            "policyVersion": "1.0.0",
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "useNeuralEngine": useNeuralEngine,
            "selectedNeuralVoiceID": selectedNeuralVoiceID,
            "neuralSpeed": neuralSpeed,
            "applyASHRules": applyASHRules,
            "selectedPreset": selectedPreset.rawValue,
            "localAudioFiles": audioFiles
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        let exportURL = tempDir.appendingPathComponent("ScriptReaderiOS_DataExport.json")
        do {
            try data.write(to: exportURL, options: .atomic)
            try? fm.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: exportURL.path)
            return exportURL
        } catch {
            return nil
        }
    }

    @discardableResult
    public func deleteAllLocalAudio() -> Int {
        stopSpeaking()
        if isRecording {
            recorder?.stop()
            isRecording = false
        }
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        var removed = 0
        if let items = try? fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil) {
            for item in items {
                let ext = item.pathExtension.lowercased()
                if ext == "wav" || ext == "m4a" || item.lastPathComponent == "ScriptReaderiOS_DataExport.json" {
                    if (try? fm.removeItem(at: item)) != nil {
                        removed += 1
                    }
                }
            }
        }
        lastRenderedURL = nil
        previousScript = nil
        renderedScript = ""
        recordedURL = nil
        processedURL = nil
        statusText = "Local audio cleared · 100% On-Device"
        changerStatus = "Local recordings cleared"
        return removed
    }
}

extension iOSStudioController: AVSpeechSynthesizerDelegate {
    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
            self.isPaused = false
            self.statusText = "Playback finished"
        }
    }
}

extension iOSStudioController: AVAudioPlayerDelegate {
    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isSpeaking = false
            self.isPaused = false
            self.statusText = "Playback finished · 100% On-Device"
        }
    }
}

extension iOSStudioController: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            self.refreshBluetoothPermissionLabel()
            self.refreshAudioRouteName()
            if central.state == .poweredOn {
                self.statusText = "Bluetooth ready · Output: \(self.activeAudioRouteName)"
            }
        }
    }
}

private final class AtomicCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}
