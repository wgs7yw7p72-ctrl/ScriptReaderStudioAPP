import Foundation
@preconcurrency import AVFoundation
import CoreModels

/// Offline two-pass loudness normalizer with -1.0 dBFS true-peak ceiling (WP-4C).
/// shortcut: uses integrated RMS dBFS as a speech LUFS proxy; upgrade to ITU-R BS.1770 K-weighting if broadcast EBU R128 certification is needed.
public struct LoudnessNormalizer: Sendable {
    public init() {}

    public func normalize(
        sourceURL: URL,
        target: LoudnessTarget,
        outputURL: URL
    ) async throws -> URL {
        guard let targetDB = target.targetLUFS else { return sourceURL }
        return try normalizeSync(sourceURL: sourceURL, targetDB: targetDB, outputURL: outputURL)
    }

    private func normalizeSync(sourceURL: URL, targetDB: Double, outputURL: URL) throws -> URL {
        let inputFile = try AVAudioFile(forReading: sourceURL)
        let format = inputFile.processingFormat
        let chunkSize: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            throw AudioExportError.exportFailed("Could not allocate PCM buffer for normalization.")
        }

        // Pass 1: measure integrated RMS across all channels
        var sumSquares: Double = 0
        var sampleCount: Int64 = 0
        while inputFile.framePosition < inputFile.length {
            try Task.checkCancellation()
            try inputFile.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let frames = Int(buffer.frameLength)
            let chCount = Int(format.channelCount)
            for ch in 0..<chCount {
                let ptr = channels[ch]
                for i in 0..<frames {
                    let s = Double(ptr[i])
                    sumSquares += s * s
                }
            }
            sampleCount += Int64(frames * chCount)
        }

        let rms = sampleCount > 0 ? sqrt(sumSquares / Double(sampleCount)) : 0
        let currentDB = rms > 1e-7 ? 20.0 * log10(rms) : -96.0
        let gainDB = max(-24.0, min(24.0, targetDB - currentDB))
        let linearGain = Float(pow(10.0, gainDB / 20.0))
        let ceiling: Float = 0.89125 // -1.0 dBFS peak ceiling

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        let pcmSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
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

        // Pass 2: apply gain with smooth tanh soft-ceiling at -1.0 dBFS
        inputFile.framePosition = 0
        while inputFile.framePosition < inputFile.length {
            try Task.checkCancellation()
            try inputFile.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let frames = Int(buffer.frameLength)
            let chCount = Int(format.channelCount)
            for ch in 0..<chCount {
                let ptr = channels[ch]
                for i in 0..<frames {
                    let scaled = ptr[i] * linearGain
                    if abs(scaled) > ceiling {
                        ptr[i] = ceiling * tanh(scaled / ceiling)
                    } else {
                        ptr[i] = scaled
                    }
                }
            }
            try outputFile?.write(from: buffer)
        }

        outputFile = nil
        return outputURL
    }
}
