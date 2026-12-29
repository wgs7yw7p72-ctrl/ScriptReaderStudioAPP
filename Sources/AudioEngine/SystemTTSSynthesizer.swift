import Foundation
@preconcurrency import AVFoundation
import CoreModels

public enum SystemTTSError: LocalizedError, Sendable {
    case emptyScript
    case synthesisFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyScript:
            return "Paste or type a script before playing or exporting."
        case .synthesisFailed(let reason):
            return "Speech synthesis failed: \(reason)"
        }
    }
}

public final class SystemTTSSynthesizer: SpeechSynthesizing, @unchecked Sendable {
    private let dspChain = StudioDSPChain()
    private let exporter = AudioExporter()
    private let kokoro = KokoroNeuralTTS()

    public init() {}

    private static let noveltyVoiceNames: Set<String> = [
        "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos",
        "good news", "jester", "organ", "superstar", "trinoids", "whisper", "wobble", "zarvox"
    ]

    public func availableVoices() -> [VoiceProfile] {
        availableVoices(includeNovelty: false)
    }

    public func availableVoices(includeNovelty: Bool) -> [VoiceProfile] {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let filtered = includeNovelty ? voices : voices.filter { voice in
            let lower = voice.name.lowercased()
            return !Self.noveltyVoiceNames.contains { lower == $0 || lower.hasPrefix("\($0) ") }
        }
        let source = filtered.isEmpty ? voices : filtered

        let scored: [(VoiceProfile, Int, Bool)] = source.map { voice in
            let qualityLabel: String?
            var score = 0
            var isPersonal = false

            if #available(macOS 14.0, *), voice.voiceTraits.contains(.isPersonalVoice) {
                isPersonal = true
                score += 1000
                qualityLabel = "Personal Voice"
            } else {
                if voice.language.hasPrefix("en") { score += 100 }
                if voice.language == "en-US" { score += 45 }
                if voice.name.localizedCaseInsensitiveContains("Siri") { score += 70 }
                if voice.name.localizedCaseInsensitiveContains("Evan") { score += 55 }
                if voice.name.localizedCaseInsensitiveContains("Zoe") || voice.name.localizedCaseInsensitiveContains("Ava") {
                    score += 50
                }

                switch voice.quality {
                case .premium:
                    qualityLabel = "Premium"
                    score += 120
                case .enhanced:
                    qualityLabel = "Enhanced"
                    score += 75
                default:
                    qualityLabel = nil
                }
            }

            let profile = VoiceProfile(
                id: voice.identifier,
                name: isPersonal ? "\(voice.name) (My Voice)" : voice.name,
                engine: .systemMacOS,
                language: voice.language,
                qualityBadge: qualityLabel,
                category: isPersonal ? "Personal Voice" : voice.language
            )
            return (profile, score, isPersonal)
        }

        let personalVoices = scored
            .filter { $0.2 }
            .sorted { $0.0.name < $1.0.name }
            .map(\.0)

