import Foundation
import SherpaOnnxC

public struct iOSNeuralVoice: Identifiable, Hashable, Sendable {
    public let id: Int32
    public let name: String
    public let subtitle: String
    public let isUK: Bool

    public var displayName: String {
        "\(name) — \(subtitle)"
    }
}

public enum iOSKokoroCatalog {
    public static let voices: [iOSNeuralVoice] = [
        iOSNeuralVoice(id: 19, name: "Orus-Style", subtitle: "Firm Narrative US Male (Blend)", isUK: false),
        iOSNeuralVoice(id: 14, name: "Fenrir", subtitle: "Deep Firm US Male", isUK: false),
        iOSNeuralVoice(id: 16, name: "Michael", subtitle: "Calm Confident US Male", isUK: false),
        iOSNeuralVoice(id: 17, name: "Onyx", subtitle: "Rich Resonant US Male", isUK: false),
        iOSNeuralVoice(id: 13, name: "Eric", subtitle: "Warm Professional US Male", isUK: false),
        iOSNeuralVoice(id: 15, name: "Liam", subtitle: "Clear Modern US Male", isUK: false),
        iOSNeuralVoice(id: 26, name: "George", subtitle: "Distinguished UK Male", isUK: true),
        iOSNeuralVoice(id: 25, name: "Fable", subtitle: "Expressive UK Male", isUK: true),
        iOSNeuralVoice(id: 12, name: "Echo", subtitle: "Smooth Studio US Male", isUK: false),
        iOSNeuralVoice(id: 18, name: "Puck", subtitle: "Energetic US Male", isUK: false),
        iOSNeuralVoice(id: 11, name: "Adam", subtitle: "Classic US Male", isUK: false),
        iOSNeuralVoice(id: 24, name: "Daniel", subtitle: "Broadcast UK Male", isUK: true),
        iOSNeuralVoice(id: 27, name: "Lewis", subtitle: "Steady UK Male", isUK: true),
        iOSNeuralVoice(id: 3,  name: "Heart", subtitle: "Warm Expressive US Female", isUK: false),
        iOSNeuralVoice(id: 2,  name: "Bella", subtitle: "Clear Studio US Female", isUK: false),
        iOSNeuralVoice(id: 9,  name: "Sarah", subtitle: "Natural US Female", isUK: false),
        iOSNeuralVoice(id: 6,  name: "Nicole", subtitle: "Soft Whisper-Clear US Female", isUK: false),
        iOSNeuralVoice(id: 5,  name: "Kore", subtitle: "Firm Clinical US Female", isUK: false),
        iOSNeuralVoice(id: 1,  name: "Aoede", subtitle: "Articulate US Female", isUK: false),
        iOSNeuralVoice(id: 7,  name: "Nova", subtitle: "Bright US Female", isUK: false),
        iOSNeuralVoice(id: 0,  name: "Alloy", subtitle: "Balanced US Female", isUK: false),
        iOSNeuralVoice(id: 8,  name: "River", subtitle: "Calm Neutral US Voice", isUK: false),
        iOSNeuralVoice(id: 4,  name: "Jessica", subtitle: "Friendly US Female", isUK: false),
        iOSNeuralVoice(id: 10, name: "Sky", subtitle: "Light US Female", isUK: false),
        iOSNeuralVoice(id: 21, name: "Emma", subtitle: "Polished UK Female", isUK: true),
        iOSNeuralVoice(id: 22, name: "Isabella", subtitle: "Warm UK Female", isUK: true),
        iOSNeuralVoice(id: 20, name: "Alice", subtitle: "Crisp UK Female", isUK: true),
        iOSNeuralVoice(id: 23, name: "Lily", subtitle: "Gentle UK Female", isUK: true),
    ]

    public static func voice(for id: Int32) -> iOSNeuralVoice {
        voices.first(where: { $0.id == id }) ?? voices[0]
    }
}

public enum iOSKokoroError: LocalizedError {
    case modelMissing(String)
    case engineInitFailed
    case generationFailed

    public var errorDescription: String? {
        switch self {
        case .modelMissing(let detail): return "Kokoro model missing: \(detail)"
        case .engineInitFailed: return "Failed to initialize Kokoro neural engine."
        case .generationFailed: return "Kokoro could not synthesize audio for this script."
        }
    }
}

