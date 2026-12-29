@preconcurrency import AVFoundation
import CoreModels
import Foundation

public enum AudioExportError: LocalizedError, Sendable {
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .exportFailed(let reason):
            return "Audio export failed: \(reason)"
        }
    }
}

public struct AudioExporter: Sendable {
    private let normalizer = LoudnessNormalizer()

    public init() {}

    public func export(
        sourceURL: URL,
        to destinationURL: URL,
        format: ExportFormat,
        loudnessTarget: LoudnessTarget = .off
    ) async throws -> URL {
        try Task.checkCancellation()
        let staging = destinationURL.deletingLastPathComponent()
            .appendingPathComponent(".studio-\(UUID().uuidString).\(format.rawValue)")
        defer { try? FileManager.default.removeItem(at: staging) }
        try await encode(sourceURL, to: staging, format: format, loudnessTarget: loudnessTarget)
        try Task.checkCancellation()
        // Same-directory rename commits the finished file without losing a previous export on failure.
        guard rename(staging.path, destinationURL.path) == 0 else {
            throw AudioExportError.exportFailed(String(cString: strerror(errno)))
        }
        return destinationURL
    }

    @discardableResult
    private func encode(
        _ sourceURL: URL, to destinationURL: URL, format: ExportFormat,
        loudnessTarget: LoudnessTarget
    ) async throws -> URL {
        var workingURL = sourceURL
        var tempNormalizedURL: URL?
        defer { if let tmp = tempNormalizedURL { try? FileManager.default.removeItem(at: tmp) } }
        if loudnessTarget != .off {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("Normalized_\(UUID().uuidString).wav")
            tempNormalizedURL = tmp
            workingURL = try await normalizer.normalize(sourceURL: sourceURL, target: loudnessTarget, outputURL: tmp)
        }
        try Task.checkCancellation()
        switch format {
        case .wav:
            if workingURL.pathExtension.lowercased() == "wav" {
                try FileManager.default.copyItem(at: workingURL, to: destinationURL)
                return destinationURL
            }
            return try await convertToWav(sourceURL: workingURL, destinationURL: destinationURL)

        case .m4a:
            return try await convertToM4A(sourceURL: workingURL, destinationURL: destinationURL)
        }
    }

    private func convertToWav(sourceURL: URL, destinationURL: URL) async throws -> URL {
        do {
            let inputFile = try AVAudioFile(forReading: sourceURL)
            let format = inputFile.processingFormat
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            var outputFile: AVAudioFile? = try AVAudioFile(
                forWriting: destinationURL,
                settings: settings,
                commonFormat: format.commonFormat,
                interleaved: format.isInterleaved
            )

            let bufferCapacity: AVAudioFrameCount = 8192
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bufferCapacity) else {
                throw AudioExportError.exportFailed("Could not allocate PCM buffer.")
            }

            while inputFile.framePosition < inputFile.length {
                try Task.checkCancellation()
                try inputFile.read(into: buffer)
                if buffer.frameLength > 0 {
                    try outputFile?.write(from: buffer)
                }
            }
            outputFile = nil
            return destinationURL
        }
    }

    private func convertToM4A(sourceURL: URL, destinationURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioExportError.exportFailed("Could not create AVAssetExportSession.")
        }
        session.outputURL = destinationURL
        session.outputFileType = .m4a

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                session.exportAsynchronously {
                    continuation.resume()
                }
            }
        } onCancel: {
            session.cancelExport()
        }
        try Task.checkCancellation()

        guard session.status == .completed else {
            throw AudioExportError.exportFailed(
                session.error?.localizedDescription ?? "Status \(session.status.rawValue)")
        }
        return destinationURL
    }
}
