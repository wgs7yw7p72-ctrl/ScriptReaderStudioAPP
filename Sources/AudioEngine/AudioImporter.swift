import Foundation
@preconcurrency import AVFoundation

public enum AudioImportError: LocalizedError, Sendable {
    case unsupportedFile
    case noAudioTrack
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFile:
            return "Unsupported media format. Supported: MP3, M4A, WAV, AIFF, FLAC, OGG, MP4, MOV."
        case .noAudioTrack:
            return "The selected file does not contain an audio track."
        case .exportFailed(let msg):
            return "Failed to extract audio from file: \(msg)"
        }
    }
}

public struct AudioImporter: Sendable {
    public static let supportedExtensions: Set<String> = [
        "wav", "m4a", "mp3", "aiff", "aif", "flac", "ogg", "oga", "caf", "mp4", "mov", "mkv", "webm"
    ]

    public static let videoExtensions: Set<String> = ["mp4", "mov", "mkv", "webm"]

    public init() {}

    /// Prepares an imported audio or video file for studio processing by copying audio directly
    /// or extracting the audio track from video files into a local `.m4a` file.
    public func prepareAudio(from sourceURL: URL, workingDirectory: URL) async throws -> URL {
        let ext = sourceURL.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else {
            throw AudioImportError.unsupportedFile
        }

        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let timestamp = UUID().uuidString

        if Self.videoExtensions.contains(ext) {
            let extractedURL = workingDirectory.appendingPathComponent("\(baseName)_\(timestamp)_audio.m4a")
            return try await extractAudioTrack(from: sourceURL, to: extractedURL)
        } else {
            let copiedURL = workingDirectory.appendingPathComponent("\(baseName)_\(timestamp).\(ext)")
            if FileManager.default.fileExists(atPath: copiedURL.path) {
                try FileManager.default.removeItem(at: copiedURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: copiedURL)
            return copiedURL
        }
    }

    private func extractAudioTrack(from videoURL: URL, to destinationURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw AudioImportError.noAudioTrack
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioImportError.exportFailed("Could not initialize AVAssetExportSession.")
        }
        session.outputURL = destinationURL
        session.outputFileType = .m4a

        await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        guard session.status == .completed else {
            throw AudioImportError.exportFailed(session.error?.localizedDescription ?? "Export status \(session.status.rawValue)")
        }
        return destinationURL
    }
}

public struct AudioChunker: Sendable {
    public static let elevenLabsMaxDurationSeconds: Double = 300.0
    public static let safeChunkDurationSeconds: Double = 290.0
    public static let elevenLabsMaxFileBytes: Int64 = 50 * 1024 * 1024

    public init() {}

    /// Returns a human-readable notice if an audio file exceeds ElevenLabs' 5-minute / 50 MB single-request limit.
    public func cloudLimitWarning(for url: URL, durationSeconds: Double) -> String? {
        var issues: [String] = []
        if durationSeconds > Self.elevenLabsMaxDurationSeconds {
            let chunks = Int(ceil(durationSeconds / Self.safeChunkDurationSeconds))
            issues.append(String(format: "Duration (%.0fs) exceeds 5 min — will auto-split into %d cloud chunks", durationSeconds, chunks))
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let bytes = attrs[.size] as? Int64,
           bytes > Self.elevenLabsMaxFileBytes {
            let mb = Double(bytes) / (1024.0 * 1024.0)
            issues.append(String(format: "Size (%.1f MB) exceeds 50 MB cap", mb))
        }
        return issues.isEmpty ? nil : issues.joined(separator: "; ")
    }

    /// Splits an audio file into WAV chunks no longer than `maxChunkSeconds` (default 290s for ElevenLabs V2).
    public func splitIntoChunks(
        sourceURL: URL,
        maxChunkSeconds: Double = AudioChunker.safeChunkDurationSeconds,
        workingDirectory: URL
    ) async throws -> [URL] {
        try await Task.detached(priority: .userInitiated) {
            let sourceFile = try AVAudioFile(forReading: sourceURL)
            let format = sourceFile.processingFormat
            let sampleRate = format.sampleRate
            guard sampleRate > 0, sourceFile.length > 0 else { return [sourceURL] }

            let totalSeconds = Double(sourceFile.length) / sampleRate
            if totalSeconds <= maxChunkSeconds {
                return [sourceURL]
            }

            try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
            let framesPerChunk = AVAudioFramePosition(sampleRate * maxChunkSeconds)
            let bufferCapacity: AVAudioFrameCount = 8192
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bufferCapacity) else {
                return [sourceURL]
            }

            let pcmSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]

            var chunkURLs: [URL] = []
            var chunkIndex = 0

            while sourceFile.framePosition < sourceFile.length {
                let chunkURL = workingDirectory.appendingPathComponent("chunk_\(chunkIndex)_\(UUID().uuidString).wav")
                var chunkFile: AVAudioFile? = try AVAudioFile(
                    forWriting: chunkURL,
                    settings: pcmSettings,
                    commonFormat: format.commonFormat,
                    interleaved: format.isInterleaved
                )

                var framesWritten: AVAudioFramePosition = 0
                while framesWritten < framesPerChunk && sourceFile.framePosition < sourceFile.length {
                    let remainingInChunk = framesPerChunk - framesWritten
                    let remainingInFile = sourceFile.length - sourceFile.framePosition
                    let toRead = AVAudioFrameCount(min(AVAudioFramePosition(bufferCapacity), min(remainingInChunk, remainingInFile)))
                    guard toRead > 0 else { break }

                    try sourceFile.read(into: buffer, frameCount: toRead)
                    if buffer.frameLength > 0 {
                        try chunkFile?.write(from: buffer)
                        framesWritten += AVAudioFramePosition(buffer.frameLength)
                    } else {
                        break
                    }
                }

                chunkFile = nil
                chunkURLs.append(chunkURL)
                chunkIndex += 1
            }

            return chunkURLs
        }.value
    }

    /// Concatenates multiple audio files sequentially into a single `.m4a` file.
    public func concatenateAudioFiles(_ urls: [URL], to destinationURL: URL) async throws -> URL {
        guard !urls.isEmpty else { throw AudioImportError.noAudioTrack }
        if urls.count == 1 {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: urls[0], to: destinationURL)
            return destinationURL
        }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw AudioImportError.exportFailed("Could not create composition audio track.")
        }

        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            let duration = try await asset.load(.duration)
            if let sourceTrack = tracks.first {
                try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceTrack, at: cursor)
                cursor = CMTimeAdd(cursor, duration)
            }
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioImportError.exportFailed("Could not initialize AVAssetExportSession for concatenation.")
        }
        session.outputURL = destinationURL
        session.outputFileType = .m4a

        await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        guard session.status == .completed else {
            throw AudioImportError.exportFailed(session.error?.localizedDescription ?? "Concatenation failed")
        }
        return destinationURL
    }
}
