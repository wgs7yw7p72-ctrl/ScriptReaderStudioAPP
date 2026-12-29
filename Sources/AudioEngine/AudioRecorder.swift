import Foundation
import CoreAudio
import AudioToolbox
@preconcurrency import AVFoundation

public enum AudioRecorderError: LocalizedError, Sendable {
    case permissionDenied
    case invalidInputFormat
    case alreadyRecording
    case notRecording

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone permission was denied. Enable Microphone access in System Settings -> Privacy & Security."
        case .invalidInputFormat:
            return "No active microphone input format detected."
        case .alreadyRecording:
            return "Recording is already in progress."
        case .notRecording:
            return "No recording is currently active."
        }
    }
}

/// Thread-safe, non-MainActor microphone recorder using AVAudioEngine.
/// Keeps `installTap` completely isolated from @MainActor to prevent Swift 6 executor crashes.
public final class AudioRecorder: @unchecked Sendable {
    private let stateLock = NSLock()
    private let writerQueue = DispatchQueue(label: "org.ash.scriptreader.recorder.writer")
    private var engine: AVAudioEngine?
    private var outputFile: AVAudioFile?
    private var outputURL: URL?
    private var isAcceptingBuffers = false

    public init() {}

    public static func requestMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { cont in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    cont.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    public static func selectInput(_ uid: String, on node: AVAudioInputNode) throws {
        guard !uid.isEmpty else { return }
        guard let unit = node.audioUnit else { throw AudioRecorderError.invalidInputFormat }
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let result = withUnsafePointer(to: uid as CFString) { pointer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), pointer, &size, &device)
        }
        guard result == noErr, device != kAudioObjectUnknown,
              AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                   &device, size) == noErr else { throw AudioRecorderError.invalidInputFormat }
    }

    public func startRecording(
        inputUID: String = "",
        clipped: @escaping @Sendable () -> Void = {},
        to destinationURL: URL,
        onLevelUpdate: @escaping @Sendable (Float) -> Void
    ) throws {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard engine == nil else { throw AudioRecorderError.alreadyRecording }

        let newEngine = AVAudioEngine()
        let inputNode = newEngine.inputNode
        try Self.selectInput(inputUID, on: inputNode)
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.invalidInputFormat
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        let wavSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: inputFormat.sampleRate,
            AVNumberOfChannelsKey: inputFormat.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let file = try AVAudioFile(
            forWriting: destinationURL,
            settings: wavSettings,
            commonFormat: inputFormat.commonFormat,
            interleaved: inputFormat.isInterleaved
        )

        self.engine = newEngine
        self.outputFile = file
        self.outputURL = destinationURL
        self.isAcceptingBuffers = true

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let rms = Self.computeRMS(buffer: buffer)
            if let channels = buffer.floatChannelData {
                for channel in 0..<Int(buffer.format.channelCount) {
                    let samples = UnsafeBufferPointer(start: channels[channel], count: Int(buffer.frameLength))
                    if samples.contains(where: { abs($0) >= 0.999 }) { clipped(); break }
                }
            }
            onLevelUpdate(rms)

            // Copy buffer before dispatching off the real-time audio thread
            guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
                return
            }
            copy.frameLength = buffer.frameLength
            if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
                for ch in 0..<Int(buffer.format.channelCount) {
                    memcpy(dst[ch], src[ch], Int(buffer.frameLength) * MemoryLayout<Float>.size)
                }
            }

            self.writerQueue.async {
                self.stateLock.lock()
                let accepting = self.isAcceptingBuffers
                let targetFile = self.outputFile
                self.stateLock.unlock()

                guard accepting, let targetFile else { return }
                try? targetFile.write(from: copy)
            }
        }

        newEngine.prepare()
        try newEngine.start()
    }

    public func stopRecording() throws -> URL {
        stateLock.lock()
        guard let activeEngine = engine, let url = outputURL else {
            stateLock.unlock()
            throw AudioRecorderError.notRecording
        }
        isAcceptingBuffers = false
        stateLock.unlock()

        activeEngine.inputNode.removeTap(onBus: 0)
        activeEngine.stop()

        // Drain pending disk writes before closing AVAudioFile
        writerQueue.sync {
            stateLock.lock()
            self.outputFile = nil
            self.engine = nil
            self.outputURL = nil
            stateLock.unlock()
        }

        return url
    }

    private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(count))
        return min(1.0, rms * 3.5)
    }
}
