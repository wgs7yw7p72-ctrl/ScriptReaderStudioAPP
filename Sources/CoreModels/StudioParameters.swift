import Foundation

public enum ExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case m4a = "m4a"
    case wav = "wav"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .wav: return "WAV (PCM)"
        }
    }
}

public enum LoudnessTarget: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case podcast16 = "-16 LUFS"
    case video14 = "-14 LUFS"

    public var id: String { rawValue }

    public var targetLUFS: Double? {
        switch self {
        case .off: return nil
        case .podcast16: return -16.0
        case .video14: return -14.0
        }
    }

    public var label: String {
        switch self {
        case .off: return "Norm: Off"
        case .podcast16: return "-16 LUFS (Training)"
        case .video14: return "-14 LUFS (Video)"
        }
    }
}

public enum TTSMasteringProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case naturalWarmth = "Natural Warmth"
    case broadcastRich = "Broadcast Rich"
    case podcastCrisp = "Podcast Crisp"
    case raw = "Raw (No Mastering)"

    public var id: String { rawValue }
}

public enum ScriptPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case presentationMatch = "Presentation Match"
    case warmNarrator = "Warm Narrator"
    case fastReview = "Fast Review"
    case calmTraining = "Calm Training"

    public var id: String { rawValue }

    public var parameters: SpeechParameters {
        switch self {
        case .presentationMatch:
            return SpeechParameters(rate: 0.49, pitchMultiplier: 0.96, sentencePauseMs: 420, paragraphPauseMs: 900, studioEQEnabled: true, masteringProfile: .naturalWarmth, naturalProsodyEnabled: true)
        case .warmNarrator:
            return SpeechParameters(rate: 0.46, pitchMultiplier: 0.93, sentencePauseMs: 500, paragraphPauseMs: 1100, studioEQEnabled: true, masteringProfile: .broadcastRich, naturalProsodyEnabled: true)
        case .fastReview:
            return SpeechParameters(rate: 0.56, pitchMultiplier: 1.0, sentencePauseMs: 250, paragraphPauseMs: 550, studioEQEnabled: true, masteringProfile: .podcastCrisp, naturalProsodyEnabled: true)
        case .calmTraining:
            return SpeechParameters(rate: 0.44, pitchMultiplier: 0.95, sentencePauseMs: 600, paragraphPauseMs: 1250, studioEQEnabled: true, masteringProfile: .naturalWarmth, naturalProsodyEnabled: true)
        }
    }
}

public struct SpeechParameters: Codable, Equatable, Hashable, Sendable {
    /// AVSpeechUtterance rate (0.30 ... 0.65; Apple default ~0.50)
    public var rate: Float
    /// AVSpeechUtterance pitchMultiplier (0.75 ... 1.35; default 1.0)
    public var pitchMultiplier: Float
    public var sentencePauseMs: Int
    public var paragraphPauseMs: Int
    public var studioEQEnabled: Bool
    public var masteringProfile: TTSMasteringProfile
    public var naturalProsodyEnabled: Bool
    public var usePronunciationRules: Bool

    public init(
        rate: Float = 0.49,
        pitchMultiplier: Float = 0.96,
        sentencePauseMs: Int = 420,
        paragraphPauseMs: Int = 900,
        studioEQEnabled: Bool = true,
        masteringProfile: TTSMasteringProfile = .naturalWarmth,
        naturalProsodyEnabled: Bool = true,
        usePronunciationRules: Bool = true
    ) {
        self.rate = rate
        self.pitchMultiplier = pitchMultiplier
        self.sentencePauseMs = sentencePauseMs
        self.paragraphPauseMs = paragraphPauseMs
        self.studioEQEnabled = studioEQEnabled
        self.masteringProfile = masteringProfile
        self.naturalProsodyEnabled = naturalProsodyEnabled
        self.usePronunciationRules = usePronunciationRules
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.rate = try c.decodeIfPresent(Float.self, forKey: .rate) ?? 0.49
        self.pitchMultiplier = try c.decodeIfPresent(Float.self, forKey: .pitchMultiplier) ?? 0.96
        self.sentencePauseMs = try c.decodeIfPresent(Int.self, forKey: .sentencePauseMs) ?? 420
        self.paragraphPauseMs = try c.decodeIfPresent(Int.self, forKey: .paragraphPauseMs) ?? 900
        self.studioEQEnabled = try c.decodeIfPresent(Bool.self, forKey: .studioEQEnabled) ?? true
        self.masteringProfile = try c.decodeIfPresent(TTSMasteringProfile.self, forKey: .masteringProfile) ?? .naturalWarmth
        self.naturalProsodyEnabled = try c.decodeIfPresent(Bool.self, forKey: .naturalProsodyEnabled) ?? true
        self.usePronunciationRules = try c.decodeIfPresent(Bool.self, forKey: .usePronunciationRules) ?? true
    }
}

