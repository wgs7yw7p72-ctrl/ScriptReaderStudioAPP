import Foundation
@preconcurrency import AVFoundation
import AudioToolbox
import CoreModels

public enum StudioDSPError: LocalizedError, Sendable {
    case invalidInputFormat
    case renderFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInputFormat:
            return "Could not read a valid PCM audio format from the input file."
        case .renderFailed(let message):
            return "Offline DSP render failed: \(message)"
        }
    }
}

public final class StudioDSPChain: VoiceTransforming, @unchecked Sendable {
    public init() {}

    public func transform(
        inputURL: URL,
        voice: VoiceProfile,
        params: VoiceChangerParameters,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let preset = voice.localPreset ?? .studioNarrator
        return try await Task.detached(priority: .userInitiated) {
            try self.renderOffline(
                inputURL: inputURL,
                preset: preset,
                params: params,
                isolationOnly: false,
                outputURL: outputURL,
                onProgress: onProgress
            )
        }.value
    }

    /// 100% Local Offline Voice Isolator: strips rumble/hiss, cuts room boxiness,
    /// boosts speech intelligibility, and applies downward expansion noise gating.
    public func isolateVoice(
        inputURL: URL,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let params = VoiceChangerParameters(
            mode: .speech,
            stability: 0.7,
            clarityPresence: 0.85,
            styleIntensity: 0.0,
            timbreTilt: 0.1,
            pitchShiftSemitones: 0.0,
            rateMultiplier: 1.0,
            speakerBoost: true,
            removeBackgroundNoise: true,
            customEQ: .flat
        )
        return try await Task.detached(priority: .userInitiated) {
            try self.renderOffline(
                inputURL: inputURL,
                preset: .conversationalClean,
                params: params,
                isolationOnly: true,
                outputURL: outputURL,
                onProgress: onProgress
            )
        }.value
    }

