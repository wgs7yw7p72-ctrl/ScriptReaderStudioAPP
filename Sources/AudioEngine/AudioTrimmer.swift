import Foundation
@preconcurrency import AVFoundation

public enum AudioTrimmerError: LocalizedError, Sendable {
    case invalidRange
    case emptyAudio
    case allocationFailed

    public var errorDescription: String? {
        switch self {
        case .invalidRange:
            return "Trim range is invalid (start must be before end)."
        case .emptyAudio:
            return "Source audio file contains no readable frames."
        case .allocationFailed:
            return "Could not allocate PCM buffer for trimming."
        }
    }
}

/// Non-destructive offline audio trimmer with raised-cosine click-free fades (WP-3C).
public final class AudioTrimmer: @unchecked Sendable {
    public init() {}

    /// Trims `sourceURL` to `[startFraction, endFraction]` (0.0...1.0) and applies
    /// smooth raised-cosine fade-in / fade-out (in milliseconds) across all channels.
    public func trim(
        sourceURL: URL,
        startFraction: Double,
        endFraction: Double,
        fadeInMs: Double = 0,
        fadeOutMs: Double = 0,
        outputURL: URL
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try self.trimSync(
                sourceURL: sourceURL,
                startFraction: startFraction,
                endFraction: endFraction,
                fadeInMs: fadeInMs,
                fadeOutMs: fadeOutMs,
                outputURL: outputURL
            )
        }.value
    }

    private func trimSync(
        sourceURL: URL,
        startFraction: Double,
        endFraction: Double,
        fadeInMs: Double,
        fadeOutMs: Double,
        outputURL: URL
    ) throws -> URL {
        let clampedStart = max(0.0, min(1.0, startFraction))
        let clampedEnd = max(0.0, min(1.0, endFraction))
        guard clampedEnd > clampedStart else {
            throw AudioTrimmerError.invalidRange
        }

        let inputFile = try AVAudioFile(forReading: sourceURL)
        let totalFrames = inputFile.length
        guard totalFrames > 0 else {
            throw AudioTrimmerError.emptyAudio
        }

        let format = inputFile.processingFormat
        let sampleRate = format.sampleRate
        let startFrame = AVAudioFramePosition(Double(totalFrames) * clampedStart)
        let endFrame = max(startFrame + 1, min(totalFrames, AVAudioFramePosition(Double(totalFrames) * clampedEnd)))
        let framesToCopy = endFrame - startFrame

        let requestedFadeInFrames = AVAudioFramePosition((max(0, fadeInMs) / 1000.0) * sampleRate)
        let requestedFadeOutFrames = AVAudioFramePosition((max(0, fadeOutMs) / 1000.0) * sampleRate)
        let halfClip = framesToCopy / 2
        let fadeInFrames = min(requestedFadeInFrames, halfClip)
        let fadeOutFrames = min(requestedFadeOutFrames, halfClip)

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let pcmSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        var outputFile: AVAudioFile? = try AVAudioFile(
            forWriting: outputURL,
            settings: pcmSettings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )

        inputFile.framePosition = startFrame
        let chunkSize: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            throw AudioTrimmerError.allocationFailed
        }

        var writtenFrames: AVAudioFramePosition = 0
        let channelCount = Int(format.channelCount)

        while writtenFrames < framesToCopy {
            let remaining = framesToCopy - writtenFrames
            let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkSize), remaining))
            try inputFile.read(into: buffer, frameCount: toRead)
            if buffer.frameLength == 0 { break }

            if let channels = buffer.floatChannelData {
                let count = Int(buffer.frameLength)
                for i in 0..<count {
                    let globalIdx = writtenFrames + AVAudioFramePosition(i)
                    var gain: Float = 1.0

                    if fadeInFrames > 0 && globalIdx < fadeInFrames {
                        let t = Double(globalIdx) / Double(fadeInFrames)
                        gain *= Float(0.5 * (1.0 - cos(.pi * t)))
                    }
                    let distFromEnd = framesToCopy - 1 - globalIdx
                    if fadeOutFrames > 0 && distFromEnd < fadeOutFrames {
                        let t = Double(max(0, distFromEnd)) / Double(fadeOutFrames)
                        gain *= Float(0.5 * (1.0 - cos(.pi * t)))
                    }

                    if gain < 0.9999 {
                        for ch in 0..<channelCount {
                            channels[ch][i] *= gain
                        }
                    }
                }
            }

            try outputFile?.write(from: buffer)
            writtenFrames += AVAudioFramePosition(buffer.frameLength)
        }

        outputFile = nil
        return outputURL
    }
}