        let macOSVoices = scored
            .filter { !$0.2 }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.name < rhs.0.name
            }
            .map(\.0)

        if KokoroNeuralTTS.isAvailable {
            return personalVoices + VoiceProfile.kokoroNeuralVoices + macOSVoices
        }
        return personalVoices + macOSVoices
    }

    /// Builds an AVSpeechUtterance with Natural Prosody shaping (sentence cadence, question lift,
    /// tone tags, and SSML micro-pauses on em-dashes/semicolons/colons).
    public static func makeUtterance(
        for segment: ScriptSegment,
        defaultVoice: AVSpeechSynthesisVoice?,
        allVoices: [AVSpeechSynthesisVoice],
        params: SpeechParameters
    ) -> AVSpeechUtterance {
        let utterance: AVSpeechUtterance
        if params.naturalProsodyEnabled, let ssml = buildSSML(for: segment.spoken),
           let ssmlUtterance = AVSpeechUtterance(ssmlRepresentation: ssml) {
            utterance = ssmlUtterance
        } else {
            utterance = AVSpeechUtterance(string: segment.spoken)
        }

        if let overrideName = segment.voiceNameOverride,
           let matched = allVoices.first(where: { $0.name.localizedCaseInsensitiveContains(overrideName) }) {
            utterance.voice = matched
        } else {
            utterance.voice = defaultVoice
        }

        var effectiveRate = params.rate * (segment.rateMultiplier ?? 1.0) * segment.tone.rateOffset
        var effectivePitch = params.pitchMultiplier * segment.tone.pitchOffset

        if params.naturalProsodyEnabled {
            let trimmed = segment.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
            let wordCount = trimmed.split(whereSeparator: \.isWhitespace).count
            if trimmed.hasSuffix("?") {
                effectivePitch *= 1.035
                effectiveRate *= 1.02
            } else if trimmed.hasSuffix("!") {
                effectivePitch *= 1.025
                effectiveRate *= 1.03
            } else if wordCount >= 18 {
                // Slightly ease pace on long clinical/technical sentences for natural breathability
                effectiveRate *= 0.96
            } else if wordCount <= 5 {
                // Short headings/takeaways land with grounded authority
                effectiveRate *= 0.95
                effectivePitch *= 0.985
            }
        }

        utterance.rate = max(0.25, min(0.75, effectiveRate))
        utterance.pitchMultiplier = max(0.75, min(1.35, effectivePitch))
        return utterance
    }

    /// Escapes text to clean SSML and adds subtle natural pauses on em-dashes, colons, and semicolons.
    private static func buildSSML(for text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Only construct SSML when natural punctuation or *emphasis* markers exist
        let hasMarkupTriggers = trimmed.contains("—") || trimmed.contains(";") || trimmed.contains(":") || trimmed.contains("*")
        guard hasMarkupTriggers else { return nil }

        var escaped = trimmed
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")

        // Convert *word* emphasis markers into SSML <emphasis>
        if let emphRegex = try? NSRegularExpression(pattern: #"\*([^*]+)\*"#) {
            let ns = escaped as NSString
            escaped = emphRegex.stringByReplacingMatches(
                in: escaped,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: #"<emphasis level="strong">$1</emphasis>"#
            )
        }

        // Insert subtle natural clause micro-pauses
        escaped = escaped
            .replacingOccurrences(of: "—", with: #"<break time="190ms"/>"#)
            .replacingOccurrences(of: ";", with: #";<break time="150ms"/>"#)
            .replacingOccurrences(of: ": ", with: #": <break time="140ms"/>"#)

        return "<speak>\(escaped)</speak>"
    }

    public func renderToFile(
        segments: [ScriptSegment],
        voiceID: String,
        params: SpeechParameters,
        outputURL: URL,
        format: ExportFormat,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        guard !segments.isEmpty else {
            throw SystemTTSError.emptyScript
        }

        if #available(macOS 14.0, *),
           let chosen = AVSpeechSynthesisVoice(identifier: voiceID),
           chosen.voiceTraits.contains(.isPersonalVoice) {
            throw SystemTTSError.synthesisFailed(
                "Apple Personal Voice is protected on-device for live playback only. Click Play to hear your own voice read this script aloud, or choose a Neural/System voice to export an audio file."
            )
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptReaderExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rawWavURL = tempDir.appendingPathComponent("raw_narration.wav")
        if let speakerID = VoiceProfile.kokoroSpeakerID(for: voiceID) {
            try await kokoro.renderSegmentsToWav(
                segments: segments,
                defaultSpeakerID: speakerID,
                params: params,
                destinationURL: rawWavURL,
                onProgress: { p in onProgress(p * 0.72) }
            )
        } else {
            try await synthesizeSegmentsToWav(
                segments: segments,
                voiceID: voiceID,
                params: params,
                destinationURL: rawWavURL,
                onProgress: { p in onProgress(p * 0.72) }
            )
        }

        try Task.checkCancellation()
        let masteredURL: URL
        let effectiveProfile: TTSMasteringProfile = params.studioEQEnabled ? params.masteringProfile : .raw
        if effectiveProfile != .raw {
            let masteredWav = tempDir.appendingPathComponent("mastered_narration.wav")
            masteredURL = try dspChain.applyStudioMastering(
                inputURL: rawWavURL,
                outputURL: masteredWav,
                profile: effectiveProfile
            )
        } else {
            masteredURL = rawWavURL
        }
        onProgress(0.88)

        let finalURL = try await exporter.export(sourceURL: masteredURL, to: outputURL, format: format)
        onProgress(1.0)
        return finalURL
    }

    private func synthesizeSegmentsToWav(
        segments: [ScriptSegment],
        voiceID: String,
        params: SpeechParameters,
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let synth = AVSpeechSynthesizer()
        let defaultVoice = AVSpeechSynthesisVoice(identifier: voiceID)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        let allSystemVoices = AVSpeechSynthesisVoice.speechVoices()

        var outputFile: AVAudioFile?
        var activeFormat: AVAudioFormat?

        for (idx, segment) in segments.enumerated() {
            try Task.checkCancellation()
            let utterance = Self.makeUtterance(
                for: segment,
                defaultVoice: defaultVoice,
                allVoices: allSystemVoices,
                params: params
            )

            let buffers = try await captureBuffers(synthesizer: synth, utterance: utterance)

            for buffer in buffers {
                if outputFile == nil {
                    activeFormat = buffer.format
                    let settings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: buffer.format.sampleRate,
                        AVNumberOfChannelsKey: buffer.format.channelCount,
                        AVLinearPCMBitDepthKey: 16,
                        AVLinearPCMIsFloatKey: false,
                        AVLinearPCMIsBigEndianKey: false
                    ]
                    outputFile = try AVAudioFile(
                        forWriting: destinationURL,
                        settings: settings,
                        commonFormat: buffer.format.commonFormat,
                        interleaved: buffer.format.isInterleaved
                    )
                }
                if buffer.frameLength > 0 {
                    try outputFile?.write(from: buffer)
                }
            }

            if segment.pauseAfterMs > 0, let fmt = activeFormat, let file = outputFile {
                try writeSilence(ms: segment.pauseAfterMs, format: fmt, to: file)
            }

            onProgress(Double(idx + 1) / Double(segments.count))
        }

        guard outputFile != nil else {
            throw SystemTTSError.synthesisFailed("No audio frames were produced by AVSpeechSynthesizer.")
        }
        outputFile = nil
    }

    private final class WriteCompletionDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private let onComplete: @Sendable () -> Void

        init(onComplete: @escaping @Sendable () -> Void) {
            self.onComplete = onComplete
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            onComplete()
        }

        func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            onComplete()
        }
    }

    private final class CaptureState: @unchecked Sendable {
        let lock = NSLock()
        var collected: [AVAudioPCMBuffer] = []
        var resumed = false
        var delegateHolder: WriteCompletionDelegate?
    }

    private func captureBuffers(
        synthesizer: AVSpeechSynthesizer,
        utterance: AVSpeechUtterance
    ) async throws -> [AVAudioPCMBuffer] {
        try await withCheckedThrowingContinuation { continuation in
            let state = CaptureState()

            let finish: @Sendable () -> Void = {
                state.lock.lock()
                guard !state.resumed else {
                    state.lock.unlock()
                    return
                }
                state.resumed = true
                let result = state.collected
                state.delegateHolder = nil
                state.lock.unlock()
                continuation.resume(returning: result)
            }

            let delegate = WriteCompletionDelegate(onComplete: finish)
            state.delegateHolder = delegate
            synthesizer.delegate = delegate

            // Safety timeout (20s per segment) so a stalled speech daemon can never deadlock the UI
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 20.0) {
                finish()
            }

            synthesizer.write(utterance) { buffer in
                state.lock.lock()
                if state.resumed {
                    state.lock.unlock()
                    return
                }

                guard let pcm = buffer as? AVAudioPCMBuffer else {
                    state.lock.unlock()
                    return
                }
                if pcm.frameLength == 0 {
                    state.resumed = true
                    let result = state.collected
                    state.delegateHolder = nil
                    state.lock.unlock()
                    continuation.resume(returning: result)
                    return
                }
                // Copy PCM buffer because AVSpeechSynthesizer may reuse the backing memory
                if let copy = AVAudioPCMBuffer(pcmFormat: pcm.format, frameCapacity: pcm.frameLength) {
                    copy.frameLength = pcm.frameLength
                    let channels = Int(pcm.format.channelCount)
                    if let src = pcm.floatChannelData, let dst = copy.floatChannelData {
                        for ch in 0..<channels {
                            memcpy(dst[ch], src[ch], Int(pcm.frameLength) * MemoryLayout<Float>.size)
                        }
                    } else if let src = pcm.int16ChannelData, let dst = copy.int16ChannelData {
                        for ch in 0..<channels {
                            memcpy(dst[ch], src[ch], Int(pcm.frameLength) * MemoryLayout<Int16>.size)
                        }
                    }
                    state.collected.append(copy)
                }
                state.lock.unlock()
            }
        }
    }

    private func writeSilence(ms: Int, format: AVAudioFormat, to file: AVAudioFile) throws {
        let totalFrames = AVAudioFrameCount(max(0, Int((format.sampleRate * Double(ms)) / 1000.0)))
        guard totalFrames > 0 else { return }

        let chunkSize: AVAudioFrameCount = 4096
        guard let silentBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else { return }

        var remaining = totalFrames
        while remaining > 0 {
            let count = min(remaining, chunkSize)
            silentBuffer.frameLength = count
            // Freshly allocated AVAudioPCMBuffer is zero-initialized, zero explicitly to be safe
            let channels = Int(format.channelCount)
            if let floatData = silentBuffer.floatChannelData {
                for ch in 0..<channels {
                    memset(floatData[ch], 0, Int(count) * MemoryLayout<Float>.size)
                }
            } else if let int16Data = silentBuffer.int16ChannelData {
                for ch in 0..<channels {
                    memset(int16Data[ch], 0, Int(count) * MemoryLayout<Int16>.size)
                }
            }
            try file.write(from: silentBuffer)
            remaining -= count
        }
    }
}