public enum VoiceChangerMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case speech
    case expressive

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .speech: return "Speech"
        case .expressive: return "Expressive / Singing"
        }
    }
}

/// User-tunable 6-band visual EQ (-12 dB ... +12 dB per band), saved inside CustomVoicePreset.
public struct CustomEQBands: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool
    public var band95Hz: Double
    public var band180Hz: Double
    public var band320Hz: Double
    public var band2800Hz: Double
    public var band5500Hz: Double
    public var band8500Hz: Double

    public init(
        isEnabled: Bool = false,
        band95Hz: Double = 0.0,
        band180Hz: Double = 0.0,
        band320Hz: Double = 0.0,
        band2800Hz: Double = 0.0,
        band5500Hz: Double = 0.0,
        band8500Hz: Double = 0.0
    ) {
        self.isEnabled = isEnabled
        self.band95Hz = band95Hz
        self.band180Hz = band180Hz
        self.band320Hz = band320Hz
        self.band2800Hz = band2800Hz
        self.band5500Hz = band5500Hz
        self.band8500Hz = band8500Hz
    }

    public static let flat = CustomEQBands()

    public var gainsArray: [Double] {
        [band95Hz, band180Hz, band320Hz, band2800Hz, band5500Hz, band8500Hz]
    }
}

public struct VoiceChangerParameters: Codable, Equatable, Hashable, Sendable {
    public var mode: VoiceChangerMode
    /// Dynamics consistency / compression steadiness (0.0 ... 1.0)
    public var stability: Double
    /// Vocal presence & articulation clarity (0.0 ... 1.0)
    public var clarityPresence: Double
    /// Style / spatial reverb or comms character intensity (0.0 ... 1.0)
    public var styleIntensity: Double
    /// Complementary spectral tilt: -1.0 (warm/deep) ... +1.0 (bright/light)
    public var timbreTilt: Double
    /// Pitch shift fine-tune in semitones (-12.0 ... +12.0) added on top of preset base pitch
    public var pitchShiftSemitones: Double
    /// Time-stretch speed multiplier (0.75 ... 1.35)
    public var rateMultiplier: Double
    /// Broadcast loudness boost & limiting
    public var speakerBoost: Bool
    /// Local 95 Hz high-pass filter + downward noise gate
    public var removeBackgroundNoise: Bool
    /// Optional 6-band visual EQ drawer offsets
    public var customEQ: CustomEQBands

    public init(
        mode: VoiceChangerMode = .speech,
        stability: Double = 0.55,
        clarityPresence: Double = 0.70,
        styleIntensity: Double = 0.15,
        timbreTilt: Double = 0.0,
        pitchShiftSemitones: Double = 0.0,
        rateMultiplier: Double = 1.0,
        speakerBoost: Bool = true,
        removeBackgroundNoise: Bool = true,
        customEQ: CustomEQBands = .flat
    ) {
        self.mode = mode
        self.stability = stability
        self.clarityPresence = clarityPresence
        self.styleIntensity = styleIntensity
        self.timbreTilt = timbreTilt
        self.pitchShiftSemitones = pitchShiftSemitones
        self.rateMultiplier = rateMultiplier
        self.speakerBoost = speakerBoost
        self.removeBackgroundNoise = removeBackgroundNoise
        self.customEQ = customEQ
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try c.decodeIfPresent(VoiceChangerMode.self, forKey: .mode) ?? .speech
        self.stability = try c.decodeIfPresent(Double.self, forKey: .stability) ?? 0.55
        self.clarityPresence = try c.decodeIfPresent(Double.self, forKey: .clarityPresence) ?? 0.70
        self.styleIntensity = try c.decodeIfPresent(Double.self, forKey: .styleIntensity) ?? 0.15
        self.timbreTilt = try c.decodeIfPresent(Double.self, forKey: .timbreTilt) ?? 0.0
        self.pitchShiftSemitones = try c.decodeIfPresent(Double.self, forKey: .pitchShiftSemitones) ?? 0.0
        self.rateMultiplier = try c.decodeIfPresent(Double.self, forKey: .rateMultiplier) ?? 1.0
        self.speakerBoost = try c.decodeIfPresent(Bool.self, forKey: .speakerBoost) ?? true
        self.removeBackgroundNoise = try c.decodeIfPresent(Bool.self, forKey: .removeBackgroundNoise) ?? true
        self.customEQ = try c.decodeIfPresent(CustomEQBands.self, forKey: .customEQ) ?? .flat
    }
}