    /// Dedicated TTS De-Robotizer & Vocal Warmth Mastering for Script Reader narrations.
    /// Shapes synthetic speech with chest warmth, boxy mid-cuts, metallic formant taming,
    /// sibilance de-essing, subtle natural room ambience, and broadcast dynamics.
    public func applyStudioMastering(
        inputURL: URL,
        outputURL: URL,
        profile: TTSMasteringProfile = .naturalWarmth
    ) throws -> URL {
        switch profile {
        case .raw:
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }
            try FileManager.default.copyItem(at: inputURL, to: outputURL)
            return outputURL

        case .naturalWarmth:
            // Kills synthetic TTS harshness (3.8 kHz metallic + 6.8 kHz sibilance),
            // adds human chest proximity (155 Hz) and subtle 5% natural room space.
            let eq = CustomEQBands(
                isEnabled: true,
                band95Hz: 1.5,
                band180Hz: 2.8,
                band320Hz: -2.0,
                band2800Hz: -1.8,
                band5500Hz: -3.0,
                band8500Hz: 0.8
            )
            let params = VoiceChangerParameters(
                mode: .speech,
                stability: 0.65,
                clarityPresence: 0.42,
                styleIntensity: 0.25,
                timbreTilt: -0.22,
                pitchShiftSemitones: 0.0,
                rateMultiplier: 1.0,
                speakerBoost: true,
                removeBackgroundNoise: false,
                customEQ: eq
            )
            return try renderOffline(
                inputURL: inputURL,
                preset: .warmAudiobook,
                params: params,
                isolationOnly: false,
                outputURL: outputURL,
                onProgress: { _ in }
            )

        case .broadcastRich:
            // Rich announcer warmth with controlled de-essed highs and steady dynamics
            let eq = CustomEQBands(
                isEnabled: true,
                band95Hz: 2.5,
                band180Hz: 3.5,
                band320Hz: -2.4,
                band2800Hz: -1.2,
                band5500Hz: -2.8,
                band8500Hz: 0.5
            )
            let params = VoiceChangerParameters(
                mode: .speech,
                stability: 0.78,
                clarityPresence: 0.48,
                styleIntensity: 0.20,
                timbreTilt: -0.32,
                pitchShiftSemitones: -0.35,
                rateMultiplier: 1.0,
                speakerBoost: true,
                removeBackgroundNoise: false,
                customEQ: eq
            )
            return try renderOffline(
                inputURL: inputURL,
                preset: .deepBroadcast,
                params: params,
                isolationOnly: false,
                outputURL: outputURL,
                onProgress: { _ in }
            )

        case .podcastCrisp:
            // Clean, articulate training & podcast presence with sibilance control
            let eq = CustomEQBands(
                isEnabled: true,
                band95Hz: 0.5,
                band180Hz: 1.6,
                band320Hz: -1.8,
                band2800Hz: 0.8,
                band5500Hz: -2.4,
                band8500Hz: 1.2
            )
            let params = VoiceChangerParameters(
                mode: .speech,
                stability: 0.70,
                clarityPresence: 0.58,
                styleIntensity: 0.14,
                timbreTilt: -0.05,
                pitchShiftSemitones: 0.0,
                rateMultiplier: 1.0,
                speakerBoost: true,
                removeBackgroundNoise: true,
                customEQ: eq
            )
            return try renderOffline(
                inputURL: inputURL,
                preset: .conversationalClean,
                params: params,
                isolationOnly: false,
                outputURL: outputURL,
                onProgress: { _ in }
            )
        }
    }

    private func renderOffline(
        inputURL: URL,
        preset: LocalDSPPreset,
        params: VoiceChangerParameters,
        isolationOnly: Bool,
        outputURL: URL,
        onProgress: @Sendable (Double) -> Void
    ) throws -> URL {
        let sourceFile = try AVAudioFile(forReading: inputURL)
        let sourceFormat = sourceFile.processingFormat
        guard sourceFormat.sampleRate > 0, sourceFormat.channelCount > 0 else {
            throw StudioDSPError.invalidInputFormat
        }

        // Always run the DSP chain in standard 2-channel stereo float PCM so mono mic recordings
        // never trigger NSException format mismatches on AVAudioUnitReverb / AVAudioUnitDistortion.
        guard let stereoFormat = AVAudioFormat(
            standardFormatWithSampleRate: sourceFormat.sampleRate,
            channels: 2
        ) else {
            throw StudioDSPError.invalidInputFormat
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let inputMixer = AVAudioMixerNode()
        let timePitch = AVAudioUnitTimePitch()
        let eq = AVAudioUnitEQ(numberOfBands: 6)
        let userEQ = AVAudioUnitEQ(numberOfBands: 6)
        let dynamics = Self.makeDynamicsProcessor()
        let distortion = AVAudioUnitDistortion()
        let reverb = AVAudioUnitReverb()

        engine.attach(player)
        engine.attach(inputMixer)
        engine.attach(timePitch)
        engine.attach(eq)
        engine.attach(userEQ)
        engine.attach(dynamics)
        engine.attach(distortion)
        engine.attach(reverb)

        let mixer = engine.mainMixerNode

        // inputMixer cleanly upmixes 1-channel mono or multi-channel sources into stereoFormat
        engine.connect(player, to: inputMixer, format: sourceFormat)
        engine.connect(inputMixer, to: timePitch, format: stereoFormat)
        engine.connect(timePitch, to: eq, format: stereoFormat)
        engine.connect(eq, to: userEQ, format: stereoFormat)
        engine.connect(userEQ, to: dynamics, format: stereoFormat)
        engine.connect(dynamics, to: distortion, format: stereoFormat)
        engine.connect(distortion, to: reverb, format: stereoFormat)
        engine.connect(reverb, to: mixer, format: stereoFormat)
        engine.connect(mixer, to: engine.outputNode, format: stereoFormat)

        let maxFrames: AVAudioFrameCount = 4096
        try engine.enableManualRenderingMode(.offline, format: stereoFormat, maximumFrameCount: maxFrames)

        // Configure AudioUnit presets and parameters AFTER attach + connect so all AUs are initialized
        Self.configureNodes(
            preset: preset,
            params: params,
            isolationOnly: isolationOnly,
            liveRealtime: false,
            timePitch: timePitch,
            eq: eq,
            userEQ: userEQ,
            dynamics: dynamics,
            distortion: distortion,
            reverb: reverb
        )

        player.scheduleFile(sourceFile, at: nil)
        engine.prepare()
        try engine.start()
        player.play()

        let effectiveRate = max(0.25, Double(timePitch.rate))
        let tailSeconds = reverb.wetDryMix > 1.0 ? 0.35 : 0.05
        let tailFrames = AVAudioFramePosition(stereoFormat.sampleRate * tailSeconds)
        let expectedFrames = AVAudioFramePosition(Double(sourceFile.length) / effectiveRate) + tailFrames

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let renderFormat = engine.manualRenderingFormat
        let pcmSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: renderFormat.sampleRate,
            AVNumberOfChannelsKey: renderFormat.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        var outputFile: AVAudioFile? = try AVAudioFile(
            forWriting: outputURL,
            settings: pcmSettings,
            commonFormat: renderFormat.commonFormat,
            interleaved: renderFormat.isInterleaved
        )

        guard let renderBuffer = AVAudioPCMBuffer(
            pcmFormat: renderFormat,
            frameCapacity: engine.manualRenderingMaximumFrameCount
        ) else {
            throw StudioDSPError.renderFailed("Could not allocate PCM render buffer.")
        }

        while engine.manualRenderingSampleTime < expectedFrames {
            try Task.checkCancellation()
            let remaining = expectedFrames - engine.manualRenderingSampleTime
            let framesToRender = min(AVAudioFrameCount(remaining), renderBuffer.frameCapacity)
            let status = try engine.renderOffline(framesToRender, to: renderBuffer)

            switch status {
            case .success:
                try outputFile?.write(from: renderBuffer)
                let progress = min(1.0, Double(engine.manualRenderingSampleTime) / Double(max(1, expectedFrames)))
                onProgress(progress)
            case .insufficientDataFromInputNode:
                break
            case .cannotDoInCurrentContext:
                continue
            case .error:
                throw StudioDSPError.renderFailed("AVAudioEngine returned .error during renderOffline.")
            @unknown default:
                throw StudioDSPError.renderFailed("Unknown manual rendering status.")
            }
        }

        player.stop()
        engine.stop()
        outputFile = nil
        onProgress(1.0)
        return outputURL
    }

    internal static func makeDynamicsProcessor() -> AVAudioUnitEffect {
        let desc = AudioComponentDescription(
            componentType: kAudioUnitType_Effect,
            componentSubType: kAudioUnitSubType_DynamicsProcessor,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        return AVAudioUnitEffect(audioComponentDescription: desc)
    }

    internal static func configureNodes(
        preset: LocalDSPPreset,
        params: VoiceChangerParameters,
        isolationOnly: Bool,
        liveRealtime: Bool,
        timePitch: AVAudioUnitTimePitch,
        eq: AVAudioUnitEQ,
        userEQ: AVAudioUnitEQ,
        dynamics: AVAudioUnitEffect,
        distortion: AVAudioUnitDistortion,
        reverb: AVAudioUnitReverb
    ) {
        let totalSemitones = isolationOnly ? 0.0 : (preset.defaultPitchSemitones + params.pitchShiftSemitones)
        let clampedCents = max(-2400.0, min(2400.0, totalSemitones * 100.0))
        timePitch.pitch = Float(clampedCents)
        timePitch.rate = (isolationOnly || liveRealtime) ? 1.0 : Float(max(0.5, min(2.0, params.rateMultiplier)))
        timePitch.overlap = params.mode == .expressive ? 20.0 : 8.0

        // 6-band Preset EQ: HPF, Low-shelf/body, Low-mid mud, Presence, High-shelf/air, Optional LPF
        let b0 = eq.bands[0]
        let b1 = eq.bands[1]
        let b2 = eq.bands[2]
        let b3 = eq.bands[3]
        let b4 = eq.bands[4]
        let b5 = eq.bands[5]

        b0.filterType = .highPass
        b0.frequency = (params.removeBackgroundNoise || isolationOnly) ? 95.0 : 50.0
        b0.bypass = !(params.removeBackgroundNoise || isolationOnly)

        b1.filterType = .lowShelf
        b2.filterType = .parametric
        b3.filterType = .parametric
        b4.filterType = .highShelf
        b5.filterType = .lowPass
        b5.frequency = 12000.0
        b5.bypass = !isolationOnly

        let presenceBoost = Float((params.clarityPresence - 0.5) * 5.0)
        let tiltLow = Float(-params.timbreTilt * 4.5)
        let tiltHigh = Float(params.timbreTilt * 4.5)
        let styleFactor = Float(params.styleIntensity)

        distortion.bypass = true
        reverb.loadFactoryPreset(.smallRoom)
        reverb.wetDryMix = 0

        var threshold: Float = -18.0
        var headRoom: Float = 6.0
        var overallGain: Float = params.speakerBoost ? 2.5 : 0.5
        var expansionRatio: Float = (params.removeBackgroundNoise || isolationOnly) ? 3.0 : 1.0
        var expansionThreshold: Float = isolationOnly ? -34.0 : -40.0

        if isolationOnly {
            b0.frequency = 105.0; b0.bypass = false
            b1.frequency = 180; b1.gain = -1.5; b1.bypass = false
            b2.frequency = 320; b2.bandwidth = 1.2; b2.gain = -3.0; b2.bypass = false
            b3.frequency = 3200; b3.bandwidth = 1.3; b3.gain = 3.5; b3.bypass = false
            b4.frequency = 8500; b4.gain = 1.0; b4.bypass = false
            b5.frequency = 11500; b5.bypass = false
            threshold = -20.0; headRoom = 5.0; overallGain = 2.5
            expansionRatio = 5.0; expansionThreshold = -34.0
        } else {
            switch preset {
            case .studioNarrator:
                b1.frequency = 140; b1.gain = 1.0 + tiltLow; b1.bypass = false
                b2.frequency = 260; b2.bandwidth = 1.0; b2.gain = -2.0; b2.bypass = false
                b3.frequency = 3200; b3.bandwidth = 1.2; b3.gain = 2.5 + presenceBoost; b3.bypass = false
                b4.frequency = 10000; b4.gain = 1.8 + tiltHigh; b4.bypass = false
                reverb.wetDryMix = 4.0 + styleFactor * 10.0

            case .deepBroadcast:
                b0.frequency = params.removeBackgroundNoise ? 65.0 : 40.0
                b1.frequency = 130; b1.gain = 4.0 + tiltLow; b1.bypass = false
                b2.frequency = 350; b2.bandwidth = 1.0; b2.gain = -2.5; b2.bypass = false
                b3.frequency = 2800; b3.bandwidth = 1.1; b3.gain = 2.5 + presenceBoost; b3.bypass = false
                b4.frequency = 6500; b4.gain = -1.2 + tiltHigh; b4.bypass = false
                threshold = -22.0; headRoom = 4.0; overallGain = params.speakerBoost ? 3.5 : 1.5
                reverb.wetDryMix = 3.0 + styleFactor * 8.0

            case .movieTrailer:
                b0.frequency = 55.0; b0.bypass = false
                b1.frequency = 110; b1.gain = 5.5 + tiltLow; b1.bypass = false
                b2.frequency = 300; b2.bandwidth = 1.1; b2.gain = -3.0; b2.bypass = false
                b3.frequency = 2600; b3.bandwidth = 1.2; b3.gain = 3.5 + presenceBoost; b3.bypass = false
                b4.frequency = 8000; b4.gain = 1.0 + tiltHigh; b4.bypass = false
                threshold = -25.0; headRoom = 3.5; overallGain = params.speakerBoost ? 4.5 : 2.0
                reverb.loadFactoryPreset(.largeHall)
                reverb.wetDryMix = 12.0 + styleFactor * 18.0

            case .warmAudiobook:
                b1.frequency = 160; b1.gain = 2.5 + tiltLow; b1.bypass = false
                b2.frequency = 400; b2.bandwidth = 1.0; b2.gain = -1.5; b2.bypass = false
                b3.frequency = 2900; b3.bandwidth = 1.2; b3.gain = 1.5 + presenceBoost; b3.bypass = false
                b4.frequency = 7500; b4.gain = -1.0 + tiltHigh; b4.bypass = false
                threshold = -17.0; headRoom = 7.0
                reverb.wetDryMix = 3.0 + styleFactor * 6.0

            case .brightCrisp:
                b0.frequency = 110.0; b0.bypass = false
                b1.frequency = 180; b1.gain = -2.0 + tiltLow; b1.bypass = false
                b2.frequency = 400; b2.bandwidth = 1.0; b2.gain = -1.0; b2.bypass = false
                b3.frequency = 4000; b3.bandwidth = 1.2; b3.gain = 3.5 + presenceBoost; b3.bypass = false
                b4.frequency = 9000; b4.gain = 3.5 + tiltHigh; b4.bypass = false
                threshold = -16.0; headRoom = 6.0
                reverb.wetDryMix = 4.0 + styleFactor * 8.0

            case .conversationalClean:
                b0.frequency = 90.0; b0.bypass = false
                b1.frequency = 150; b1.gain = tiltLow; b1.bypass = false
                b2.frequency = 300; b2.bandwidth = 1.0; b2.gain = -1.5; b2.bypass = false
                b3.frequency = 3100; b3.bandwidth = 1.2; b3.gain = 1.5 + presenceBoost; b3.bypass = false
                b4.frequency = 9500; b4.gain = 0.8 + tiltHigh; b4.bypass = false
                threshold = -16.0; headRoom = 7.0
                reverb.wetDryMix = styleFactor * 6.0

            case .whisperIntimate:
                b0.frequency = 120.0; b0.bypass = false
                b1.frequency = 200; b1.gain = -2.0 + tiltLow; b1.bypass = false
                b2.frequency = 300; b2.bandwidth = 1.0; b2.gain = -4.0; b2.bypass = false
                b3.frequency = 4500; b3.bandwidth = 1.4; b3.gain = 3.0 + presenceBoost; b3.bypass = false
                b4.frequency = 7500; b4.gain = 5.0 + tiltHigh; b4.bypass = false
                threshold = -28.0; headRoom = 4.0; overallGain = params.speakerBoost ? 5.0 : 2.5
                reverb.loadFactoryPreset(.mediumChamber)
                reverb.wetDryMix = 8.0 + styleFactor * 14.0

            case .deeperMaleShift:
                b0.frequency = 60.0; b0.bypass = false
                b1.frequency = 125; b1.gain = 4.5 + tiltLow; b1.bypass = false
                b2.frequency = 380; b2.bandwidth = 1.1; b2.gain = -2.0; b2.bypass = false
                b3.frequency = 2600; b3.bandwidth = 1.2; b3.gain = 2.0 + presenceBoost; b3.bypass = false
                b4.frequency = 7500; b4.gain = -1.5 + tiltHigh; b4.bypass = false
                threshold = -20.0; headRoom = 5.0
                reverb.wetDryMix = 4.0 + styleFactor * 10.0

            case .higherFemaleShift:
                b0.frequency = 135.0; b0.bypass = false
                b1.frequency = 200; b1.gain = -3.0 + tiltLow; b1.bypass = false
                b2.frequency = 450; b2.bandwidth = 1.0; b2.gain = -1.5; b2.bypass = false
                b3.frequency = 3800; b3.bandwidth = 1.3; b3.gain = 3.0 + presenceBoost; b3.bypass = false
                b4.frequency = 9500; b4.gain = 3.5 + tiltHigh; b4.bypass = false
                threshold = -18.0; headRoom = 6.0
                reverb.wetDryMix = 5.0 + styleFactor * 10.0

            case .animatedCharacter:
                b0.frequency = 150.0; b0.bypass = false
                b1.frequency = 220; b1.gain = -2.5 + tiltLow; b1.bypass = false
                b2.frequency = 500; b2.bandwidth = 1.0; b2.gain = -1.0; b2.bypass = false
                b3.frequency = 3500; b3.bandwidth = 1.2; b3.gain = 3.0 + presenceBoost; b3.bypass = false
                b4.frequency = 9000; b4.gain = 2.5 + tiltHigh; b4.bypass = false
                reverb.loadFactoryPreset(.mediumRoom)
                reverb.wetDryMix = 6.0 + styleFactor * 12.0

            case .deepVillain:
                b0.frequency = 50.0; b0.bypass = false
                b1.frequency = 100; b1.gain = 6.0 + tiltLow; b1.bypass = false
                b2.frequency = 280; b2.bandwidth = 1.0; b2.gain = -2.0; b2.bypass = false
                b3.frequency = 2200; b3.bandwidth = 1.1; b3.gain = 2.5 + presenceBoost; b3.bypass = false
                b4.frequency = 6000; b4.gain = -2.5 + tiltHigh; b4.bypass = false
                threshold = -24.0; headRoom = 4.0; overallGain = 3.5
                reverb.loadFactoryPreset(.cathedral)
                reverb.wetDryMix = 16.0 + styleFactor * 22.0

            case .radioTelephone:
                b0.frequency = 350.0; b0.bypass = false
                b1.frequency = 350; b1.filterType = .highPass; b1.bypass = false
                b2.frequency = 1400; b2.bandwidth = 1.0; b2.gain = 5.0; b2.bypass = false
                b3.frequency = 3200; b3.filterType = .lowPass; b3.bypass = false
                b4.frequency = 3200; b4.filterType = .lowPass; b4.bypass = false
                distortion.loadFactoryPreset(.speechRadioTower)
                distortion.wetDryMix = 15.0 + styleFactor * 25.0
                distortion.bypass = false
                threshold = -24.0; headRoom = 3.0; overallGain = 4.0
            }
        }

        // Configure dedicated 6-band User Visual EQ drawer (WP-2C)
        let customEQ = params.customEQ
        let userBypass = isolationOnly || !customEQ.isEnabled
        userEQ.bypass = userBypass
        let freqs: [Float] = [95, 180, 320, 2800, 5500, 8500]
        let gains = customEQ.gainsArray
        for i in 0..<6 {
            let band = userEQ.bands[i]
            band.frequency = freqs[i]
            band.bandwidth = 1.1
            if i == 0 {
                band.filterType = .lowShelf
            } else if i == 5 {
                band.filterType = .highShelf
            } else {
                band.filterType = .parametric
            }
            band.gain = Float(max(-12.0, min(12.0, gains[i])))
            band.bypass = userBypass
        }

        let stabilityAdjust = Float((params.stability - 0.5) * 4.0)
        threshold = max(-40.0, min(0.0, threshold - stabilityAdjust))

        AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_Threshold, kAudioUnitScope_Global, 0, threshold, 0)
        AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_HeadRoom, kAudioUnitScope_Global, 0, headRoom, 0)
        AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_OverallGain, kAudioUnitScope_Global, 0, overallGain, 0)
        AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_ExpansionRatio, kAudioUnitScope_Global, 0, expansionRatio, 0)
        AudioUnitSetParameter(dynamics.audioUnit, kDynamicsProcessorParam_ExpansionThreshold, kAudioUnitScope_Global, 0, expansionThreshold, 0)
    }
}
