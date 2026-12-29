import AVFoundation
import CoreModels
import Foundation

public struct Caption: Sendable {
    public let start, end: Double
    public let text: String

    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }

    public static func subtitles(_ cues: [Caption], webVTT: Bool) -> String {
        func timestamp(_ time: Double) -> String {
            let ms = Int((time * 1000).rounded())
            return String(
                format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, ms / 60000 % 60,
                ms / 1000 % 60, webVTT ? "." : ",", ms % 1000)
        }
        return (webVTT ? "WEBVTT\n\n" : "")
            + cues.enumerated().map { i, cue in
                let text = cue.text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
                    of: "<", with: "&lt;"
                ).replacingOccurrences(of: ">", with: "&gt;")
                return "\(i + 1)\n\(timestamp(cue.start)) --> \(timestamp(cue.end))\n\(text)\n\n"
            }.joined()
    }
}

// Subtitle timing comes from the same PCM frames written to the assembled narration.
public actor SectionRenderer {
    private struct Key: Hashable {
        let voice: String
        let params: SpeechParameters
        let text: String
        let pause: Int
        let rate: Float?
        let speaker: String?
        let tone: DeliveryTone
    }
    private var clips: [Key: URL] = [:]
    private let folder: URL
    public init(folder: URL) { self.folder = folder }

    public func render(
        _ segments: [ScriptSegment], voice: String, params: SpeechParameters,
        regenerate: Int?, progress: @Sendable (Double) -> Void
    ) async throws -> (URL, [Caption]) {
        guard !segments.isEmpty else { throw SystemTTSError.emptyScript }
        var urls: [URL] = []
        var used = Set<Key>()
        for (i, segment) in segments.enumerated() {
            try Task.checkCancellation()
            let key = Key(
                voice: voice, params: params, text: segment.spoken, pause: segment.pauseAfterMs,
                rate: segment.rateMultiplier, speaker: segment.voiceNameOverride, tone: segment.tone)
            used.insert(key)
            if i != regenerate, let url = clips[key], FileManager.default.fileExists(atPath: url.path) {
                urls.append(url)
            } else {
                let url = folder.appendingPathComponent("\(UUID()).wav")
                _ = try await SystemTTSSynthesizer().renderToFile(
                    segments: [segment], voiceID: voice,
                    params: params, outputURL: url, format: .wav
                ) { _ in }
                clips[key] = url
                urls.append(url)
            }
            progress(Double(i + 1) / Double(segments.count))
        }
        clips = clips.filter { used.contains($0.key) }
        let output = folder.appendingPathComponent("\(UUID()).wav")
        return (output, try Self.assemble(urls, segments: segments, output: output))
    }

    static func assemble(_ urls: [URL], segments: [ScriptSegment], output: URL) throws -> [Caption] {
        guard urls.count == segments.count, let first = urls.first else { throw SystemTTSError.emptyScript }
        let format = try AVAudioFile(forReading: first).processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        var file: AVAudioFile? = try AVAudioFile(forWriting: output, settings: settings)
        var written: Int64 = 0
        var cues: [Caption] = []
        for (url, segment) in zip(urls, segments) {
            let source = try AVAudioFile(forReading: url)
            guard source.processingFormat == format, source.length > 0,
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192)
            else {
                throw AudioExportError.exportFailed(
                    "Sections need the same sample rate and channel count. Choose compatible voices.")
            }
            let start = Double(written) / format.sampleRate
            while source.framePosition < source.length {
                try Task.checkCancellation()
                try source.read(into: buffer)
                guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
                try file?.write(from: buffer)
                written += Int64(buffer.frameLength)
            }
            let end = Double(written) / format.sampleRate
            cues.append(Caption(start: start, end: end, text: segment.display))
        }
        file = nil
        guard try AVAudioFile(forReading: output).length == written else {
            throw AudioExportError.exportFailed("Could not verify the caption timeline.")
        }
        return cues
    }
}