/// Thread-safe on-device Kokoro-82M v1.0 neural TTS engine using bundled SherpaOnnxC.
/// Compatible with both sherpa-onnx v1.x and GPL-free sherpa-onnx >= 2.0.1 (lexicon-only).
public final class iOSKokoroEngine: @unchecked Sendable {
    public static let shared = iOSKokoroEngine()

    private let queue = DispatchQueue(label: "org.ash.scriptreader.ios.kokoro", qos: .userInitiated)
    private var ttsHandle: OpaquePointer?
    private var loadedIsUK: Bool?

    private static let spellOutFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "en_US")
        nf.numberStyle = .spellOut
        return nf
    }()

    private init() {}

    deinit {
        if let handle = ttsHandle {
            SherpaOnnxDestroyOfflineTts(handle)
        }
    }

    private func modelDirURL() throws -> URL {
        guard let url = Bundle.main.url(forResource: "kokoro-multi-lang-v1_0", withExtension: nil) else {
            throw iOSKokoroError.modelMissing("kokoro-multi-lang-v1_0 bundle folder not found")
        }
        return url
    }

    private func ensureEngine(isUK: Bool) throws -> OpaquePointer {
        if let existing = ttsHandle, loadedIsUK == isUK {
            return existing
        }
        if let old = ttsHandle {
            SherpaOnnxDestroyOfflineTts(old)
            ttsHandle = nil
            loadedIsUK = nil
        }

        let dir = try modelDirURL()
        let modelPath = dir.appendingPathComponent("model.onnx").path
        let voicesPath = dir.appendingPathComponent("voices.bin").path
        let tokensPath = dir.appendingPathComponent("tokens.txt").path
        let candidateDataDir = dir.appendingPathComponent("espeak-ng-data").path
        let dataDirPath = FileManager.default.fileExists(atPath: candidateDataDir) ? candidateDataDir : ""
        let lexiconPath = dir.appendingPathComponent(isUK ? "lexicon-gb-en.txt" : "lexicon-us-en.txt").path

        guard FileManager.default.fileExists(atPath: modelPath),
              FileManager.default.fileExists(atPath: voicesPath) else {
            throw iOSKokoroError.modelMissing("model.onnx or voices.bin missing")
        }

        let handle: OpaquePointer? = modelPath.withCString { cModel in
            voicesPath.withCString { cVoices in
                tokensPath.withCString { cTokens in
                    dataDirPath.withCString { cDataDir in
                        lexiconPath.withCString { cLexicon in
                            "en".withCString { cLang in
                                "cpu".withCString { cProvider in
                                    var config = SherpaOnnxOfflineTtsConfig()
                                    config.model.kokoro.model = cModel
                                    config.model.kokoro.voices = cVoices
                                    config.model.kokoro.tokens = cTokens
                                    config.model.kokoro.data_dir = cDataDir
                                    config.model.kokoro.lexicon = cLexicon
                                    config.model.kokoro.lang = cLang
                                    config.model.kokoro.length_scale = 1.0
                                    let activeCores = ProcessInfo.processInfo.activeProcessorCount
                                    config.model.num_threads = Int32(max(2, min(4, activeCores - 2)))
                                    config.model.debug = 0
                                    config.model.provider = cProvider
                                    config.max_num_sentences = 1
                                    config.silence_scale = 0.2
                                    return SherpaOnnxCreateOfflineTts(&config)
                                }
                            }
                        }
                    }
                }
            }
        }

        guard let validHandle = handle else {
            throw iOSKokoroError.engineInitFailed
        }
        ttsHandle = validHandle
        loadedIsUK = isUK
        return validHandle
    }

    public func synthesize(
        text: String,
        voice: iOSNeuralVoice,
        speed: Float,
        isCancelled: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (Double, Int, Int) -> Void)? = nil
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let url = try self.synthesizeSync(
                        text: text,
                        voice: voice,
                        speed: speed,
                        isCancelled: isCancelled,
                        onProgress: onProgress
                    )
                    continuation.resume(returning: url)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func synthesizeSync(
        text: String,
        voice: iOSNeuralVoice,
        speed: Float,
        isCancelled: (@Sendable () -> Bool)?,
        onProgress: (@Sendable (Double, Int, Int) -> Void)?
    ) throws -> URL {
        let handle = try ensureEngine(isUK: voice.isUK)
        let clampedSpeed = max(0.7, min(1.4, speed))

        // Parse [pause Xs] cues and split long speech blocks into ~320-char chunks for responsive progress & cancellation
        let rawSegments = parseSegments(from: text)
        var expandedSegments: [ScriptSegment] = []
        var totalSpeechChunks = 0
        for seg in rawSegments {
            switch seg {
            case .pause(let secs):
                expandedSegments.append(.pause(secs))
            case .speech(let block):
                let chunks = Self.splitIntoChunks(block, maxChars: 320)
                for chunk in chunks {
                    expandedSegments.append(.speech(chunk))
                    totalSpeechChunks += 1
                }
            }
        }

        let safeTotal = max(1, totalSpeechChunks)
        var completedChunks = 0
        onProgress?(0.02, 0, safeTotal)

        var allSamples: [Float] = []
        var sampleRate: Int32 = 24000

        for seg in expandedSegments {
            if isCancelled?() == true {
                throw CancellationError()
            }
            switch seg {
            case .pause(let seconds):
                let count = Int(Double(sampleRate) * max(0.1, min(5.0, seconds)))
                allSamples.append(contentsOf: repeatElement(Float(0), count: count))
            case .speech(let chunk):
                let cleaned = Self.normalizeForLexicon(chunk)
                guard !cleaned.isEmpty else {
                    completedChunks += 1
                    onProgress?(Double(completedChunks) / Double(safeTotal), completedChunks, safeTotal)
                    continue
                }
                var genConfig = SherpaOnnxGenerationConfig()
                genConfig.sid = voice.id
                genConfig.speed = clampedSpeed
                genConfig.silence_scale = 0.2
                let audioPtr: UnsafePointer<SherpaOnnxGeneratedAudio>? = cleaned.withCString { cText in
                    SherpaOnnxOfflineTtsGenerateWithConfig(handle, cText, &genConfig, nil, nil)
                }
                if let ptr = audioPtr {
                    defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(ptr) }
                    let audio = ptr.pointee
                    if audio.sample_rate > 0 { sampleRate = audio.sample_rate }
                    if let buf = audio.samples, audio.n > 0 {
                        let slice = UnsafeBufferPointer(start: buf, count: Int(audio.n))
                        allSamples.append(contentsOf: slice)
                    }
                }
                completedChunks += 1
                onProgress?(min(0.98, Double(completedChunks) / Double(safeTotal)), completedChunks, safeTotal)
            }
        }

        if isCancelled?() == true {
            throw CancellationError()
        }

        guard !allSamples.isEmpty else {
            throw iOSKokoroError.generationFailed
        }

        let safeName = voice.name.replacingOccurrences(of: " ", with: "_")
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptReader_\(safeName)_\(UUID()).wav")
        try writeWAV(samples: allSamples, sampleRate: Int(sampleRate), to: outURL)
        onProgress?(1.0, safeTotal, safeTotal)
        return outURL
    }

    /// Splits large text into natural sentence-boundary chunks (and word-splits unpunctuated walls of text)
    /// so progress updates smoothly, Kokoro never hits phoneme limits, and cancellation is responsive.
    private static func splitIntoChunks(_ text: String, maxChars: Int) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else { return trimmed.isEmpty ? [] : [trimmed] }

        var sentences: [String] = []
        trimmed.enumerateSubstrings(in: trimmed.startIndex..<trimmed.endIndex, options: .bySentences) { sub, _, _, _ in
            if let s = sub?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                sentences.append(s)
            }
        }
        if sentences.isEmpty { sentences = [trimmed] }

        var safeSentences: [String] = []
        for sentence in sentences {
            if sentence.count <= maxChars {
                safeSentences.append(sentence)
            } else {
                let words = sentence.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
                var piece = ""
                for w in words {
                    let word = String(w)
                    if !piece.isEmpty, (piece.count + word.count + 1) > maxChars {
                        safeSentences.append(piece)
                        piece = word
                    } else {
                        piece = piece.isEmpty ? word : (piece + " " + word)
                    }
                }
                if !piece.isEmpty { safeSentences.append(piece) }
            }
        }

        var chunks: [String] = []
        var current = ""
        for sentence in safeSentences {
            if !current.isEmpty, (current.count + sentence.count + 1) > maxChars {
                chunks.append(current)
                current = sentence
            } else {
                current = current.isEmpty ? sentence : (current + " " + sentence)
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    /// Expands numbers, percentages, currencies, years, and clinical units for GPL-free lexicon synthesis.
    private static func normalizeForLexicon(_ input: String) -> String {
        var text = input.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        func spellInt(_ v: Int) -> String {
            (spellOutFormatter.string(from: NSNumber(value: v)) ?? String(v))
                .replacingOccurrences(of: "-", with: " ")
        }
        func spellNum(_ raw: String) -> String {
            if raw.contains(".") {
                let parts = raw.split(separator: ".", maxSplits: 1)
                let whole = Int(parts[0]) ?? 0
                let frac = parts[1].compactMap { Int(String($0)).map(spellInt) }.joined(separator: " ")
                return "\(spellInt(whole)) point \(frac)"
            }
            return Int(raw).map(spellInt) ?? raw
        }
        func replace(_ pattern: String, options: NSRegularExpression.Options = [], _ fn: ([String]) -> String) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return }
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { return }
            let mut = NSMutableString(string: text)
            for m in matches.reversed() {
                let groups = (0..<m.numberOfRanges).map { idx -> String in
                    let r = m.range(at: idx)
                    return r.location != NSNotFound ? ns.substring(with: r) : ""
                }
                mut.replaceCharacters(in: m.range, with: fn(groups))
            }
            text = mut as String
        }

        replace(#"\$([0-9]+)(?:\.([0-9]{1,2}))?"#) { g in
            let d = Int(g[1]) ?? 0
            let du = d == 1 ? "dollar" : "dollars"
            if g.count > 2, !g[2].isEmpty, let c = Int(g[2].count == 1 ? g[2] + "0" : g[2]), c > 0 {
                return "\(spellInt(d)) \(du) and \(spellInt(c)) \(c == 1 ? "cent" : "cents")"
            }
            return "\(spellInt(d)) \(du)"
        }
        replace(#"([0-9]+(?:\.[0-9]+)?)%"#) { g in "\(spellNum(g[1])) percent" }
        replace(#"\b([0-9]+(?:\.[0-9]+)?)\s*mg\b"#, options: .caseInsensitive) { g in "\(spellNum(g[1])) milligram" }
        replace(#"\b([0-9]+(?:\.[0-9]+)?)\s*mL\b"#, options: .caseInsensitive) { g in "\(spellNum(g[1])) milliliter" }
        replace(#"\b(19|20)([0-9]{2})\b"#) { g in
            let c = Int(g[1]) ?? 20
            let y = Int(g[2]) ?? 0
            if y == 0 { return c == 20 ? "two thousand" : "\(spellInt(c)) hundred" }
            if y < 10 { return c == 20 ? "two thousand \(spellInt(y))" : "\(spellInt(c)) oh \(spellInt(y))" }
            return "\(spellInt(c)) \(spellInt(y))"
        }
        replace(#"\b([0-9]+(?:\.[0-9]+)?)\b"#) { g in spellNum(g[1]) }
        return text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum ScriptSegment {
        case speech(String)
        case pause(Double)
    }

    private func parseSegments(from input: String) -> [ScriptSegment] {
        // Match [pause 1.0s] or [pause 0.5]
        guard let regex = try? NSRegularExpression(pattern: #"\[pause\s+([0-9]+(?:\.[0-9]+)?)s?\]"#, options: .caseInsensitive) else {
            return [.speech(input)]
        }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        var result: [ScriptSegment] = []
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let textRange = NSRange(location: cursor, length: match.range.location - cursor)
                let piece = stripOtherCues(ns.substring(with: textRange))
                if !piece.isEmpty { result.append(.speech(piece)) }
            }
            if match.numberOfRanges >= 2 {
                let secsStr = ns.substring(with: match.range(at: 1))
                if let secs = Double(secsStr) {
                    result.append(.pause(secs))
                }
            }
            cursor = match.range.location + match.range.length
        }

        if cursor < ns.length {
            let tail = stripOtherCues(ns.substring(from: cursor))
            if !tail.isEmpty { result.append(.speech(tail)) }
        }
        return result
    }

    private func stripOtherCues(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\[[^\]]+\]"#) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: " "
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func writeWAV(samples: [Float], sampleRate: Int, to url: URL) throws {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * 2)
        let chunkSize = 36 + dataSize

        var data = Data(capacity: Int(44 + dataSize))
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: "RIFF".utf8)
        appendLE(chunkSize)
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(numChannels)
        appendLE(UInt32(sampleRate))
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        data.append(contentsOf: "data".utf8)
        appendLE(dataSize)

        for s in samples {
            let clamped = max(-1.0, min(1.0, s))
            let intSample = Int16(clamped * 32767.0)
            appendLE(intSample)
        }
        try data.write(to: url, options: .atomic)
    }
}
