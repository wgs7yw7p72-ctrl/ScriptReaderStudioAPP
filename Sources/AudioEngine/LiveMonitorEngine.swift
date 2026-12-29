import Foundation
@preconcurrency import AVFoundation
import CoreModels

public enum LiveMonitorError: LocalizedError, Sendable {
    case alreadyRunning
    case invalidInputFormat

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Live headphone monitoring is already active."
        case .invalidInputFormat:
            return "No active microphone input format detected for live monitoring."
        }
    }
}

/// Low-latency real-time headphone monitor routing mic input through StudioDSPChain nodes (WP-2D).
/// Kept completely isolated from @MainActor to satisfy Swift 6 real-time audio threading rules.
public final class LiveMonitorEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?
    private var timePitch: AVAudioUnitTimePitch?
    private var presetEQ: AVAudioUnitEQ?
    private var userEQ: AVAudioUnitEQ?
    private var dynamics: AVAudioUnitEffect?
    private var distortion: AVAudioUnitDistortion?
    private var reverb: AVAudioUnitReverb?

    public init() {}

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return engine?.isRunning ?? false
    }

    public func start(
        inputUID: String = "",
        voice: VoiceProfile,
        params: VoiceChangerParameters,
        onLevelUpdate: @escaping @Sendable (Float) -> Void,
        onRouteInterrupted: (@Sendable () -> Void)? = nil
    ) throws {
        lock.lock()
        defer { lock.unlock() }

        guard engine == nil else { throw LiveMonitorError.alreadyRunning }

        let newEngine = AVAudioEngine()
        let inputNode = newEngine.inputNode
        try AudioRecorder.selectInput(inputUID, on: inputNode)
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw LiveMonitorError.invalidInputFormat
        }

        // Convert any hardware mic layout (1ch mono, multi-channel USB, etc.) to stereo standard PCM
        // at the engine's sample rate so AVAudioUnitReverb / Distortion never throw format exceptions.
        let outputRate = newEngine.outputNode.outputFormat(forBus: 0).sampleRate
        let dspSampleRate = outputRate > 0 ? outputRate : inputFormat.sampleRate
        guard let stereoFormat = AVAudioFormat(standardFormatWithSampleRate: dspSampleRate, channels: 2) else {
            throw LiveMonitorError.invalidInputFormat
        }

        let inputMixer = AVAudioMixerNode()
        let tp = AVAudioUnitTimePitch()
        let pEQ = AVAudioUnitEQ(numberOfBands: 6)
        let uEQ = AVAudioUnitEQ(numberOfBands: 6)
        let dyn = StudioDSPChain.makeDynamicsProcessor()
        let dist = AVAudioUnitDistortion()
        let rev = AVAudioUnitReverb()

        newEngine.attach(inputMixer)
        newEngine.attach(tp)
        newEngine.attach(pEQ)
        newEngine.attach(uEQ)
        newEngine.attach(dyn)
        newEngine.attach(dist)
        newEngine.attach(rev)

        let mixer = newEngine.mainMixerNode
        newEngine.connect(inputNode, to: inputMixer, format: inputFormat)
        newEngine.connect(inputMixer, to: tp, format: stereoFormat)
        newEngine.connect(tp, to: pEQ, format: stereoFormat)
        newEngine.connect(pEQ, to: uEQ, format: stereoFormat)
        newEngine.connect(uEQ, to: dyn, format: stereoFormat)
        newEngine.connect(dyn, to: dist, format: stereoFormat)
        newEngine.connect(dist, to: rev, format: stereoFormat)
        newEngine.connect(rev, to: mixer, format: stereoFormat)
        newEngine.connect(mixer, to: newEngine.outputNode, format: nil)

        // Configure AudioUnit presets and parameters AFTER attach + connect
        StudioDSPChain.configureNodes(
            preset: voice.localPreset ?? .studioNarrator,
            params: params,
            isolationOnly: false,
            liveRealtime: true,
            timePitch: tp,
            eq: pEQ,
            userEQ: uEQ,
            dynamics: dyn,
            distortion: dist,
            reverb: rev
        )

        // Lightweight level meter tap on the post-DSP mixer output
        let mixerFormat = mixer.outputFormat(forBus: 0)
        if mixerFormat.sampleRate > 0 && mixerFormat.channelCount > 0 {
            mixer.installTap(onBus: 0, bufferSize: 1024, format: mixerFormat) { buffer, _ in
                let rms = Self.computeRMS(buffer: buffer)
                onLevelUpdate(rms)
            }
        }

        // Safely stop monitoring on hardware route changes (e.g., unplugging headphones)
        // to avoid both CoreAudio graph crashes and sudden speaker feedback loops.
        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: newEngine,
            queue: nil
        ) { [weak self] _ in
            self?.stop()
            onRouteInterrupted?()
        }

        newEngine.prepare()
        do {
            try newEngine.start()
        } catch {
            NotificationCenter.default.removeObserver(observer)
            mixer.removeTap(onBus: 0)
            throw error
        }

        self.engine = newEngine
        self.configObserver = observer
        self.timePitch = tp
        self.presetEQ = pEQ
        self.userEQ = uEQ
        self.dynamics = dyn
        self.distortion = dist
        self.reverb = rev
    }

    public func update(voice: VoiceProfile, params: VoiceChangerParameters) {
        lock.lock()
        defer { lock.unlock() }

        guard let tp = timePitch,
              let pEQ = presetEQ,
              let uEQ = userEQ,
              let dyn = dynamics,
              let dist = distortion,
              let rev = reverb else { return }

        StudioDSPChain.configureNodes(
            preset: voice.localPreset ?? .studioNarrator,
            params: params,
            isolationOnly: false,
            liveRealtime: true,
            timePitch: tp,
            eq: pEQ,
            userEQ: uEQ,
            dynamics: dyn,
            distortion: dist,
            reverb: rev
        )
    }

    public func stop() {
        lock.lock()
        let activeEngine = engine
        let observer = configObserver
        engine = nil
        configObserver = nil
        timePitch = nil
        presetEQ = nil
        userEQ = nil
        dynamics = nil
        distortion = nil
        reverb = nil
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if let activeEngine {
            activeEngine.mainMixerNode.removeTap(onBus: 0)
            activeEngine.stop()
        }
    }

    deinit {
        stop()
    }

    private static func computeRMS(buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count {
            let s = channelData[i]
            sum += s * s
        }
        return min(1.0, sqrt(sum / Float(count)) * 3.5)
    }
}
