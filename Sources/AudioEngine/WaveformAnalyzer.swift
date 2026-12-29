import Foundation
@preconcurrency import AVFoundation
import Accelerate
import CoreModels

public struct LoudnessMetrics: Equatable, Sendable {
    public let peakDBFS: Double
    public let rmsDBFS: Double

    public init(peakDBFS: Double, rmsDBFS: Double) {
        self.peakDBFS = peakDBFS
        self.rmsDBFS = rmsDBFS
    }

    public var formattedSummary: String {
        String(format: "Peak %.1f dB · RMS %.1f dB", peakDBFS, rmsDBFS)
    }
}

public struct WaveformAnalyzer: WaveformAnalyzing {
    public init() {}

    public func peaks(from url: URL, targetSampleCount: Int = 180) async throws -> [Float] {
        try await Task.detached(priority: .userInitiated) {
            let file = try AVAudioFile(forReading: url)
            let totalFrames = Int(file.length)
            guard totalFrames > 0, targetSampleCount > 0 else { return [] }

            let framesPerBin = max(1, totalFrames / targetSampleCount)
            let chunkCapacity: AVAudioFrameCount = 8192
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkCapacity) else {
                return []
            }

            var result: [Float] = []
            result.reserveCapacity(targetSampleCount)

            var currentBinPeak: Float = 0
            var framesInCurrentBin = 0

            while file.framePosition < file.length {
                try file.read(into: buffer)
                guard buffer.frameLength > 0, let channelData = buffer.floatChannelData?[0] else { break }

                var offset = 0
                let count = Int(buffer.frameLength)
                while offset < count {
                    let needed = framesPerBin - framesInCurrentBin
                    let take = min(needed, count - offset)

                    var sliceMax: Float = 0
                    vDSP_maxmgv(channelData.advanced(by: offset), 1, &sliceMax, vDSP_Length(take))
                    if sliceMax > currentBinPeak {
                        currentBinPeak = sliceMax
                    }

                    offset += take
                    framesInCurrentBin += take

                    if framesInCurrentBin >= framesPerBin {
                        result.append(min(1.0, currentBinPeak))
                        currentBinPeak = 0
                        framesInCurrentBin = 0
                    }
                }
            }

            if framesInCurrentBin > 0 {
                result.append(min(1.0, currentBinPeak))
            }

            return result
        }.value
    }

    public func durationSeconds(of url: URL) async throws -> Double {
        try await Task.detached(priority: .userInitiated) {
            let file = try AVAudioFile(forReading: url)
            guard file.processingFormat.sampleRate > 0 else { return 0 }
            return Double(file.length) / file.processingFormat.sampleRate
        }.value
    }

    public func loudnessMetrics(of url: URL) async throws -> LoudnessMetrics {
        try await Task.detached(priority: .userInitiated) {
            let file = try AVAudioFile(forReading: url)
            guard file.length > 0 else {
                return LoudnessMetrics(peakDBFS: -96.0, rmsDBFS: -96.0)
            }
            let chunkCapacity: AVAudioFrameCount = 8192
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkCapacity) else {
                return LoudnessMetrics(peakDBFS: -96.0, rmsDBFS: -96.0)
            }

            var globalPeak: Float = 0
            var sumSquares: Double = 0
            var totalSamples: Int = 0

            while file.framePosition < file.length {
                try file.read(into: buffer)
                guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
                let count = Int(buffer.frameLength)
                for channel in 0..<Int(buffer.format.channelCount) {
                    var peak: Float = 0
                    vDSP_maxmgv(data[channel], 1, &peak, vDSP_Length(count))
                    globalPeak = max(globalPeak, peak)
                    var mean: Float = 0
                    vDSP_measqv(data[channel], 1, &mean, vDSP_Length(count))
                    sumSquares += Double(mean) * Double(count)
                    totalSamples += count
                }
            }

            let rms = totalSamples > 0 ? sqrt(sumSquares / Double(totalSamples)) : 0
            let peakDB = globalPeak > 1e-6 ? 20.0 * log10(Double(globalPeak)) : -96.0
            let rmsDB = rms > 1e-6 ? 20.0 * log10(rms) : -96.0
            return LoudnessMetrics(peakDBFS: peakDB, rmsDBFS: rmsDB)
        }.value
    }
}
